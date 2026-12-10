#!/usr/bin/env python3
"""Validate what the chart renders against the Config Connector CRDs.

    python3 charts/cnrm-chart/tests/validate-crds.py

Renders the chart with default values and with every file in examples/, then checks each
Config Connector resource against the CRD schema of the pinned Config Connector release.
Unknown fields count as errors: a CRD prunes them silently, so a typo in a template would
otherwise apply cleanly and do nothing. Missing required fields, wrong types, and a
"oneOf" such as LoggingLogView's parent ref are errors too.

KCC_VERSION is the oldest Config Connector release the chart supports. A kind or a field
that this release lacks fails here, which is how a template that needs a newer release
gets noticed. Raise it on purpose, and say so in the CHANGELOG.

Needs helm, network access to github.com and raw.githubusercontent.com, and the packages
in tests/requirements.txt. Set GITHUB_TOKEN to avoid the unauthenticated API rate limit.
Set KCC_VERSION to try another release, for example v1.162.0.
"""
import collections
import glob
import json
import os
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request

import jsonschema
import yaml

# The oldest supported Config Connector release. v1.161.0 is the first with
# IAMPolicyMember support for LoggingLogView (see the CHANGELOG).
KCC_VERSION = os.environ.get("KCC_VERSION", "v1.161.0")

REPO = "GoogleCloudPlatform/k8s-config-connector"
CRD_DIR = "config/crds/resources"
GROUP_SUFFIX = ".cnrm.cloud.google.com"
CHART_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))


def http_get(url, accept=None):
    request = urllib.request.Request(url)
    request.add_header("User-Agent", "cnrm-chart-validate-crds")
    if accept:
        request.add_header("Accept", accept)
    token = os.environ.get("GITHUB_TOKEN")
    if token and "api.github.com" in url:
        request.add_header("Authorization", "Bearer " + token)
    last = None
    for _ in range(3):
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                return response.read()
        except urllib.error.HTTPError as err:
            if err.code == 404:
                raise
            last = err
        except urllib.error.URLError as err:
            last = err
    raise last


def crd_index():
    """Map (group, kind-lowercase) to the CRD file name, from the release's CRD directory."""
    url = "https://api.github.com/repos/%s/git/trees/%s:%s" % (REPO, KCC_VERSION, CRD_DIR)
    try:
        tree = json.loads(http_get(url, "application/vnd.github+json"))
    except urllib.error.HTTPError as err:
        sys.exit("cannot list the CRDs of Config Connector %s: %s %s" % (KCC_VERSION, err.code, url))
    if tree.get("truncated"):
        sys.exit("the CRD list for %s was truncated" % KCC_VERSION)
    return [entry["path"] for entry in tree["tree"] if entry["path"].endswith(".yaml")]


def find_crd_file(files, group, kind):
    lower = kind.lower()
    plurals = {lower + "s", lower + "es", (lower[:-1] + "ies") if lower.endswith("y") else None}
    for name in files:
        stem = name.split("customresourcedefinition_", 1)[-1]
        plural, _, rest = stem.partition(".")
        if plural in plurals and rest == group + ".yaml":
            return name
    return None


def strict(node):
    """Reject fields the CRD does not define, like a real API server with strict validation."""
    if isinstance(node, dict):
        if (
            node.get("type") == "object"
            and "properties" in node
            and not node.get("x-kubernetes-preserve-unknown-fields")
        ):
            node["additionalProperties"] = False
        for value in node.values():
            strict(value)
    elif isinstance(node, list):
        for value in node:
            strict(value)


def load_schema(cache, files, group, kind):
    key = (group, kind)
    if key in cache:
        return cache[key]
    name = find_crd_file(files, group, kind)
    if not name:
        cache[key] = None
        return None
    url = "https://raw.githubusercontent.com/%s/%s/%s/%s" % (REPO, KCC_VERSION, CRD_DIR, name)
    crd = yaml.safe_load(http_get(url))
    version = next(v for v in crd["spec"]["versions"] if v.get("served", True))
    schema = version["schema"]["openAPIV3Schema"]
    strict(schema)
    cache[key] = (version["name"], schema)
    return cache[key]


def render(values_file):
    command = ["helm", "template", "t", CHART_DIR]
    if values_file:
        command += ["-f", values_file]
    done = subprocess.run(command, capture_output=True, text=True)
    if done.returncode != 0:
        sys.exit("helm template failed for %s:\n%s" % (values_file or "default values", done.stderr))
    return done.stdout


def main():
    sources = [None] + sorted(glob.glob(os.path.join(CHART_DIR, "examples", "*.yaml")))
    files = crd_index()
    cache = {}
    problems = []
    checked = collections.Counter()
    skipped = collections.Counter()
    for source in sources:
        label = os.path.basename(source) if source else "default values"
        for doc in yaml.safe_load_all(render(source)):
            if not doc:
                continue
            group, _, version = doc["apiVersion"].partition("/")
            kind = doc["kind"]
            name = doc["metadata"]["name"]
            if not group.endswith(GROUP_SUFFIX):
                skipped[doc["apiVersion"] + " " + kind] += 1
                continue
            loaded = load_schema(cache, files, group, kind)
            if not loaded:
                problems.append("%s: %s %s: Config Connector %s has no CRD for %s/%s. Raise KCC_VERSION or change the template" % (label, kind, name, KCC_VERSION, group, kind))
                continue
            served, schema = loaded
            if version != served:
                problems.append("%s: %s %s: apiVersion %s, but %s serves %s" % (label, kind, name, doc["apiVersion"], KCC_VERSION, served))
                continue
            checked[kind] += 1
            errors = sorted(jsonschema.Draft7Validator(schema).iter_errors(doc), key=lambda e: list(e.path))
            for error in errors:
                where = ".".join(str(p) for p in error.path) or "(resource)"
                message = error.message if len(error.message) < 160 else error.message[:157] + "..."
                problems.append("%s: %s %s: %s: %s" % (label, kind, name, where, message))
    print("Config Connector %s: checked %d resources of %d kinds" % (KCC_VERSION, sum(checked.values()), len(checked)))
    for kind, count in sorted(skipped.items()):
        print("  not validated (not a Config Connector CRD): %s x%d" % (kind, count))
    if problems:
        print("\n%d problem(s):" % len(problems))
        for line in problems:
            print("  " + line)
        sys.exit(1)
    print("OK")


if __name__ == "__main__":
    main()
