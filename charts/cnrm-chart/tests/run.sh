#!/usr/bin/env bash
# Render tests for cnrm-chart. Needs only helm and POSIX tools.
#
#   charts/cnrm-chart/tests/run.sh
#
# Each case renders the chart with a small values file and asserts on one
# rendered document, or on the failure message for invalid values. Add a case
# with `render` and `expect_*`, or `expect_fail`, below.
set -uo pipefail

CHART_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0
CASE=""

case_() { CASE="$1"; }

ok() { PASS=$((PASS + 1)); }
bad() {
  FAIL=$((FAIL + 1))
  echo "FAIL [$CASE] $1" >&2
}

# render <values-file>: renders into $OUT and fails the case if helm fails.
render() {
  OUT="$WORK/out.yaml"
  if helm template t "$CHART_DIR" -f "$1" >"$OUT" 2>"$WORK/err.txt"; then
    ok
  else
    bad "helm template failed: $(cat "$WORK/err.txt")"
    : >"$OUT"
  fi
}

# doc <kind> <name>: prints the one rendered document with that kind and metadata.name
# (not a spec.name that happens to match).
doc() {
  awk -v kind="$1" -v name="$2" '
    function flush() {
      if (buf ~ ("(^|\n)kind: " kind "\n") && buf ~ ("\nmetadata:\n(  [^\n]*\n)*  name: " name "\n")) printf "%s", buf
      buf = ""
    }
    /^---/ { flush(); next }
    { buf = buf $0 "\n" }
    END { flush() }' "$OUT"
}

# expect_doc <kind> <name>: the document exists.
expect_doc() {
  if [ -n "$(doc "$1" "$2")" ]; then ok; else bad "no $1 named $2"; fi
}

# expect_no_doc <kind> <name>
expect_no_doc() {
  if [ -z "$(doc "$1" "$2")" ]; then ok; else bad "unexpected $1 named $2"; fi
}

# expect_line <kind> <name> <exact line>
expect_line() {
  if doc "$1" "$2" | grep -qxF -- "$3"; then ok; else
    bad "$1 $2 is missing the line: $3"
    doc "$1" "$2" | sed 's/^/    /' >&2
  fi
}

# expect_no_line <kind> <name> <exact line>
expect_no_line() {
  if doc "$1" "$2" | grep -qxF -- "$3"; then bad "$1 $2 has the line: $3"; else ok; fi
}

# expect_count <kind> <n>: number of rendered documents of a kind.
expect_count() {
  local n
  n=$(grep -c "^kind: $1\$" "$OUT")
  if [ "$n" = "$2" ]; then ok; else bad "expected $2 $1, found $n"; fi
}

# expect_fail <values-file> <message substring>
expect_fail() {
  if helm template t "$CHART_DIR" -f "$1" >/dev/null 2>"$WORK/err.txt"; then
    bad "helm template succeeded, expected failure containing: $2"
  elif grep -qF -- "$2" "$WORK/err.txt"; then
    ok
  else
    bad "wrong failure, expected: $2; got: $(cat "$WORK/err.txt")"
  fi
}

values() { cat >"$WORK/$1.yaml"; echo "$WORK/$1.yaml"; }

LOGVIEW='apiVersion: logging.cnrm.cloud.google.com/v1beta1'

# ---------------------------------------------------------------------------
case_ "bucket: new fields and unchanged defaults"
f=$(values bucket <<'EOF'
projectName: p1
logging:
  logBucket:
    - name: plain
      location: global
    - name: eu-logs
      location: eu
      retentionDays: 30
      description: "EU: logs # kept in the EU"
      enableAnalytics: true
      customAnnotations:
        owner: ops
    - name: deletable
      location: global
      allowResourceDeletion: true
    - name: default-bucket
      resourceID: _Default
      location: global
EOF
)
render "$f"
expect_count LoggingLogBucket 4
expect_line LoggingLogBucket p1-plain '  resourceID: plain'
expect_line LoggingLogBucket p1-plain '    cnrm.cloud.google.com/deletion-policy: "abandon"'
expect_line LoggingLogBucket p1-plain '  location: global'
expect_no_line LoggingLogBucket p1-plain '  enableAnalytics: false'
expect_no_line LoggingLogBucket p1-plain '  enableAnalytics: true'
expect_line LoggingLogBucket p1-eu-logs '  location: eu'
expect_line LoggingLogBucket p1-eu-logs '  retentionDays: 30'
expect_line LoggingLogBucket p1-eu-logs '  description: "EU: logs # kept in the EU"'
expect_line LoggingLogBucket p1-eu-logs '  enableAnalytics: true'
expect_line LoggingLogBucket p1-eu-logs '    owner: "ops"'
expect_line LoggingLogBucket p1-deletable '    cnrm.cloud.google.com/deletion-policy: "none"'
expect_line LoggingLogBucket p1-default-bucket '  resourceID: _Default'

case_ "bucket: validation"
expect_fail "$(values b1 <<'EOF'
logging:
  logBucket:
    - location: global
EOF
)" "logging.logBucket requires name"
expect_fail "$(values b2 <<'EOF'
logging:
  logBucket:
    - name: x
EOF
)" "log bucket x requires location"

# ---------------------------------------------------------------------------
case_ "nested views: object, naming, and grants shared across members"
f=$(values views <<'EOF'
projectName: p1
logging:
  logBucket:
    - name: eu-logs
      location: eu
      view:
        - name: standard
          description: Everything but postgres
          filter: NOT LOG_ID("postgres.log")
          iamPolicyMember:
            - name: standard-accessor
              role: roles/logging.viewAccessor
              members:
                - domain:example.com
                - serviceAccount:reader@x.iam.gserviceaccount.com
        - name: postgres
          filter: LOG_ID("postgres.log")
        - name: custom-id
          resourceID: renamed
          location: eu
          customAnnotations:
            owner: ops
EOF
)
render "$f"
expect_count LoggingLogView 3
expect_count IAMPolicyMember 2
V=p1-eu-logs-standard
expect_line LoggingLogView $V "$LOGVIEW"
expect_line LoggingLogView $V '  resourceID: "standard"'
expect_line LoggingLogView $V '  bucketRef:'
expect_line LoggingLogView $V '    name: p1-eu-logs'
expect_line LoggingLogView $V '  description: "Everything but postgres"'
expect_line LoggingLogView $V '  filter: "NOT LOG_ID(\"postgres.log\")"'
expect_line LoggingLogView $V '    cnrm.cloud.google.com/project-id: p1'
expect_line LoggingLogView $V '    cnrm.cloud.google.com/deletion-policy: "abandon"'
expect_no_line LoggingLogView $V '  location: "eu"'
# The CRD requires one parent ref, so a view in a project bucket carries this project.
expect_line LoggingLogView $V '  projectRef:'
expect_line LoggingLogView $V '    external: "p1"'
expect_line LoggingLogView p1-eu-logs-postgres '  filter: "LOG_ID(\"postgres.log\")"'
expect_line LoggingLogView p1-eu-logs-custom-id '  resourceID: "renamed"'
expect_line LoggingLogView p1-eu-logs-custom-id '  location: "eu"'
expect_line LoggingLogView p1-eu-logs-custom-id '    owner: "ops"'
G=p1-standard-accessor-domain-example-com
expect_line IAMPolicyMember $G '  member: domain:example.com'
expect_line IAMPolicyMember $G '  role: roles/logging.viewAccessor'
expect_line IAMPolicyMember $G "    $LOGVIEW"
expect_line IAMPolicyMember $G '    kind: LoggingLogView'
expect_line IAMPolicyMember $G '    name: p1-eu-logs-standard'
expect_doc IAMPolicyMember p1-standard-accessor-serviceaccount-reader-x-iam-gserviceaccount-com
expect_line IAMPolicyMember p1-standard-accessor-serviceaccount-reader-x-iam-gserviceaccount-com '  member: serviceAccount:reader@x.iam.gserviceaccount.com'

