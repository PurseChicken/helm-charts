{{/*
Get the project ID to use across all resources
Resolves in order: projectID -> projectName -> Release.Name
Input: root context (.)
Output: project ID string
Usage: include "cnrm-chart.projectID" .
*/}}
{{- define "cnrm-chart.projectID" -}}
{{- .Values.projectID | default (.Values.projectName | default .Release.Name) }}
{{- end }}

{{/*
Validate that both organizationId and projectFolderId are not set
Fails the deployment if both are specified since a project can only have one parent
Input: root context (.)
Output: none (fails on validation error)
Usage: include "cnrm-chart.validateProject" .
*/}}
{{- define "cnrm-chart.validateProject" -}}
{{- if and .Values.organizationId .Values.projectFolderId }}
{{- fail "Cannot specify both organizationId and projectFolderId" }}
{{- end }}
{{- end }}

{{/*
Sanitize a string to be a valid Kubernetes resource name
Input: a string value
Output: lowercase with special characters replaced by hyphens
Usage: include "cnrm-chart.sanitizeName" "My_String.Name"
*/}}
{{- define "cnrm-chart.sanitizeName" -}}
{{- $lowercase := lower . }}
{{- $dotsReplaced := mustRegexReplaceAll "\\." $lowercase "-" }}
{{- $underscoresReplaced := mustRegexReplaceAll "_" $dotsReplaced "-" }}
{{- $plusReplaced := mustRegexReplaceAll "\\+" $underscoresReplaced "-" }}
{{- mustRegexReplaceAll "[^a-z0-9-]" $plusReplaced "-" }}
{{- end }}

{{/*
Sanitize an email address for use in a Kubernetes resource name
Removes everything after @ and sanitizes the local part
Input: email address string
Output: sanitized string suitable for k8s resource name
Usage: include "cnrm-chart.sanitizeEmail" "user@example.com"
*/}}
{{- define "cnrm-chart.sanitizeEmail" -}}
{{- $removeAt := mustRegexReplaceAll "@.*$" . "" }}
{{- include "cnrm-chart.sanitizeName" $removeAt }}
{{- end }}

{{/*
Deletion policy annotation only
Generates just the deletion-policy annotation based on allowResourceDeletion
Input: dict with "allowResourceDeletion" key
Output: deletion-policy annotation (not indented)
Usage: include "cnrm-chart.deletionPolicy" (dict "allowResourceDeletion" $allowResourceDeletion)
*/}}
{{- define "cnrm-chart.deletionPolicy" -}}
{{- if .allowResourceDeletion }}
cnrm.cloud.google.com/deletion-policy: "none"
{{- else }}
cnrm.cloud.google.com/deletion-policy: "abandon"
{{- end }}
{{- end }}

{{/*
Standard CNRM annotations (deletion policy + project ID)
Generates the common Config Connector annotations used by most resources
Input: dict with "projectName" and "allowResourceDeletion" keys
Output: CNRM annotations block (not indented)
Usage: include "cnrm-chart.cnrmAnnotations" (dict "projectName" $projectName "allowResourceDeletion" $allowResourceDeletion)
*/}}
{{- define "cnrm-chart.cnrmAnnotations" -}}
{{- include "cnrm-chart.deletionPolicy" (dict "allowResourceDeletion" .allowResourceDeletion) }}
cnrm.cloud.google.com/project-id: {{ .projectName }}
{{- end }}

{{/*
Custom annotations from user configuration
Renders user-provided custom annotations with proper quoting
Input: dict with "annotations" key containing map of annotations
Output: custom annotations block (not indented)
Usage: include "cnrm-chart.customAnnotations" (dict "annotations" .customAnnotations)
*/}}
{{- define "cnrm-chart.customAnnotations" -}}
{{- if .annotations }}
{{- range $key, $value := .annotations }}
{{ $key }}: {{ $value | quote }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Generate a sanitized resource name with project prefix
Applies sanitization to ensure Kubernetes-compliant resource names
Input: dict with "projectName" and "name" keys
Output: formatted resource name (projectName-sanitizedName)
Usage: include "cnrm-chart.resourceName" (dict "projectName" $projectName "name" .clusterName)
Note: Sanitization is safe for all names - valid names remain unchanged, invalid names are fixed
*/}}
{{- define "cnrm-chart.resourceName" -}}
{{- $sanitized := include "cnrm-chart.sanitizeName" .name -}}
{{ .projectName }}-{{ $sanitized }}
{{- end }}

