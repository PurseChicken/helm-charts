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
expect_no_line LoggingLogView $V '  projectRef:'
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
expect_line LoggingLogSink p1-default-sink '      name: p1-eu-logs'
expect_line LoggingLogSink p1-default-sink '  filter: "NOT LOG_ID(\"cloudaudit.googleapis.com/activity\")"'
expect_line LoggingLogSink p1-rollback '      external: "projects/p1/locations/global/buckets/_Default"'
# The sink's destination name has to match the bucket's Kubernetes name.
expect_doc LoggingLogBucket p1-eu-logs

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