case_ "nested views: deletion policy inherited from the bucket, overridden by the view"
f=$(values viewdel <<'EOF'
projectName: p1
logging:
  logBucket:
    - name: b
      location: eu
      allowResourceDeletion: true
      view:
        - name: inherits
          iamPolicyMember:
            - name: g1
              role: roles/logging.viewAccessor
              member: user:a@example.com
        - name: keeps
          allowResourceDeletion: false
EOF
)
render "$f"
expect_line LoggingLogView p1-b-inherits '    cnrm.cloud.google.com/deletion-policy: "none"'
expect_line LoggingLogView p1-b-keeps '    cnrm.cloud.google.com/deletion-policy: "abandon"'
expect_line IAMPolicyMember p1-g1 '    cnrm.cloud.google.com/deletion-policy: "none"'

case_ "nested views: built-in views (conditional project grants) and underscore names"
f=$(values builtin <<'EOF'
projectName: p1
logging:
  logBucket:
    - name: eu-logs
      location: eu
      view:
        - name: _AllLogs
          existing: true
          iamPolicyMember:
            - name: all-logs
              role: roles/logging.viewAccessor
              member: group:sre@example.com
        - name: _Managed
EOF
)
render "$f"
expect_count LoggingLogView 1
expect_doc LoggingLogView p1-eu-logs-managed
expect_line LoggingLogView p1-eu-logs-managed '  resourceID: "_Managed"'
# A view Config Connector does not manage is granted through a conditional project binding.
expect_line IAMPolicyMember p1-all-logs '    kind: Project'
expect_line IAMPolicyMember p1-all-logs '    external: "projects/p1"'
expect_line IAMPolicyMember p1-all-logs '    expression: "resource.name == \"projects/p1/locations/eu/buckets/eu-logs/views/_AllLogs\""'
expect_line IAMPolicyMember p1-all-logs '  role: roles/logging.viewAccessor'
expect_no_line IAMPolicyMember p1-all-logs '    kind: LoggingLogView'

case_ "nested views: organization and billing buckets pass their parent to the view"
f=$(values parents <<'EOF'
projectName: p1
logging:
  logBucket:
    - name: org-default
      resourceID: _Default
      location: global
      organization:
        orgId: "123"
      view:
        - name: v
    - name: bill-default
      resourceID: _Default
      location: global
      billing:
        accountId: "AAAA-BBBB"
      view:
        - name: v
EOF
)
render "$f"
expect_line LoggingLogView p1-org-default-v '  organizationRef:'
expect_line LoggingLogView p1-org-default-v '    external: "organizations/123"'
expect_line LoggingLogView p1-org-default-v '    name: p1-org-default'
expect_line LoggingLogView p1-bill-default-v '  billingAccountRef:'
expect_line LoggingLogView p1-bill-default-v '    external: "AAAA-BBBB"'
expect_fail "$(values orgexisting <<'EOF2'
logging:
  logBucket:
    - name: org-default
      resourceID: _Default
      location: global
      organization:
        orgId: "123"
      view:
        - name: _AllLogs
          existing: true
          iamPolicyMember:
            - name: g
              role: roles/logging.viewAccessor
              member: user:a@example.com
EOF2
)" "so the bucket has to be in a project"
expect_fail "$(values existingcond <<'EOF2'
logging:
  logBucket:
    - name: b
      location: eu
      view:
        - name: _AllLogs
          existing: true
          iamPolicyMember:
            - name: g
              role: roles/logging.viewAccessor
              member: user:a@example.com
              condition:
                title: t
                expression: "true"
EOF2
)" "grant g sets its own condition"

# ---------------------------------------------------------------------------
case_ "top-level views: bucketRefName, bucketRef.name, bucketRef.external"
f=$(values toplevel <<'EOF'
projectName: p1
logging:
  logBucket:
    - name: eu-logs
      location: eu
  logView:
    - name: by-ref-name
      bucketRefName: eu-logs
      filter: LOG_ID("a")
    - name: by-ref
      bucketRef:
        name: eu-logs
        namespace: other-ns
        kind: LoggingLogBucket
    - name: by-external
      bucketRef:
        external: projects/other/locations/global/buckets/_Default
      projectRef:
        external: projects/other
      allowResourceDeletion: true
      iamPolicyMember:
        - name: ext-grant
          role: roles/logging.viewAccessor
          member: user:a@example.com
    - name: in-folder
      bucketRef:
        external: folders/9/locations/global/buckets/_Default
      folderRef:
        external: folders/9
    - name: in-billing
      bucketRef:
        external: billingAccounts/AAAA/locations/global/buckets/_Default
      billingAccountRef:
        external: AAAA
EOF
)
render "$f"
expect_count LoggingLogView 5
expect_line LoggingLogView p1-eu-logs-by-ref-name '    name: p1-eu-logs'
expect_line LoggingLogView p1-eu-logs-by-ref-name '  filter: "LOG_ID(\"a\")"'
expect_line LoggingLogView p1-eu-logs-by-ref '    name: p1-eu-logs'
expect_line LoggingLogView p1-eu-logs-by-ref '    namespace: "other-ns"'
expect_line LoggingLogView p1-eu-logs-by-ref '    kind: "LoggingLogBucket"'
expect_line LoggingLogView p1-default-by-external '    external: "projects/other/locations/global/buckets/_Default"'
expect_line LoggingLogView p1-default-by-external '  projectRef:'
expect_line LoggingLogView p1-default-by-external '    external: "projects/other"'
expect_line LoggingLogView p1-default-by-external '    cnrm.cloud.google.com/deletion-policy: "none"'
expect_line IAMPolicyMember p1-ext-grant '    name: p1-default-by-external'
expect_line IAMPolicyMember p1-ext-grant '    cnrm.cloud.google.com/deletion-policy: "none"'
expect_line LoggingLogView p1-default-in-folder '  folderRef:'
expect_line LoggingLogView p1-default-in-folder '    external: "folders/9"'
expect_line LoggingLogView p1-default-in-billing '  billingAccountRef:'
expect_line LoggingLogView p1-default-in-billing '    external: "AAAA"'

case_ "top-level views: existing views resolve their path"
f=$(values existing <<'EOF'
projectName: p1
logging:
  logBucket:
    - name: eu-logs
      location: eu
  logView:
    - name: _AllLogs
      existing: true
      bucketRefName: eu-logs
      iamPolicyMember:
        - name: by-lookup
          role: roles/logging.viewAccessor
          member: user:a@example.com
    - name: _AllLogs
      existing: true
      bucketRef:
        external: projects/other/locations/global/buckets/_Default/
      iamPolicyMember:
        - name: by-external
          role: roles/logging.viewAccessor
          member: user:a@example.com
EOF
)
render "$f"
expect_count LoggingLogView 0
expect_line IAMPolicyMember p1-by-lookup '    external: "projects/p1"'
expect_line IAMPolicyMember p1-by-lookup '    expression: "resource.name == \"projects/p1/locations/eu/buckets/eu-logs/views/_AllLogs\""'
expect_line IAMPolicyMember p1-by-external '    external: "projects/other"'
expect_line IAMPolicyMember p1-by-external '    expression: "resource.name == \"projects/other/locations/global/buckets/_Default/views/_AllLogs\""'

case_ "views: validation"
expect_fail "$(values v1 <<'EOF'
logging:
  logView:
    - bucketRefName: b
EOF
)" "logging.logView requires name"
expect_fail "$(values v2 <<'EOF'
logging:
  logView:
    - name: v
EOF
)" "log view v requires bucketRefName or bucketRef"
expect_fail "$(values v3 <<'EOF'
logging:
  logView:
    - name: v
      bucketRefName: b
      bucketRef:
        name: b
EOF
)" "log view v accepts bucketRefName or bucketRef, not both"
expect_fail "$(values v4 <<'EOF'
logging:
  logView:
    - name: v
      bucketRef:
        namespace: ns
EOF
)" "log view v bucketRef requires external or name"
expect_fail "$(values v5 <<'EOF'
logging:
  logView:
    - name: v
      bucketRefName: b
      projectRef:
        external: projects/x
      folderRef:
        external: folders/1
EOF
)" "accepts only one of projectRef, folderRef, or organizationRef"
expect_fail "$(values v6 <<'EOF'
logging:
  logView:
    - name: v
      bucketRefName: b
      billingAccountRef:
        external: A
      projectRef:
        external: projects/x