{{/*
Validate network reference configuration
Ensures that either local OR shared VPC references are used, not both
Also validates that paired fields are provided together
Input: dict with cluster configuration
Output: none (fails on validation error)
Usage: include "cnrm-chart.validateNetworkRefs" .
*/}}
{{- define "cnrm-chart.validateNetworkRefs" -}}
{{- if or .sharedVpcNetwork .sharedVpc }}
  {{- if or .networkName .subnetName }}
    {{- fail "Cannot use both Shared VPC and local VPC references. Use sharedVpcNetwork/sharedVpcSubnetwork OR sharedVpc object OR networkName/subnetName, not both." }}
  {{- end }}
  {{- if .sharedVpcNetwork }}
    {{- if not .sharedVpcSubnetwork }}
      {{- fail "sharedVpcSubnetwork is required when using sharedVpcNetwork" }}
    {{- end }}
  {{- end }}
  {{- if .sharedVpc }}
    {{- if not .sharedVpc.network }}
      {{- fail "sharedVpc.network is required" }}
    {{- end }}
    {{- if not .sharedVpc.subnetwork }}
      {{- fail "sharedVpc.subnetwork is required" }}
    {{- end }}
  {{- end }}
{{- else if .sharedVpcSubnetwork }}
  {{- fail "sharedVpcNetwork is required when using sharedVpcSubnetwork" }}
{{- else }}
  {{- if not .networkName }}
    {{- fail "networkName is required (or use sharedVpcNetwork/sharedVpcSubnetwork for Shared VPC)" }}
  {{- end }}
  {{- if not .subnetName }}
    {{- fail "subnetName is required (or use sharedVpcNetwork/sharedVpcSubnetwork for Shared VPC)" }}
  {{- end }}
{{- end }}
{{- end }}

{{/*
Build Shared VPC network path
Constructs the full GCP resource path for a Shared VPC network
Input: dict with "hostProject" and "network" keys
Output: projects/{hostProject}/global/networks/{network}
Usage: include "cnrm-chart.sharedVpcNetworkPath" (dict "hostProject" "host-proj" "network" "shared-net")
*/}}
{{- define "cnrm-chart.sharedVpcNetworkPath" -}}
projects/{{ .hostProject }}/global/networks/{{ .network }}
{{- end }}

{{/*
Build Shared VPC subnetwork path
Constructs the full GCP resource path for a Shared VPC subnetwork
Input: dict with "hostProject", "region", and "subnetwork" keys
Output: projects/{hostProject}/regions/{region}/subnetworks/{subnetwork}
Usage: include "cnrm-chart.sharedVpcSubnetworkPath" (dict "hostProject" "host-proj" "region" "us-central1" "subnetwork" "shared-subnet")
*/}}
{{- define "cnrm-chart.sharedVpcSubnetworkPath" -}}
projects/{{ .hostProject }}/regions/{{ .region }}/subnetworks/{{ .subnetwork }}
{{- end }}

{{/*
Get Shared VPC host project ID from top-level configuration
Retrieves the host project ID that service projects attach to
Input: root context (.)
Output: host project ID string or empty string
Usage: include "cnrm-chart.sharedVpcHostProject" .
*/}}
{{- define "cnrm-chart.sharedVpcHostProject" -}}
{{- if .Values.sharedVpc }}
{{- if .Values.sharedVpc.attachToHostProject }}
{{- .Values.sharedVpc.attachToHostProject }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Extract region from location (handles both regional and zonal locations)
Converts zone (e.g., "us-central1-a") to region (e.g., "us-central1")
Regional locations (e.g., "us-central1") pass through unchanged
Input: location string (region or zone)
Output: region string
Usage: include "cnrm-chart.extractRegion" "us-central1-a"
*/}}
{{- define "cnrm-chart.extractRegion" -}}
{{- if regexMatch "^[a-z]+-[a-z]+-[0-9]+-[a-z]$" . }}
{{- mustRegexReplaceAll "-[a-z]$" . "" }}
{{- else if regexMatch "^[a-z]+-[a-z]+[0-9]+-[a-z]$" . }}
{{- mustRegexReplaceAll "-[a-z]$" . "" }}
{{- else }}
{{- . }}
{{- end }}
{{- end }}