EOF
)" "accepts only one of projectRef, folderRef, organizationRef, or billingAccountRef"
expect_fail "$(values v7 <<'EOF'
logging:
  logView:
    - name: _AllLogs
      existing: true
      bucketRefName: missing
      iamPolicyMember:
        - name: g
          role: roles/logging.viewAccessor
          member: user:a@example.com
EOF
)" "bucket missing is not in logging.logBucket"
expect_fail "$(values v8 <<'EOF'
logging:
  logBucket:
    - name: b
      location: eu
      view:
        - name: _AllLogs
          existing: true
EOF
)" "existing: true and has no iamPolicyMember"
expect_fail "$(values v9 <<'EOF'
logging:
  logBucket:
    - name: b
      location: eu
      view:
        - name: _AllLogs
          existing: true
          filter: LOG_ID("a")
          iamPolicyMember:
            - name: g
              role: roles/logging.viewAccessor
              member: user:a@example.com
EOF
)" "is existing: true, so it is not managed"
expect_fail "$(values v10 <<'EOF'
logging:
  logBucket:
    - name: b
      location: eu
      view:
        - description: no name
EOF
)" "log view requires name"

# ---------------------------------------------------------------------------
case_ "views: parent ref is always set (the CRD requires exactly one)"
f=$(values vparent <<'EOF2'
projectName: p1
logging:
  logBucket:
    - name: in-project
      location: eu
      view:
        - name: v
    - name: in-other-project
      location: eu
      projectRef:
        external: projects/other
    - name: folder-default
      resourceID: _Default
      location: global
      folderRef:
        external: folders/9
  logView:
    - name: from-chart-bucket
      bucketRefName: in-other-project
    - name: from-chart-folder
      bucketRefName: folder-default
    - name: not-in-chart
      bucketRefName: elsewhere
    - name: path-project
      bucketRef:
        external: projects/ext/locations/global/buckets/_Default
    - name: path-folder
      bucketRef:
        external: folders/7/locations/global/buckets/_Default
    - name: path-org
      bucketRef:
        external: organizations/55/locations/global/buckets/_Default
    - name: path-billing
      bucketRef:
        external: billingAccounts/AAAA-BBBB/locations/global/buckets/_Default
    - name: path-unknown
      bucketRef:
        external: something/else
    - name: other-namespace
      bucketRef:
        name: remote
        namespace: other-ns
    - name: explicit-wins
      bucketRefName: in-project
      projectRef:
        external: projects/explicit
EOF2
)
render "$f"
expect_line LoggingLogView p1-in-project-v '    external: "p1"'
expect_line LoggingLogView p1-in-other-project-from-chart-bucket '    external: "projects/other"'
expect_line LoggingLogView p1-folder-default-from-chart-folder '  folderRef:'
expect_line LoggingLogView p1-folder-default-from-chart-folder '    external: "folders/9"'
expect_line LoggingLogView p1-elsewhere-not-in-chart '    external: "p1"'
expect_line LoggingLogView p1-default-path-project '    external: "ext"'
expect_line LoggingLogView p1-default-path-folder '    external: "folders/7"'
expect_line LoggingLogView p1-default-path-org '  organizationRef:'
expect_line LoggingLogView p1-default-path-org '    external: "organizations/55"'
expect_line LoggingLogView p1-default-path-billing '  billingAccountRef:'
expect_line LoggingLogView p1-default-path-billing '    external: "AAAA-BBBB"'
# No guess when the bucket's project is not known.
expect_no_line LoggingLogView p1-something-path-unknown '  projectRef:'
expect_no_line LoggingLogView p1-remote-other-namespace '  projectRef:'
expect_line LoggingLogView p1-in-project-explicit-wins '    external: "projects/explicit"'
expect_no_line LoggingLogView p1-in-project-explicit-wins '    external: "p1"'

# ---------------------------------------------------------------------------
case_ "members: expansion for iam, pubsub, and views"
f=$(values members <<'EOF'
projectName: p1
iam:
  - iamPolicyMember:
      - name: field
        role: roles/logging.fieldAccessor
        allowResourceDeletion: true
        condition:
          title: t
          expression: "true"
        members:
          - group:a@example.com
          - group:b@example.com
      - name: single
        role: roles/viewer
        member: group:c@example.com
pubsub:
  topic:
    - name: t1
      iamPolicyMember:
        - name: pub
          role: roles/pubsub.publisher
          members:
            - user:a@example.com
            - user:b@example.com
  subscription:
    - name: s1
      topicRefName: t1
      iamPolicyMember:
        - name: sub
          role: roles/pubsub.subscriber
          members:
            - user:a@example.com
EOF
)
render "$f"
expect_count IAMPolicyMember 6
expect_line IAMPolicyMember p1-field-group-a-example-com '  member: group:a@example.com'
expect_line IAMPolicyMember p1-field-group-b-example-com '  member: group:b@example.com'
expect_line IAMPolicyMember p1-field-group-b-example-com '  role: roles/logging.fieldAccessor'
expect_line IAMPolicyMember p1-field-group-b-example-com '    kind: Project'
expect_line IAMPolicyMember p1-field-group-b-example-com '    cnrm.cloud.google.com/deletion-policy: "none"'
expect_line IAMPolicyMember p1-field-group-b-example-com '    title: "t"'
expect_line IAMPolicyMember p1-single '  member: group:c@example.com'
expect_line IAMPolicyMember p1-single '    cnrm.cloud.google.com/deletion-policy: "abandon"'
expect_line IAMPolicyMember p1-pub-user-a-example-com '    kind: PubSubTopic'
expect_line IAMPolicyMember p1-pub-user-b-example-com '    name: p1-t1'
expect_line IAMPolicyMember p1-sub-user-a-example-com '    kind: PubSubSubscription'

case_ "members: validation"
expect_fail "$(values m1 <<'EOF'
iam:
  - iamPolicyMember:
      - name: x
        role: roles/viewer
        member: user:a@example.com
        members: [user:b@example.com]
EOF
)" "IAMPolicyMember x accepts members or member/memberFrom, not both"
expect_fail "$(values m2 <<'EOF'
iam:
  - iamPolicyMember:
      - name: x
        role: roles/viewer
        members: []
EOF
)" "IAMPolicyMember x members must not be empty"
expect_fail "$(values m3 <<'EOF'
iam:
  - iamPolicyMember:
      - role: roles/viewer
        members: [user:a@example.com]
EOF
)" "IAMPolicyMember requires name"

# ---------------------------------------------------------------------------
case_ "sink: _Default acquired and repointed at a chart bucket"
f=$(values sink <<'EOF'
projectName: p1
logging:
  logBucket:
    - name: eu-logs
      location: eu
  logSink:
    - name: default-sink
      resourceID: _Default
      filter: NOT LOG_ID("cloudaudit.googleapis.com/activity")
      destination:
        loggingLogBucketRefName: eu-logs
    - name: rollback
      resourceID: _Default
      destination:
        loggingLogBucketRef:
          external: projects/p1/locations/global/buckets/_Default
EOF
)
render "$f"
expect_line LoggingLogSink p1-default-sink '  resourceID: "_Default"'
# Config Connector cannot resolve a name reference to a log bucket, and passes external
# to the API as written, so the destination is the full path with the service name.
expect_line LoggingLogSink p1-default-sink '      external: "logging.googleapis.com/projects/p1/locations/eu/buckets/eu-logs"'
expect_no_line LoggingLogSink p1-default-sink '      name: p1-eu-logs'
expect_line LoggingLogSink p1-default-sink '  filter: "NOT LOG_ID(\"cloudaudit.googleapis.com/activity\")"'
# The bare projects/... form (the CRD's description, and this chart's earlier docs) gets
# the service name, because the API rejects it without ("unknown service name: projects").
expect_line LoggingLogSink p1-rollback '      external: "logging.googleapis.com/projects/p1/locations/global/buckets/_Default"'
expect_doc LoggingLogBucket p1-eu-logs

# ---------------------------------------------------------------------------
case_ "sink: bucket destinations by name, other project, external, and name pass-through"
f=$(values sinkdest <<'YAML'
projectName: p1
logging:
  logBucket:
    - name: eu-logs
      location: eu
    - name: builtin
      resourceID: _Default
      location: global
    - name: elsewhere
      location: us
      projectRef:
        external: other-proj
    - name: elsewhere2
      location: us
      projectRef:
        external: projects/other-proj2
    - name: same
      location: us
      projectRef:
        name: p1
  logSink:
    - name: s-name
      destination: {loggingLogBucketRefName: eu-logs}
    - name: s-rid
      destination: {loggingLogBucketRefName: builtin}
    - name: s-other
      destination: {loggingLogBucketRefName: elsewhere}
    - name: s-other2
      destination: {loggingLogBucketRefName: elsewhere2}
    - name: s-same
      destination: {loggingLogBucketRefName: same}
    - name: s-ext
      destination:
        loggingLogBucketRef:
          external: logging.googleapis.com/projects/x/locations/eu/buckets/b
    - name: s-ext-project
      destination:
        loggingLogBucketRef:
          external: logging.googleapis.com/projects/x
    - name: s-ext-bare
      destination:
        loggingLogBucketRef:
          external: projects/x/locations/eu/buckets/b
    - name: s-ref
      destination:
        loggingLogBucketRef:
          name: eu-logs
          namespace: ns1
          kind: LoggingLogBucket
YAML
)
render "$f"
expect_line LoggingLogSink p1-s-name '      external: "logging.googleapis.com/projects/p1/locations/eu/buckets/eu-logs"'
# The bucket id is resourceID when set, else name, like the bucket resource itself.
expect_line LoggingLogSink p1-s-rid '      external: "logging.googleapis.com/projects/p1/locations/global/buckets/_Default"'
expect_line LoggingLogSink p1-s-other '      external: "logging.googleapis.com/projects/other-proj/locations/us/buckets/elsewhere"'
expect_line LoggingLogSink p1-s-other2 '      external: "logging.googleapis.com/projects/other-proj2/locations/us/buckets/elsewhere2"'
expect_line LoggingLogSink p1-s-same '      external: "logging.googleapis.com/projects/p1/locations/us/buckets/same"'
expect_line LoggingLogSink p1-s-ext '      external: "logging.googleapis.com/projects/x/locations/eu/buckets/b"'
expect_line LoggingLogSink p1-s-ext-project '      external: "logging.googleapis.com/projects/x"'
expect_line LoggingLogSink p1-s-ext-bare '      external: "logging.googleapis.com/projects/x/locations/eu/buckets/b"'
# loggingLogBucketRef.name is passed through (project-prefixed). Config Connector can fail
# to resolve it, so the docs recommend external.
expect_line LoggingLogSink p1-s-ref '      name: p1-eu-logs'
expect_line LoggingLogSink p1-s-ref '      namespace: ns1'
expect_line LoggingLogSink p1-s-ref '      kind: "LoggingLogBucket"'
expect_no_line LoggingLogSink p1-s-ref 'external:'

# ---------------------------------------------------------------------------
case_ "sink: bucket destination validation"
B='projectName: p1
logging:
  logBucket:
    - name: eu-logs
      location: eu
    - name: org-bucket
      resourceID: _Default
      location: global
      organization: {orgId: "123"}
    - name: folder-bucket
      resourceID: _Default
      location: global
      folderRef: {external: folders/1}
    - name: other-by-name
      location: us
      projectRef: {name: some-other-project}
  logSink:
    - name: s
      destination:
'
expect_fail "$(printf '%s        loggingLogBucketRefName: nope\n' "$B" | values sk_missing)" "log sink s loggingLogBucketRefName nope is not in logging.logBucket (names are case-sensitive)"
expect_fail "$(printf '%s        loggingLogBucketRefName: EU-Logs\n' "$B" | values sk_case)" "loggingLogBucketRefName EU-Logs is not in logging.logBucket"
expect_fail "$(printf '%s        loggingLogBucketRefName: p1-eu-logs\n' "$B" | values sk_k8s)" "is the Kubernetes name of a log bucket. Use its logging.logBucket name, eu-logs"
expect_fail "$(printf '%s        loggingLogBucketRefName: org-bucket\n' "$B" | values sk_org)" "log sink s: a log sink can only use a log bucket in a project"
expect_fail "$(printf '%s        loggingLogBucketRefName: folder-bucket\n' "$B" | values sk_folder)" "a log sink can only use a log bucket in a project"
expect_fail "$(printf '%s        loggingLogBucketRefName: other-by-name\n' "$B" | values sk_projname)" "log bucket other-by-name sets projectRef.name some-other-project, so the chart cannot tell which project it is in"
expect_fail "$(printf '%s        loggingLogBucketRef:\n          external: //logging.googleapis.com/projects/x/locations/eu/buckets/b\n' "$B" | values sk_ext_slashes)" "has to be logging.googleapis.com/projects/<project>/locations/<location>/buckets/<bucket>"
expect_fail "$(printf '%s        loggingLogBucketRef:\n          external: mybucket\n' "$B" | values sk_ext_short)" 'log sink s loggingLogBucketRef.external "mybucket" has to be'
expect_fail "$(printf '%s        loggingLogBucketRef:\n          external: projects/x/buckets/b\n' "$B" | values sk_ext_noloc)" "has to be logging.googleapis.com/projects"
expect_fail "$(printf '%s        loggingLogBucketRefName: eu-logs\n        loggingLogBucketRef:\n          external: logging.googleapis.com/projects/x\n' "$B" | values sk_both)" "destination requires exactly one of"

# ---------------------------------------------------------------------------
case_ "sink: writerIdentity grant on a bucket destination is unchanged"
# Cloud Logging buckets have no IAM policy and Config Connector does not support one on a
# LoggingLogBucket, so the default grant cannot be applied. IAMPolicyMember resourceRef is
# immutable, so the default is kept as rendered earlier, and an explicit resourceRef (a
# project-level roles/logging.bucketWriter) is the working way. See the README.
f=$(values sinkgrant <<'YAML'
projectName: p1
logging:
  logBucket:
    - name: eu-logs
      location: eu
  logSink:
    - name: s1
      uniqueWriterIdentity: true
      destination: {loggingLogBucketRefName: eu-logs}
      writerIdentity:
        - name: s1-default
          role: roles/logging.bucketWriter
        - name: s1-project
          role: roles/logging.bucketWriter
          resourceRef:
            kind: Project
            external: projects/p1
YAML
)
render "$f"
expect_line IAMPolicyMember p1-s1-default '    kind: LoggingLogBucket'
expect_line IAMPolicyMember p1-s1-default '    name: p1-eu-logs'
expect_line IAMPolicyMember p1-s1-project '    kind: Project'
expect_line IAMPolicyMember p1-s1-project '    external: "projects/p1"'

# ---------------------------------------------------------------------------
case_ "metric: loggingLogBucketRefName renders the external form Config Connector supports"
f=$(values metric <<'EOF2'
projectName: p1
logging:
  logBucket:
    - name: eu-logs
      location: eu
  logMetric:
    - name: m1
      filter: severity>=ERROR
      loggingLogBucketRefName: eu-logs
    - name: m2
      filter: severity>=ERROR
      loggingLogBucketRef:
        external: mybucket
EOF2
)
render "$f"
expect_line LoggingLogMetric p1-m1 '    external: "projects/p1/locations/eu/buckets/eu-logs"'
expect_no_line LoggingLogMetric p1-m1 '    name: p1-eu-logs'
expect_line LoggingLogMetric p1-m2 '    external: "mybucket"'
expect_fail "$(values mm <<'EOF2'
logging:
  logBucket:
    - name: b
      location: eu
  logMetric:
    - name: m
      filter: x
      loggingLogBucketRefName: b
      loggingLogBucketRef:
        external: b
EOF2
)" "log metric m accepts loggingLogBucketRefName or loggingLogBucketRef, not both"
expect_fail "$(values mm2 <<'EOF2'
logging:
  logMetric:
    - name: m
      filter: x
      loggingLogBucketRefName: missing
EOF2
)" "loggingLogBucketRefName missing is not in logging.logBucket"
expect_fail "$(values mm3 <<'EOF2'
logging:
  logBucket:
    - name: org-default
      resourceID: _Default
      location: global
      organization:
        orgId: "1"
  logMetric:
    - name: m
      filter: x
      loggingLogBucketRefName: org-default