{{/*
Render networkRef for resources that support it
Supports two patterns:
1. networkRefName (local VPC) - converts to name with project prefix for resources in current project
2. sharedVpc object - auto-builds external path using host project for Shared VPC resources
Context expects: .context (root context), .projectName, .networkRefName, .sharedVpc
*/}}
{{- define "cnrm-chart.networkRef" -}}
{{- $sharedVpcHostProject := include "cnrm-chart.sharedVpcHostProject" .context }}
{{- if .sharedVpc }}
{{- $hostProj := .sharedVpc.hostProject | default $sharedVpcHostProject }}
{{- if not $hostProj }}
{{- fail "sharedVpc.hostProject is required (or set sharedVpc.attachToHostProject at the top level)" }}
{{- end }}
networkRef:
  external: {{ include "cnrm-chart.sharedVpcNetworkPath" (dict "hostProject" $hostProj "network" .sharedVpc.network) }}
{{- else if .networkRefName }}
networkRef:
  name: {{ include "cnrm-chart.resourceName" (dict "projectName" .projectName "name" .networkRefName) }}
{{- end }}
{{- end }}

{{/*
Render a Config Connector object reference (external selfLink/name, or Kubernetes name with project prefix)
Used by templates/computerouternat.yaml (natIps, drainNatIps, rules, subnetworkRef), computedisk.yaml (imageRef, snapshotRef, sourceDiskRef, resourcePolicies, asyncPrimaryDisk), computeinstancetemplate.yaml (disk and network refs, natIpRef), computeinstancegroupmanager.yaml (instanceTemplateRef, healthCheckRef, targetPools), ComputeRoute (network and next-hop refs), computefirewall (sourceServiceAccounts, targetServiceAccounts), monitoring alert policy notificationChannels, and similar patterns.
Input: dict with "projectName" and "ref" keys; ref may contain external, name, and/or namespace
See: https://cloud.google.com/config-connector/docs/reference/resource-docs/compute/computerouternat
*/}}
{{- define "cnrm-chart.gcpObjectRef" -}}
{{- if .ref.external }}
external: {{ .ref.external }}
{{- else if .ref.name }}
name: {{ include "cnrm-chart.resourceName" (dict "projectName" .projectName "name" .ref.name) }}
{{- end }}
{{- if .ref.namespace }}
namespace: {{ .ref.namespace }}
{{- end }}
{{- end }}

{{/*
Single-line / flow-style ref for YAML list items (avoids blank lines from block indentation).
*/}}
{{- define "cnrm-chart.gcpObjectRefFlow" -}}
{{- if .ref.namespace -}}
{ {{- if .ref.external }} external: {{ .ref.external | quote }}{{ else }} name: {{ include "cnrm-chart.resourceName" (dict "projectName" .projectName "name" .ref.name) | quote }}{{ end }}, namespace: {{ .ref.namespace | quote }} }
{{- else if .ref.external -}}
external: {{ .ref.external | quote }}
{{- else -}}
name: {{ include "cnrm-chart.resourceName" (dict "projectName" .projectName "name" .ref.name) }}
{{- end -}}
{{- end }}

{{/*
Project reference.
format "projects" (default) emits external: "projects/<projectID>".
format "id" emits the bare project ID. LoggingLogSink requires the bare ID.
An explicit projectRef is written as given. projectRef.name is the Project
resource's Kubernetes name, which this chart sets to the project ID.
*/}}
{{- define "cnrm-chart.projectRef" -}}
{{- if .projectRef -}}
{{- if and .projectRef.external .projectRef.name -}}
{{- fail "cnrm-chart: projectRef accepts external or name, not both" -}}
{{- end -}}
{{- if not (or .projectRef.external .projectRef.name) -}}
{{- fail "cnrm-chart: projectRef requires external or name" -}}
{{- end -}}
projectRef:
  {{- if .projectRef.external }}
  external: {{ .projectRef.external | quote }}
  {{- else }}
  name: {{ .projectRef.name }}
  {{- end }}
  {{- if .projectRef.namespace }}
  namespace: {{ .projectRef.namespace }}
  {{- end }}
  {{- if .projectRef.kind }}
  kind: {{ .projectRef.kind }}
  {{- end }}
{{- else if eq (.format | default "projects") "id" -}}
projectRef:
  external: {{ .projectName | quote }}
{{- else -}}
projectRef:
  external: {{ printf "projects/%s" .projectName | quote }}
{{- end -}}
{{- end -}}

{{/*
folderRef or organizationRef, or a projectRef when neither is set.
name is not project-prefixed: Folder, Organization, and Project Kubernetes
names are not run through cnrm-chart.resourceName.
*/}}
{{- define "cnrm-chart.parentRef" -}}
{{- $parents := 0 -}}
{{- if .projectRef }}{{ $parents = add $parents 1 }}{{ end -}}
{{- if .folderRef }}{{ $parents = add $parents 1 }}{{ end -}}
{{- if .organizationRef }}{{ $parents = add $parents 1 }}{{ end -}}
{{- if gt $parents 1 -}}
{{- fail (printf "cnrm-chart: %s accepts only one of projectRef, folderRef, or organizationRef" .label) -}}
{{- end -}}
{{- if .folderRef -}}
{{- if not (or .folderRef.external .folderRef.name) -}}
{{- fail (printf "cnrm-chart: %s folderRef requires external or name" .label) -}}
{{- end -}}
folderRef:
  {{- if .folderRef.external }}
  external: {{ .folderRef.external | quote }}
  {{- else }}
  name: {{ .folderRef.name }}
  {{- end }}
  {{- if .folderRef.namespace }}
  namespace: {{ .folderRef.namespace }}
  {{- end }}
{{- else if .organizationRef -}}
{{- if not (or .organizationRef.external .organizationRef.name) -}}
{{- fail (printf "cnrm-chart: %s organizationRef requires external or name" .label) -}}
{{- end -}}
organizationRef:
  {{- if .organizationRef.external }}
  external: {{ .organizationRef.external | quote }}
  {{- else }}
  name: {{ .organizationRef.name }}
  {{- end }}
  {{- if .organizationRef.namespace }}
  namespace: {{ .organizationRef.namespace }}
  {{- end }}
{{- else -}}
{{- include "cnrm-chart.projectRef" (dict "projectName" .projectName "projectRef" .projectRef "format" .format) -}}
{{- end -}}
{{- end -}}

{{/*
IAMPolicyMember.
Legacy project bindings (member + external) stay on the Project resource.
resourceRef targets another kind. memberFrom binds an identity that Config
Connector has to read from a referenced resource (log sink writer, service
identity, service account, SQL instance, or BigQuery connection).
defaultResourceRef is used when the member sets neither resourceRef nor external.
requireResourceRef fails instead of falling back to the project.
*/}}
{{- define "cnrm-chart.iamPolicyMember" -}}
{{- $projectName := .projectName -}}
{{- $m := .member -}}
{{- if not $m.name -}}
{{- fail "cnrm-chart: IAMPolicyMember requires name" -}}
{{- end -}}
{{- if not $m.role -}}
{{- fail (printf "cnrm-chart: IAMPolicyMember %s requires role" $m.name) -}}
{{- end -}}
{{- if and $m.member $m.memberFrom -}}
{{- fail (printf "cnrm-chart: IAMPolicyMember %s accepts member or memberFrom, not both" $m.name) -}}
{{- end -}}
{{- if and (not $m.member) (not $m.memberFrom) -}}
{{- fail (printf "cnrm-chart: IAMPolicyMember %s requires member or memberFrom" $m.name) -}}
{{- end -}}
{{- if and $m.resourceRef $m.external -}}
{{- fail (printf "cnrm-chart: IAMPolicyMember %s accepts resourceRef or external, not both" $m.name) -}}
{{- end -}}
{{- $deletion := .allowResourceDeletion -}}
{{- if hasKey $m "allowResourceDeletion" -}}
{{- $deletion = $m.allowResourceDeletion -}}
{{- end -}}
{{- $ref := $m.resourceRef -}}
{{- if and (not $ref) (not $m.external) .defaultResourceRef -}}
{{- $ref = .defaultResourceRef -}}
{{- end -}}
{{- if and .requireResourceRef (not $ref) (not $m.external) -}}
{{- fail (printf "cnrm-chart: IAMPolicyMember %s requires resourceRef" $m.name) -}}
{{- end -}}
{{- $api := "" -}}
{{- if $ref -}}
{{- if not $ref.kind }}{{ fail (printf "cnrm-chart: IAMPolicyMember %s resourceRef.kind is required" $m.name) }}{{ end -}}
{{- if not (or $ref.external $ref.name) }}{{ fail (printf "cnrm-chart: IAMPolicyMember %s resourceRef requires external or name" $m.name) }}{{ end -}}
{{- $api = $ref.apiVersion -}}
{{- if not $api -}}
{{- if eq $ref.kind "Project" }}{{ $api = "resourcemanager.cnrm.cloud.google.com/v1beta1" }}
{{- else if eq $ref.kind "IAMServiceAccount" }}{{ $api = "iam.cnrm.cloud.google.com/v1beta1" }}
{{- else if eq $ref.kind "PubSubTopic" }}{{ $api = "pubsub.cnrm.cloud.google.com/v1beta1" }}
{{- else if eq $ref.kind "PubSubSubscription" }}{{ $api = "pubsub.cnrm.cloud.google.com/v1beta1" }}
{{- else if eq $ref.kind "StorageBucket" }}{{ $api = "storage.cnrm.cloud.google.com/v1beta1" }}
{{- else if eq $ref.kind "SQLInstance" }}{{ $api = "sql.cnrm.cloud.google.com/v1beta1" }}
{{- else if eq $ref.kind "LoggingLogBucket" }}{{ $api = "logging.cnrm.cloud.google.com/v1beta1" }}
{{- else if eq $ref.kind "LoggingLogView" }}{{ $api = "logging.cnrm.cloud.google.com/v1beta1" }}
{{- else if eq $ref.kind "BigQueryDataset" }}{{ $api = "bigquery.cnrm.cloud.google.com/v1beta1" }}
{{- end -}}
{{- end -}}
{{- end -}}
apiVersion: iam.cnrm.cloud.google.com/v1beta1
kind: IAMPolicyMember
metadata:
  annotations:
    {{- include "cnrm-chart.deletionPolicy" (dict "allowResourceDeletion" $deletion) | nindent 4 }}
  name: {{ include "cnrm-chart.resourceName" (dict "projectName" $projectName "name" $m.name) }}