EOF2
)" "a log metric can only use a log bucket in a project"

case_ "bucket parents: folderRef, projectRef, and the _Default/_Required rule above a project"
f=$(values bparents <<'EOF2'
projectName: p1
logging:
  logBucket:
    - name: folder-default
      resourceID: _Default
      location: global
      folderRef:
        external: folders/9
      view:
        - name: v
    - name: other-project
      location: eu
      projectRef:
        external: projects/other
      view:
        - name: v
EOF2
)
render "$f"
expect_line LoggingLogBucket p1-folder-default '  folderRef:'
expect_line LoggingLogBucket p1-folder-default '    external: "folders/9"'
expect_no_line LoggingLogBucket p1-folder-default '  projectRef:'
expect_line LoggingLogBucket p1-other-project '  projectRef:'
expect_line LoggingLogBucket p1-other-project '    external: "projects/other"'
expect_line LoggingLogView p1-folder-default-v '    external: "folders/9"'
expect_line LoggingLogView p1-other-project-v '    external: "projects/other"'
expect_fail "$(values bp1 <<'EOF2'
logging:
  logBucket:
    - name: x
      location: global
      folderRef:
        external: folders/9
EOF2
)" "is not in a project, so its resourceID has to be _Default or _Required"
expect_fail "$(values bp2 <<'EOF2'
logging:
  logBucket:
    - name: x
      location: global
      organization:
        orgId: "1"
EOF2
)" "is not in a project, so its resourceID has to be _Default or _Required"
expect_fail "$(values bp3 <<'EOF2'
logging:
  logBucket:
    - name: x
      location: eu
      folderRef:
        external: folders/9
      projectRef:
        external: projects/other
EOF2
)" "accepts only one of billing, organization, folderRef, or projectRef"
expect_fail "$(values bp4 <<'EOF2'
logging:
  logBucket:
    - name: x
      location: eu
      projectRef:
        external: projects/other
      organization:
        orgId: "1"
EOF2
)" "accepts only one of billing, organization, folderRef, or projectRef"

# ---------------------------------------------------------------------------
case_ "metric: a bucket in another project by Kubernetes name is rejected"
# A bucket whose projectRef is the Kubernetes name of another project has a path the chart
# cannot build. The same project by name is fine.
expect_fail "$(values metric_projname <<'YAML'
projectName: p1
logging:
  logBucket:
    - name: b
      location: eu
      projectRef: {name: some-other-project}
  logMetric:
    - name: m
      filter: severity>=ERROR
      loggingLogBucketRefName: b
YAML
)" "log metric m: log bucket b sets projectRef.name some-other-project"
render "$(values metric_samename <<'YAML'
projectName: p1
logging:
  logBucket:
    - name: b
      location: eu
      projectRef: {name: p1}
  logMetric:
    - name: m
      filter: severity>=ERROR
      loggingLogBucketRefName: b
YAML
)"
expect_line LoggingLogMetric p1-m '    external: "projects/p1/locations/eu/buckets/b"'

# ---------------------------------------------------------------------------
case_ "iamPolicyMember: LoggingLogView kind defaults its apiVersion"
f=$(values iamview <<'EOF'
projectName: p1
iam:
  - iamPolicyMember:
      - name: manual
        role: roles/logging.viewAccessor
        member: user:a@example.com
        resourceRef:
          kind: LoggingLogView
          external: projects/p1/locations/eu/buckets/b/views/v
EOF
)
render "$f"
expect_line IAMPolicyMember p1-manual "    $LOGVIEW"
expect_line IAMPolicyMember p1-manual '    external: "projects/p1/locations/eu/buckets/b/views/v"'

# ---------------------------------------------------------------------------
case_ "review findings: guards and scalar handling"
f=$(values explicitfalse <<'EOF2'
projectName: p1
logging:
  logBucket:
    - name: a
      location: eu
      enableAnalytics: false
      view:
        - name: v
  logView:
    - name: nsview
      bucketRef:
        name: a
        namespace: "true"
EOF2
)
render "$f"
expect_line LoggingLogBucket p1-a '  enableAnalytics: false'
expect_line LoggingLogView p1-a-nsview '    namespace: "true"'
expect_fail "$(values r1 <<'EOF2'
logging:
  logBucket:
    - name: b
      location: eu
      customAnnotations:
        cnrm.cloud.google.com/deletion-policy: none
EOF2
)" "log bucket b customAnnotations cannot set"
expect_fail "$(values r2 <<'EOF2'
logging:
  logBucket:
    - name: b
      location: eu
      view:
        - name: v
          customAnnotations:
            cnrm.cloud.google.com/project-id: other
EOF2
)" "log view v customAnnotations cannot set"
expect_fail "$(values r3 <<'EOF2'
logging:
  logBucket:
    - name: b
      location: eu
  logView:
    - name: _AllLogs
      existing: true
      bucketRef:
        name: b
        namespace: elsewhere
      iamPolicyMember:
        - name: g
          role: roles/logging.viewAccessor
          member: user:a@example.com
EOF2
)" "existing: true with bucketRef.namespace"
expect_fail "$(values r4 <<'EOF2'
iam:
  - iamPolicyMember:
      - name: g
        role: roles/viewer
        members:
          - user:ann.smith@example.com
          - user:ann-smith@example.com
EOF2
)" "generate the same name"
expect_fail "$(values r5 <<'EOF2'
iam:
  - iamPolicyMember:
      - name: g
        role: roles/iam.workloadIdentityUser
        members:
          - principal://iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/subject/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
EOF2
)" "longer than 253 characters"
# A numeric orgId must not render as %!s(float64=...).
f=$(values numorg <<'EOF2'
projectName: p1
logging:
  logBucket:
    - name: o
      resourceID: _Default
      location: global
      organization:
        orgId: 123
      view:
        - name: v
EOF2
)
render "$f"
expect_line LoggingLogView p1-o-v '    external: "organizations/123"'

# ---------------------------------------------------------------------------
case_ "orgPolicy: nothing renders unless it is set"
render /dev/null
expect_count OrgPolicyPolicy 0

case_ "orgPolicy: Vertex AI structured outputs on the chart's project"
f=$(values op1 <<'EOF'
projectName: p1
orgPolicy:
  - constraint: vertexai.allowedPartnerModelFeatures
    spec:
      inheritFromParent: true
      rules:
        - values:
            allowedValues:
              - publishers/anthropic/models/claude-opus-5-5:structured_outputs
              - publishers/anthropic/models/claude-sonnet-5-5:structured_outputs
EOF
)
render "$f"
expect_count OrgPolicyPolicy 1
OP=p1-vertexai-allowedpartnermodelfeatures
expect_line OrgPolicyPolicy $OP 'apiVersion: orgpolicy.cnrm.cloud.google.com/v1beta1'
expect_line OrgPolicyPolicy $OP '  resourceID: "vertexai.allowedPartnerModelFeatures"'
expect_line OrgPolicyPolicy $OP '    cnrm.cloud.google.com/deletion-policy: "abandon"'
expect_no_line OrgPolicyPolicy $OP '    cnrm.cloud.google.com/project-id: p1'
# OrgPolicyPolicy takes the bare project ID, not projects/<id>.
expect_line OrgPolicyPolicy $OP '  projectRef:'
expect_line OrgPolicyPolicy $OP '    external: "p1"'
expect_line OrgPolicyPolicy $OP '  spec:'
expect_line OrgPolicyPolicy $OP '    inheritFromParent: true'
expect_line OrgPolicyPolicy $OP '        - publishers/anthropic/models/claude-opus-5-5:structured_outputs'
expect_line OrgPolicyPolicy $OP '        - publishers/anthropic/models/claude-sonnet-5-5:structured_outputs'
expect_no_line OrgPolicyPolicy $OP '  dryRunSpec:'
expect_no_line OrgPolicyPolicy $OP '    reset: false'

case_ "orgPolicy: constraints/ prefix, name, deletion, annotations, resourceID"
f=$(values op2 <<'EOF'
projectName: p1
allowResourceDeletion: true
orgPolicy:
  - constraint: constraints/vertexai.allowedPartnerModelFeatures
    customAnnotations:
      owner: ops
    spec:
      rules:
        - allowAll: true
  - name: kept
    constraint: compute.disableSerialPortAccess
    resourceID: constraints-override
    allowResourceDeletion: false
    spec:
      rules:
        - enforce: false
EOF
)
render "$f"
expect_count OrgPolicyPolicy 2
expect_line OrgPolicyPolicy p1-vertexai-allowedpartnermodelfeatures '  resourceID: "vertexai.allowedPartnerModelFeatures"'
expect_line OrgPolicyPolicy p1-vertexai-allowedpartnermodelfeatures '    cnrm.cloud.google.com/deletion-policy: "none"'
expect_line OrgPolicyPolicy p1-vertexai-allowedpartnermodelfeatures '    owner: "ops"'
expect_line OrgPolicyPolicy p1-vertexai-allowedpartnermodelfeatures '    - allowAll: true'
expect_line OrgPolicyPolicy p1-kept '  resourceID: "constraints-override"'
expect_line OrgPolicyPolicy p1-kept '    cnrm.cloud.google.com/deletion-policy: "abandon"'
# An explicit false is a value, not an absent field.
expect_line OrgPolicyPolicy p1-kept '    - enforce: false'

case_ "orgPolicy: parents"
f=$(values op3 <<'EOF'
projectName: p1
orgPolicy:
  - name: by-external
    constraint: a.b
    projectRef:
      external: other-project
    spec: {inheritFromParent: true}
  - name: by-name
    constraint: a.b
    projectRef:
      name: other-project
      namespace: other-ns
      kind: Project
    spec: {inheritFromParent: true}
  - name: folder-external
    constraint: a.b
    folderRef:
      external: "8675309"
    spec: {inheritFromParent: true}
  - name: folder-name
    constraint: a.b
    folderRef:
      name: my-folder
      namespace: other-ns
    spec: {inheritFromParent: true}
  - name: org
    constraint: a.b
    organizationRef:
      external: "1234567890"
    spec: {inheritFromParent: true}
EOF
)
render "$f"
expect_count OrgPolicyPolicy 5
expect_line OrgPolicyPolicy p1-by-external '    external: "other-project"'
expect_line OrgPolicyPolicy p1-by-name '    name: other-project'
expect_line OrgPolicyPolicy p1-by-name '    namespace: other-ns'
expect_line OrgPolicyPolicy p1-by-name '    kind: Project'
expect_no_line OrgPolicyPolicy p1-by-name '    external: "p1"'
expect_line OrgPolicyPolicy p1-folder-external '  folderRef:'
expect_line OrgPolicyPolicy p1-folder-external '    external: "8675309"'
expect_no_line OrgPolicyPolicy p1-folder-external '  projectRef:'
expect_line OrgPolicyPolicy p1-folder-name '    name: my-folder'
expect_line OrgPolicyPolicy p1-folder-name '    namespace: other-ns'
expect_line OrgPolicyPolicy p1-org '  organizationRef:'
expect_line OrgPolicyPolicy p1-org '    external: "1234567890"'
expect_no_line OrgPolicyPolicy p1-org '  projectRef:'

case_ "orgPolicy: every rule field, spec and dryRunSpec"
f=$(values op4 <<'EOF'
projectName: p1
orgPolicy:
  - name: all-fields
    constraint: x.y
    spec:
      inheritFromParent: false
      rules:
        - values:
            allowedValues: [a, b]
            deniedValues: []
          condition:
            expression: "resource.matchTag('1/env', 'prod')"
            title: Prod only
            description: Tagged prod
            location: values.yaml
        - denyAll: false
    dryRunSpec:
      reset: false
      rules:
        - enforce: true
          parameters:
            allowAnyGKEPath: true
            allowPaths: [p1]
            allowedAWSAccountIDs: ["123456789012"]
            allowedDataSources: [d]
            allowedDomains: ["@example.com"]
            allowedEgressFQDNs: [e.example.com]
            allowedEncryptions: [AES]
            allowedMemberSubjects: [m]
            allowedParents: [organizations/1]
            allowedPreviewFeatures: [f]
            allowedPrincipalSets: [ps]
            allowedProviders: [pr]
            allowedRetentionDurationSeconds: 1000000
            allowedRetentionPeriods: [P1D]
            allowedSchemes: [https]
            allowedServiceList: [sl]
            allowedServices: [s]
            defaultAWSProvider: aws
            defaultXMLServiceProvider: xml
            deniedEditions: [ENTERPRISE]
            enforcedProjects: [p]
            minimumDestroyScheduleDurationInDays: 7
            nonFIPSMachineTypes: [n1]
  - name: dry-only
    constraint: x.z
    dryRunSpec:
      rules:
        - allowAll: true
  - name: resets
    constraint: x.r
    spec:
      reset: true
EOF
)
render "$f"
expect_count OrgPolicyPolicy 3
A=p1-all-fields
expect_line OrgPolicyPolicy $A '    inheritFromParent: false'
expect_line OrgPolicyPolicy $A '        allowedValues:'
expect_line OrgPolicyPolicy $A '        deniedValues: []'
expect_line OrgPolicyPolicy $A '        expression: resource.matchTag('"'"'1/env'"'"', '"'"'prod'"'"')'
expect_line OrgPolicyPolicy $A '        title: Prod only'
expect_line OrgPolicyPolicy $A '        description: Tagged prod'
expect_line OrgPolicyPolicy $A '        location: values.yaml'
expect_line OrgPolicyPolicy $A '    - denyAll: false'
expect_line OrgPolicyPolicy $A '  dryRunSpec:'
expect_line OrgPolicyPolicy $A '    reset: false'
expect_line OrgPolicyPolicy $A '    - enforce: true'
expect_line OrgPolicyPolicy $A '        allowAnyGKEPath: true'
expect_line OrgPolicyPolicy $A '        allowedAWSAccountIDs:'
expect_line OrgPolicyPolicy $A '        - "123456789012"'
expect_line OrgPolicyPolicy $A '        - '"'"'@example.com'"'"
# Integers must not render in scientific notation (1e+06).
expect_line OrgPolicyPolicy $A '        allowedRetentionDurationSeconds: 1000000'
expect_line OrgPolicyPolicy $A '        minimumDestroyScheduleDurationInDays: 7'
expect_line OrgPolicyPolicy $A '        defaultAWSProvider: aws'
expect_line OrgPolicyPolicy $A '        defaultXMLServiceProvider: xml'
expect_line OrgPolicyPolicy $A '        nonFIPSMachineTypes:'
expect_no_line OrgPolicyPolicy p1-dry-only '  spec:'
expect_line OrgPolicyPolicy p1-dry-only '  dryRunSpec:'
expect_line OrgPolicyPolicy p1-resets '    reset: true'
expect_no_line OrgPolicyPolicy p1-resets '    rules:'