spec:
  {{- if $m.member }}
  member: {{ $m.member }}
  {{- else }}
  memberFrom:
    {{- $mf := $m.memberFrom -}}
    {{- $found := 0 -}}
    {{- range $key := list "logSinkRef" "serviceAccountRef" "serviceIdentityRef" "sqlInstanceRef" "bigQueryConnectionConnectionRef" -}}
    {{- if hasKey $mf $key }}{{ $found = add $found 1 }}{{ end -}}
    {{- end -}}
    {{- if ne $found 1 -}}
    {{- fail (printf "cnrm-chart: IAMPolicyMember %s memberFrom requires exactly one of logSinkRef, serviceAccountRef, serviceIdentityRef, sqlInstanceRef, bigQueryConnectionConnectionRef" $m.name) -}}
    {{- end -}}
    {{- if $mf.logSinkRef }}
    {{- if not $mf.logSinkRef.name }}{{ fail (printf "cnrm-chart: IAMPolicyMember %s logSinkRef.name is required" $m.name) }}{{ end }}
    logSinkRef:
      name: {{ include "cnrm-chart.resourceName" (dict "projectName" $projectName "name" $mf.logSinkRef.name) }}
      {{- if $mf.logSinkRef.namespace }}
      namespace: {{ $mf.logSinkRef.namespace }}
      {{- end }}
    {{- else if $mf.serviceAccountRef }}
    {{- if not $mf.serviceAccountRef.name }}{{ fail (printf "cnrm-chart: IAMPolicyMember %s serviceAccountRef.name is required" $m.name) }}{{ end }}
    serviceAccountRef:
      name: {{ include "cnrm-chart.resourceName" (dict "projectName" $projectName "name" $mf.serviceAccountRef.name) }}
      {{- if $mf.serviceAccountRef.namespace }}
      namespace: {{ $mf.serviceAccountRef.namespace }}
      {{- end }}
    {{- else if $mf.serviceIdentityRef }}
    {{- if not $mf.serviceIdentityRef.name }}{{ fail (printf "cnrm-chart: IAMPolicyMember %s serviceIdentityRef.name is required" $m.name) }}{{ end }}
    serviceIdentityRef:
      name: {{ include "cnrm-chart.resourceName" (dict "projectName" $projectName "name" $mf.serviceIdentityRef.name) }}
      {{- if $mf.serviceIdentityRef.namespace }}
      namespace: {{ $mf.serviceIdentityRef.namespace }}
      {{- end }}
    {{- else if $mf.sqlInstanceRef }}
    {{- if not $mf.sqlInstanceRef.name }}{{ fail (printf "cnrm-chart: IAMPolicyMember %s sqlInstanceRef.name is required" $m.name) }}{{ end }}
    sqlInstanceRef:
      name: {{ include "cnrm-chart.resourceName" (dict "projectName" $projectName "name" $mf.sqlInstanceRef.name) }}
      {{- if $mf.sqlInstanceRef.namespace }}
      namespace: {{ $mf.sqlInstanceRef.namespace }}
      {{- end }}
    {{- else if $mf.bigQueryConnectionConnectionRef }}
    {{- if not $mf.bigQueryConnectionConnectionRef.name }}{{ fail (printf "cnrm-chart: IAMPolicyMember %s bigQueryConnectionConnectionRef.name is required" $m.name) }}{{ end }}
    {{- if not $mf.bigQueryConnectionConnectionRef.type }}{{ fail (printf "cnrm-chart: IAMPolicyMember %s bigQueryConnectionConnectionRef.type is required" $m.name) }}{{ end }}
    bigQueryConnectionConnectionRef:
      name: {{ include "cnrm-chart.resourceName" (dict "projectName" $projectName "name" $mf.bigQueryConnectionConnectionRef.name) }}
      type: {{ $mf.bigQueryConnectionConnectionRef.type | quote }}
      {{- if $mf.bigQueryConnectionConnectionRef.namespace }}
      namespace: {{ $mf.bigQueryConnectionConnectionRef.namespace }}
      {{- end }}
    {{- end }}
  {{- end }}
  role: {{ $m.role }}
  {{- if $ref }}
  resourceRef:
    {{- if $api }}
    apiVersion: {{ $api }}
    {{- end }}
    kind: {{ $ref.kind }}
    {{- if $ref.external }}
    external: {{ $ref.external | quote }}
    {{- else if or (eq $ref.kind "Project") (eq $ref.kind "Folder") (eq $ref.kind "Organization") }}
    name: {{ $ref.name }}
    {{- else if eq $ref.kind "LoggingLogBucket" }}
    name: {{ $projectName }}-{{ $ref.name }}
    {{- else }}
    name: {{ include "cnrm-chart.resourceName" (dict "projectName" $projectName "name" $ref.name) }}
    {{- end }}
    {{- if $ref.namespace }}
    namespace: {{ $ref.namespace }}
    {{- end }}
  {{- else }}
  resourceRef:
    apiVersion: resourcemanager.cnrm.cloud.google.com/v1beta1
    kind: Project
    external: {{ default (printf "projects/%s" $projectName) $m.external | quote }}
  {{- end }}
  {{- with $m.condition }}
  condition:
    title: {{ .title | quote }}
    {{- if .description }}
    description: {{ .description | quote }}
    {{- end }}
    expression: {{ .expression | quote }}
  {{- end }}
{{- end -}}