case_ "orgPolicy: scenarios (examples/09)"
render "$CHART_DIR/examples/09-org-policy.yaml"
expect_count OrgPolicyPolicy 10
S=ex09-sample
# Vertex AI structured outputs: one allowedValues entry per model, inheriting the parent.
expect_line OrgPolicyPolicy $S-vertexai-allowedpartnermodelfeatures '    inheritFromParent: true'
expect_line OrgPolicyPolicy $S-vertexai-allowedpartnermodelfeatures '        - publishers/anthropic/models/claude-opus-5-5:structured_outputs'
expect_line OrgPolicyPolicy $S-vertexai-allowedpartnermodelfeatures '        - publishers/anthropic/models/claude-sonnet-5-5:structured_outputs'
# Boolean, enforced.
expect_line OrgPolicyPolicy $S-compute-disableserialportaccess '    - enforce: true'
# Boolean with a tag exemption: a conditional enforce: false and one unconditional enforce: true.
expect_line OrgPolicyPolicy $S-storage-uniformbucketlevelaccess '    - enforce: true'
expect_line OrgPolicyPolicy $S-storage-uniformbucketlevelaccess '        expression: resource.matchTag('"'"'123456789012/environment'"'"', '"'"'sandbox'"'"')'
expect_line OrgPolicyPolicy $S-storage-uniformbucketlevelaccess '      enforce: false'
# List with a value group, as the root of the hierarchy.
expect_line OrgPolicyPolicy $S-gcp-resourcelocations '    inheritFromParent: false'
expect_line OrgPolicyPolicy $S-gcp-resourcelocations '        - in:us-locations'
# denyAll, and allowAll on another project, with the same constraint and distinct names.
expect_line OrgPolicyPolicy $S-compute-vmexternalipaccess '    - denyAll: true'
expect_line OrgPolicyPolicy $S-compute-vmexternalipaccess '    external: "ex09-sample"'
expect_line OrgPolicyPolicy $S-sandbox-vm-external-ip '  resourceID: "compute.vmExternalIpAccess"'
expect_line OrgPolicyPolicy $S-sandbox-vm-external-ip '    external: "ex09-sandbox"'
expect_line OrgPolicyPolicy $S-sandbox-vm-external-ip '    - allowAll: true'
# Dry run only, and reset.
expect_line OrgPolicyPolicy $S-gcp-restrictserviceusage '  dryRunSpec:'
expect_no_line OrgPolicyPolicy $S-gcp-restrictserviceusage '  spec:'
expect_line OrgPolicyPolicy $S-sql-restrictpublicip '    reset: true'
# Managed constraint with parameters.
expect_line OrgPolicyPolicy $S-essentialcontacts-managed-allowedcontactdomains '        allowedDomains:'
expect_line OrgPolicyPolicy $S-essentialcontacts-managed-allowedcontactdomains '        - '"'"'@example.com'"'"

case_ "orgPolicy: validation"
expect_fail "$(values opf1 <<'EOF'
orgPolicy:
  - spec: {inheritFromParent: true}
EOF
)" "orgPolicy requires constraint"
expect_fail "$(values opf2 <<'EOF'
orgPolicy:
  - constraint: a.b
EOF
)" "orgPolicy a.b requires spec or dryRunSpec"
expect_fail "$(values opf3 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec: {inheritFromParent: true}
    projectRef: {external: p}
    folderRef: {external: "1"}
EOF
)" "accepts only one of projectRef, folderRef, or organizationRef"
expect_fail "$(values opf4 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec: {inheritFromParent: true}
    organizationRef: {name: org}
EOF
)" "organizationRef accepts external only"
expect_fail "$(values opf5 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec: {inheritFromParent: true}
    organizationRef: {foo: 1}
EOF
)" "organizationRef requires external"
expect_fail "$(values opf6 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec: {inheritFromParent: true}
    projectRef: {kind: Project}
EOF
)" "projectRef requires external or name"
expect_fail "$(values opf7 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec: {inheritFromParent: true}
    customAnnotations:
      cnrm.cloud.google.com/deletion-policy: none
EOF
)" "customAnnotations cannot set"
expect_fail "$(values opf8 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec: {inheritFromParent: true}
  - constraint: a.b
    spec: {inheritFromParent: true}
EOF
)" "another orgPolicy entry already uses"
expect_fail "$(values opf9 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec: {}
EOF
)" "needs inheritFromParent, reset, or rules"
expect_fail "$(values opf10 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec: {inheritFromParen: true}
EOF
)" "has unknown field inheritFromParen"
expect_fail "$(values opf11 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec: {inheritFromParent: "true"}
EOF
)" "inheritFromParent must be true or false"
expect_fail "$(values opf12 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      rules: {values: {allowedValues: [a]}}
EOF
)" "spec.rules must be a list"
expect_fail "$(values opf13 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      reset: true
      rules:
        - allowAll: true
EOF
)" "reset: true needs empty rules"
expect_fail "$(values opf14 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      reset: true
      inheritFromParent: true
EOF
)" "reset: true needs empty rules"
expect_fail "$(values opf15 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      rules:
        - allowAll: true
          denyAll: false
EOF
)" "accepts only one of values, allowAll, denyAll, or enforce"
expect_fail "$(values opf16 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      rules:
        - values: {allowedValues: [a]}
          enforce: true
EOF
)" "accepts only one of values, allowAll, denyAll, or enforce"
expect_fail "$(values opf17 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      rules:
        - condition: {expression: "true"}
EOF
)" "requires one of values, allowAll, denyAll, enforce, or parameters"
expect_fail "$(values opf18 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      rules:
        - allowAl: true
EOF
)" "rules[0] has unknown field allowAl"
expect_fail "$(values opf19 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      rules:
        - allowAll: "yes"
EOF
)" "allowAll must be true or false"
expect_fail "$(values opf20 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      rules:
        - values: {allowedValue: [a]}
EOF
)" "values has unknown field allowedValue"
expect_fail "$(values opf21 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      rules:
        - values: {allowedValues: a}
EOF
)" "values.allowedValues must be a list of strings"
expect_fail "$(values opf22 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      rules:
        - values: {allowedValues: [1]}
EOF
)" "values.allowedValues entries must be strings"
expect_fail "$(values opf23 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      rules:
        - allowAll: true
          condition: {title: no expression}
EOF
)" "condition.expression is required"
expect_fail "$(values opf24 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      rules:
        - allowAll: true
          condition: {expression: "true", titel: typo}
EOF
)" "condition has unknown field titel"
expect_fail "$(values opf25 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      rules:
        - enforce: true
          parameters: {allowedDomain: [x]}
EOF
)" "parameters has unknown field allowedDomain"
expect_fail "$(values opf26 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      rules:
        - enforce: true
          parameters: {allowedDomains: x}
EOF
)" "parameters.allowedDomains must be a list of strings"
expect_fail "$(values opf27 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      rules:
        - enforce: true
          parameters: {allowedRetentionDurationSeconds: "3600"}
EOF
)" "parameters.allowedRetentionDurationSeconds must be an integer"
expect_fail "$(values opf28 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      rules:
        - enforce: true
          parameters: {allowAnyGKEPath: "true"}
EOF
)" "parameters.allowAnyGKEPath must be true or false"
expect_fail "$(values opf29 <<'EOF'
orgPolicy:
  - constraint: a.b
    spec:
      rules:
        - enforce: true
          parameters: {defaultAWSProvider: 1}
EOF
)" "parameters.defaultAWSProvider must be a string"
expect_fail "$(values opf30 <<'EOF'
orgPolicy:
  - constraint: a.b
    dryRunSpec:
      rules:
        - allowAll: true
          denyAll: true
EOF
)" "dryRunSpec.rules[0] accepts only one of"

# ---------------------------------------------------------------------------
case_ "ids: renders, and rejects what the CRD requires being unset"
f=$(values ids <<'YAML'
projectName: p1
ids:
  - name: e1
    networkRefName: n1
    severity: LOW
    location: us-central1-a
    threatExceptions: [T1, T2]
  - name: e2
    sharedVpc:
      hostProject: host1
      network: shared-net
    severity: HIGH
    location: us-east1-b
YAML
)
render "$f"
expect_count CloudIDSEndpoint 2
expect_line CloudIDSEndpoint p1-e1 '  resourceID: e1'
expect_line CloudIDSEndpoint p1-e1 '    name: p1-n1'
expect_line CloudIDSEndpoint p1-e1 '  severity: LOW'
expect_line CloudIDSEndpoint p1-e1 '  location: us-central1-a'
expect_line CloudIDSEndpoint p1-e1 '    - T1'
expect_line CloudIDSEndpoint p1-e2 '    external: projects/host1/global/networks/shared-net'
expect_no_line CloudIDSEndpoint p1-e2 'threatExceptions:'
expect_fail "$(values ids_noname <<'YAML'
projectName: p1
ids:
  - networkRefName: n1
    severity: LOW
    location: z
YAML
)" "ids requires name"
expect_fail "$(values ids_nonet <<'YAML'
projectName: p1
ids:
  - name: e1
    severity: LOW
    location: z
YAML
)" "ids e1 requires networkRefName or sharedVpc"
expect_fail "$(values ids_nosev <<'YAML'
projectName: p1
ids:
  - name: e1
    networkRefName: n1
    location: z
YAML
)" "ids e1 requires severity"
expect_fail "$(values ids_noloc <<'YAML'
projectName: p1
ids:
  - name: e1
    networkRefName: n1
    severity: LOW