{{/*
IAMPolicyMember list.
Renders one IAMPolicyMember per entry, each preceded by "---", through
cnrm-chart.iamPolicyMember. An entry can set members (a list) instead of member.
That renders one IAMPolicyMember per listed member, named <name>-<sanitized
member>, and every other field (role, condition, resourceRef, ...) is shared.
That declares a role once for many members. members cannot be combined with
member or memberFrom.
Input: dict with "projectName", "allowResourceDeletion", and "entries" (the list).
       "defaultResourceRef" and "requireResourceRef" pass through to
       cnrm-chart.iamPolicyMember.
*/}}
{{- define "cnrm-chart.iamPolicyMembers" -}}
{{- $args := omit . "entries" -}}
{{- range $entry := .entries }}
{{- if hasKey $entry "members" }}
{{- if not $entry.name }}
{{- fail "cnrm-chart: IAMPolicyMember requires name" }}
{{- end }}
{{- if or $entry.member $entry.memberFrom }}
{{- fail (printf "cnrm-chart: IAMPolicyMember %s accepts members or member/memberFrom, not both" $entry.name) }}
{{- end }}
{{- if not $entry.members }}
{{- fail (printf "cnrm-chart: IAMPolicyMember %s members must not be empty" $entry.name) }}
{{- end }}
{{- $seen := dict }}
{{- range $member := $entry.members }}
{{- $one := omit $entry "members" }}
{{- $_ := set $one "member" $member }}
{{- $_ := set $one "name" (printf "%s-%s" $entry.name (include "cnrm-chart.sanitizeName" $member)) }}
{{- $k8sName := include "cnrm-chart.resourceName" (dict "projectName" $args.projectName "name" $one.name) }}
{{- if gt (len $k8sName) 253 }}
{{- fail (printf "cnrm-chart: IAMPolicyMember %s: the name generated for member %s is longer than 253 characters. List this member as its own entry with a short name" $entry.name $member) }}
{{- end }}
{{- if hasKey $seen $k8sName }}
{{- fail (printf "cnrm-chart: IAMPolicyMember %s: members %s and %s generate the same name %s. List one as its own entry with a different name" $entry.name (get $seen $k8sName) $member $k8sName) }}
{{- end }}
{{- $_ := set $seen $k8sName $member }}
{{- $call := set (omit $args "") "member" $one }}
---
{{ include "cnrm-chart.iamPolicyMember" $call }}
{{- end }}
{{- else }}
{{- $call := set (omit $args "") "member" $entry }}
---
{{ include "cnrm-chart.iamPolicyMember" $call }}
{{- end }}
{{- end }}
{{- end -}}

{{/*
Parent reference for a log view: billingAccountRef, folderRef, organizationRef,
or projectRef. Renders nothing when none is set, because a LoggingLogView takes
its parent from bucketRef.
Input: dict with "label" and any one of "projectRef", "folderRef",
       "organizationRef", "billingAccountRef" (each external or name).
*/}}
{{- define "cnrm-chart.logParent" -}}
{{- if .billingAccountRef -}}
{{- if or .projectRef .folderRef .organizationRef -}}
{{- fail (printf "cnrm-chart: %s accepts only one of projectRef, folderRef, organizationRef, or billingAccountRef" .label) -}}
{{- end -}}
{{- if not (or .billingAccountRef.external .billingAccountRef.name) -}}
{{- fail (printf "cnrm-chart: %s billingAccountRef requires external or name" .label) -}}
{{- end -}}
billingAccountRef:
  {{- if .billingAccountRef.external }}
  external: {{ .billingAccountRef.external | quote }}
  {{- else }}
  name: {{ .billingAccountRef.name }}
  {{- end }}
  {{- if .billingAccountRef.namespace }}
  namespace: {{ .billingAccountRef.namespace }}
  {{- end }}
{{- else if or .projectRef .folderRef .organizationRef -}}
{{- include "cnrm-chart.parentRef" . -}}
{{- end -}}
{{- end -}}

{{/*
GCP resource path of a log bucket declared in logging.logBucket:
projects/<id>/locations/<location>/buckets/<bucket>, or the organizations/ or
billingAccounts/ equivalent. The bucket id is resourceID when set, else name.
Input: dict with "projectName" and "bucket" (the logBucket entry).
*/}}
{{- define "cnrm-chart.logBucketPath" -}}
{{- $parent := printf "projects/%s" .projectName -}}
{{- if .bucket.billing -}}
{{- $parent = printf "billingAccounts/%v" .bucket.billing.accountId -}}
{{- else if .bucket.organization -}}
{{- $parent = printf "organizations/%v" .bucket.organization.orgId -}}
{{- else if .bucket.folderRef -}}
{{- $parent = .bucket.folderRef.external | default (printf "folders/%s" .bucket.folderRef.name) -}}
{{- else if and .bucket.projectRef .bucket.projectRef.external -}}
{{- $parent = .bucket.projectRef.external | trimPrefix "projects/" | printf "projects/%s" -}}
{{- end -}}
{{- printf "%s/locations/%s/buckets/%s" $parent .bucket.location (.bucket.resourceID | default .bucket.name) -}}
{{- end -}}