YAML
)" "ids e1 requires location"

# ---------------------------------------------------------------------------
case_ "snc: renders, and rejects what the CRD requires being unset"
f=$(values snc <<'YAML'
projectName: p1
snc:
  - name: c1
    networkRefName: n1
    reservedPeeringRanges:
      - name: r1
    service: servicenetworking.googleapis.com
YAML
)
render "$f"
expect_line ServiceNetworkingConnection p1-c1 '    name: p1-n1'
expect_line ServiceNetworkingConnection p1-c1 '    - name: p1-r1'
expect_line ServiceNetworkingConnection p1-c1 '  service: servicenetworking.googleapis.com'
expect_fail "$(values snc_noname <<'YAML'
projectName: p1
snc:
  - networkRefName: n1
YAML
)" "snc requires name"
expect_fail "$(values snc_nonet <<'YAML'
projectName: p1
snc:
  - name: c1
    reservedPeeringRanges: [{name: r1}]
    service: s
YAML
)" "snc c1 requires networkRefName or sharedVpc"
expect_fail "$(values snc_noranges <<'YAML'
projectName: p1
snc:
  - name: c1
    networkRefName: n1
    service: s
YAML
)" "snc c1 requires reservedPeeringRanges"
expect_fail "$(values snc_nosvc <<'YAML'
projectName: p1
snc:
  - name: c1
    networkRefName: n1
    reservedPeeringRanges: [{name: r1}]
YAML
)" "snc c1 requires service"

# ---------------------------------------------------------------------------
case_ "dns: renders, and rejects records that cannot be valid"
f=$(values dns <<'YAML'
projectName: p1
staticIp:
  - name: lb
    location: global
dns:
  zone:
    - name: example.com
      description: d
      dnssecConfigState: off
      visibility: public
      record:
        - name: www.example.com
          type: A
          ttl: 300
          rrdatas: ["1.1.1.1"]
        - name: lb.example.com
          type: A
          ttl: 300
          computeAddress: lb
  record:
    - name: api.example.com
      type: TXT
      ttl: 60
      dnsZone: example-com
      rrdatas: [hello]
YAML
)
render "$f"
expect_count DNSManagedZone 1
expect_count DNSRecordSet 3
expect_line DNSRecordSet p1-www-example-com-a '  type: A'
expect_line DNSRecordSet p1-www-example-com-a '    name: example-com'
expect_line DNSRecordSet p1-lb-example-com-a '      kind: ComputeAddress'
expect_line DNSRecordSet p1-api-example-com-txt '    name: example-com'
expect_line DNSRecordSet p1-api-example-com-txt '      - "\"hello\""'
ZONE='dns:
  zone:
    - name: example.com
      description: d
      dnssecConfigState: off
      visibility: public
      record:'
expect_fail "$(values dns_nozone <<'YAML'
projectName: p1
dns:
  zone:
    - description: d
YAML
)" "dns.zone requires name"
expect_fail "$(printf 'projectName: p1\n%s\n        - type: A\n          rrdatas: ["1.1.1.1"]\n' "$ZONE" | values dns_rec_noname)" "dns.zone example.com: every record requires name"
expect_fail "$(printf 'projectName: p1\n%s\n        - name: www.example.com\n          rrdatas: ["1.1.1.1"]\n' "$ZONE" | values dns_rec_notype)" "dns.zone example.com: record www.example.com requires type"
expect_fail "$(printf 'projectName: p1\n%s\n        - name: www.example.com\n          type: A\n          ttl: 300\n' "$ZONE" | values dns_rec_nodata)" "record www.example.com (A) requires rrdatas or computeAddress"
expect_fail "$(values dns_top_nozone <<'YAML'
projectName: p1
dns:
  record:
    - name: www.example.com
      type: A
      rrdatas: ["1.1.1.1"]
YAML
)" "dns.record www.example.com (A) requires dnsZone"
expect_fail "$(values dns_top_nodata <<'YAML'
projectName: p1
dns:
  record:
    - name: www.example.com
      type: A
      dnsZone: z
YAML
)" "dns.record www.example.com (A) requires rrdatas or computeAddress"
expect_fail "$(values dns_top_notype <<'YAML'
projectName: p1
dns:
  record:
    - name: www.example.com
      dnsZone: z
      rrdatas: ["1.1.1.1"]
YAML
)" "dns.record www.example.com requires type"

# ---------------------------------------------------------------------------
case_ "externalSecrets: optional fields stay optional, required ones are checked"
f=$(values es <<'YAML'
projectName: p1
externalSecrets:
  - secretName: s1
    secretStoreName: st
    secretStoreKind: SecretStore
    data:
      - secretKey: a
        remoteSecretKey: remote-a
YAML
)
render "$f"
# refreshInterval and secretCreationPolicy were never required: the operator defaults them.
expect_doc ExternalSecret s1
expect_line ExternalSecret s1 '        key: remote-a'
expect_fail "$(values es_noname <<'YAML'
projectName: p1
externalSecrets:
  - secretStoreName: st
YAML
)" "externalSecrets requires secretName"
expect_fail "$(values es_nokey <<'YAML'
projectName: p1
externalSecrets:
  - secretName: s1
    data:
      - remoteSecretKey: r
YAML
)" "externalSecrets s1: every data entry requires secretKey"
expect_fail "$(values es_noremote <<'YAML'
projectName: p1
externalSecrets:
  - secretName: s1
    data:
      - secretKey: a
YAML
)" "externalSecrets s1: data entry a requires remoteSecretKey"

# ---------------------------------------------------------------------------
case_ "example 10: network references use the chart-prefixed name exactly once"
render "$CHART_DIR/examples/10-cloud-ids.yaml"
expect_line ComputeAddress ex10-sample-ex10-ids-range '    name: ex10-sample-ex10-net'
expect_line CloudIDSEndpoint ex10-sample-ex10-ids-endpoint '    name: ex10-sample-ex10-net'

# ---------------------------------------------------------------------------
case_ "example 05: the Slack channel reads the Secret that the ExternalSecret creates"
render "$CHART_DIR/examples/05-monitoring-routing-and-compute.yaml"
expect_doc ExternalSecret ex05-sample-slack-secret
expect_line MonitoringNotificationChannel ex05-sample-ex05-slack '          name: ex05-sample-slack-secret'
expect_line MonitoringNotificationChannel ex05-sample-ex05-slack '          key: auth-token'
expect_line ExternalSecret ex05-sample-slack-secret '    - secretKey: auth-token'

# ---------------------------------------------------------------------------
case_ "notification channel: displayName is not rendered (the CRD has no such field)"
f=$(values nc <<'YAML'
projectName: p1
monitoring:
  - name: ""
    notificationChannel:
      - name: ch1
        type: email
        displayName: ignored
        labels:
          email_address: ops@example.com
    alertPolicy:
      - name: ap1
        displayName: Kept on the alert policy
        combiner: OR
        conditions:
          - displayName: Kept on the condition
            conditionAbsent:
              filter: 'metric.type = "x"'
              duration: 60s
YAML
)
render "$f"
expect_doc MonitoringNotificationChannel p1-ch1
expect_no_line MonitoringNotificationChannel p1-ch1 'displayName'
expect_line MonitoringNotificationChannel p1-ch1 '  type: email'
expect_line MonitoringAlertPolicy p1-ap1 '  displayName: "Kept on the alert policy"'

# ---------------------------------------------------------------------------
case_ "examples and defaults render, and every document parses"
render /dev/null
for ex in "$CHART_DIR"/examples/*.yaml; do
  if helm template t "$CHART_DIR" -f "$ex" >"$WORK/example.yaml" 2>"$WORK/err.txt"; then
    ok
    if python3 -c 'import yaml' 2>/dev/null; then
      if python3 -c 'import sys, yaml; list(yaml.safe_load_all(open(sys.argv[1])))' "$WORK/example.yaml" 2>"$WORK/err.txt"; then ok; else
        bad "$(basename "$ex") renders invalid YAML: $(cat "$WORK/err.txt")"
      fi
    fi
  else
    bad "$(basename "$ex") failed to render: $(cat "$WORK/err.txt")"
  fi
done

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