{{/*
LoggingLogView and the IAMPolicyMembers granted on it. Output starts with "---".
A view with existing: true is a view Cloud Logging already provides (for example
_AllLogs, or a view created outside Git). No LoggingLogView is rendered. Config
Connector cannot grant on a view it does not manage by external name, so each
grant becomes a project-level IAMPolicyMember with the condition
resource.name == "<viewPath>", which is how Cloud Logging scopes a project role
to one view. The bucket has to be in a project.
Input: dict with
  "projectName", "allowResourceDeletion" (default for this view),
  "view" (the values entry: name, description, filter, location, resourceID,
        existing, customAnnotations, allowResourceDeletion, iamPolicyMember),
  "bucketLabel" (the bucket name used in Kubernetes names),
  "bucketRef" (dict: name already resolved to its Kubernetes name, or external;
        optional namespace and kind),
  "parent" (optional dict for cnrm-chart.logParent),
  "viewPath" (required with existing: projects/<id>/locations/<loc>/buckets/<bucket>/views/<view>).
*/}}
{{- define "cnrm-chart.logView" -}}
{{- $projectName := .projectName -}}
{{- $view := .view -}}
{{- if not $view.name -}}
{{- fail "cnrm-chart: log view requires name" -}}
{{- end -}}
{{- $deletion := .allowResourceDeletion -}}
{{- if hasKey $view "allowResourceDeletion" -}}
{{- $deletion = $view.allowResourceDeletion -}}
{{- end -}}
{{- if or (hasKey ($view.customAnnotations | default dict) "cnrm.cloud.google.com/deletion-policy") (hasKey ($view.customAnnotations | default dict) "cnrm.cloud.google.com/project-id") -}}
{{- fail (printf "cnrm-chart: log view %s customAnnotations cannot set cnrm.cloud.google.com/deletion-policy or cnrm.cloud.google.com/project-id. Use allowResourceDeletion" $view.name) -}}
{{- end -}}
{{- /* Built-in bucket and view names start with an underscore, which a Kubernetes name cannot. */ -}}
{{- $nameKey := printf "%s-%s" (trimPrefix "_" .bucketLabel) (trimPrefix "_" $view.name) -}}
{{- $grantRef := dict "apiVersion" "logging.cnrm.cloud.google.com/v1beta1" "kind" "LoggingLogView" -}}
{{- $entries := $view.iamPolicyMember -}}
{{- if $view.existing -}}
{{- if or $view.description $view.filter $view.location $view.resourceID $view.customAnnotations -}}
{{- fail (printf "cnrm-chart: log view %s is existing: true, so it is not managed; remove description, filter, location, resourceID, and customAnnotations" $view.name) -}}
{{- end -}}
{{- if not $view.iamPolicyMember -}}
{{- fail (printf "cnrm-chart: log view %s is existing: true and has no iamPolicyMember, so it renders nothing" $view.name) -}}
{{- end -}}
{{- if not .viewPath -}}
{{- fail (printf "cnrm-chart: log view %s is existing: true and needs the bucket location to build its path" $view.name) -}}
{{- end -}}
{{- $viewProject := regexFind "^projects/[^/]+" .viewPath | trimPrefix "projects/" -}}
{{- if not $viewProject -}}
{{- fail (printf "cnrm-chart: log view %s is existing: true on %s. Grants on an existing view are project-level conditional grants, so the bucket has to be in a project" $view.name .viewPath) -}}
{{- end -}}
{{- $grantRef = dict "kind" "Project" "external" (printf "projects/%s" $viewProject) -}}
{{- $condition := dict "title" (printf "Log view %s" $view.name) "description" .viewPath "expression" (printf "resource.name == %q" .viewPath) -}}
{{- $entries = list -}}
{{- range $view.iamPolicyMember -}}
{{- if or .condition .resourceRef .external -}}
{{- fail (printf "cnrm-chart: log view %s is existing: true, so grant %s sets its own condition. Remove condition, resourceRef, and external" $view.name .name) -}}
{{- end -}}
{{- $entries = append $entries (set (omit . "") "condition" $condition) -}}
{{- end -}}
{{- else -}}
{{- $_ := set $grantRef "name" $nameKey }}
---
apiVersion: logging.cnrm.cloud.google.com/v1beta1
kind: LoggingLogView
metadata:
  annotations:
    {{- include "cnrm-chart.cnrmAnnotations" (dict "projectName" $projectName "allowResourceDeletion" $deletion) | nindent 4 }}
    {{- if $view.customAnnotations }}
    {{- include "cnrm-chart.customAnnotations" (dict "annotations" $view.customAnnotations) | nindent 4 }}
    {{- end }}
  name: {{ include "cnrm-chart.resourceName" (dict "projectName" $projectName "name" $nameKey) }}
spec:
  resourceID: {{ $view.resourceID | default $view.name | quote }}
  bucketRef:
    {{- if .bucketRef.external }}
    external: {{ .bucketRef.external | quote }}
    {{- else }}
    name: {{ .bucketRef.name }}
    {{- end }}
    {{- if .bucketRef.namespace }}
    namespace: {{ .bucketRef.namespace | quote }}
    {{- end }}
    {{- if .bucketRef.kind }}
    kind: {{ .bucketRef.kind | quote }}
    {{- end }}
  {{- $parent := include "cnrm-chart.logParent" (merge (dict "label" (printf "log view %s" $view.name)) (.parent | default dict)) }}
  {{- if $parent }}
  {{- $parent | nindent 2 }}
  {{- end }}
  {{- if $view.description }}
  description: {{ $view.description | quote }}
  {{- end }}
  {{- if $view.filter }}
  filter: {{ $view.filter | quote }}
  {{- end }}
  {{- if $view.location }}
  location: {{ $view.location | quote }}
  {{- end }}
{{- end }}
{{- if $view.iamPolicyMember }}
{{- include "cnrm-chart.iamPolicyMembers" (dict "projectName" $projectName "allowResourceDeletion" $deletion "entries" $entries "defaultResourceRef" $grantRef) }}
{{- end }}
{{- end -}}