# cnrm-chart Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [v1.13.0] - 2026-12-23

### Added

- `k8s[].initialNodeCount` sets the cluster's `initialNodeCount` (default `1`, unchanged). It is immutable, so taking over an existing cluster needs the live value. Clusters without one report `0`, and rendering `1` fails with an immutable field error.

## [v1.12.0] - 2026-12-10

### Changed

- `logging.logSink[].destination.loggingLogBucketRefName` renders `loggingLogBucketRef.external` (`logging.googleapis.com/projects/<project>/locations/<location>/buckets/<bucket>`) instead of a name reference. Config Connector can fail to resolve the name reference (seen on 1.163.0: `unable to resolve missing value: project`). The path comes from the `logging.logBucket` entry, using its `resourceID`, else its `name`. Config Connector no longer waits for the bucket, so wait until it is Ready before the sink.
- `loggingLogBucketRefName` fails the render when the name is not in `logging.logBucket`, when the bucket is not in a project, or when its `projectRef` is a `name` other than this project. The same `projectRef.name` check applies to `logMetric[].loggingLogBucketRefName`, which rendered this project's path for a bucket in another project.
- `loggingLogBucketRef.external` on a sink must be `logging.googleapis.com/projects/<project>/locations/<location>/buckets/<bucket>`, because the API rejects the bare form the CRD describes. The bare form gets the prefix and anything else fails the render. This changes the rendered rollback in example 08.
- `loggingLogBucketRef.name` still renders unchanged and is documented as unreliable. Use `external`.

### Fixed

- Docs: the sink rollback destination in example 08 and the README lacked the `logging.googleapis.com/` prefix. The `values.yaml` samples used a mixed-case bucket name, which is not a valid Kubernetes name.

### Known issue

- A sink's default `writerIdentity` grant targets the destination log bucket, which has no IAM policy, so it cannot be applied. Set `resourceRef` to the destination project with `roles/logging.bucketWriter`. The default is unchanged because `IAMPolicyMember.resourceRef` is immutable.

## [v1.11.0] - 2026-12-10

### Added

- `orgPolicy`: [`OrgPolicyPolicy`](https://cloud.google.com/config-connector/docs/reference/resource-docs/orgpolicy/orgpolicypolicy). Every field of the resource is available: `spec` and `dryRunSpec` (`inheritFromParent`, `reset`, `rules[]` with `values`, `allowAll`, `denyAll`, `enforce`, `condition`, and `parameters`) and a `projectRef`, `folderRef`, or `organizationRef` parent, which defaults to the chart's project (the bare project ID). `constraint` is the policy name in Google Cloud and accepts a `constraints/` prefix. `name`, `resourceID`, `customAnnotations`, and `allowResourceDeletion` follow the other resources. Unknown fields, wrong types, and a rule that sets more than one of `values`, `allowAll`, `denyAll`, and `enforce` fail the render. Config Connector replaces the whole policy at the parent, and `inheritFromParent` is not defaulted. See the README before using it on a project that already has a policy.
- `examples/09-org-policy.yaml`: nine scenarios on a project: allowing Claude `structured_outputs` on Vertex AI through `constraints/vertexai.allowedPartnerModelFeatures`, a boolean constraint, a boolean constraint with a tag exemption, a list with a value group (`in:us-locations`), `denyAll`, `allowAll` on another project, an audit-only `dryRunSpec`, `reset`, and a managed constraint with `parameters`.
- `examples/10-cloud-ids.yaml`: a Cloud IDS endpoint (`ids`) with the private services access it needs (`staticIp` and `snc`).
- `examples/05-monitoring-routing-and-compute.yaml`: a Slack notification channel whose token comes from `externalSecrets`.
- `tests/run.sh`: render tests for `orgPolicy`, including every rule and `parameters` field and each validation failure, and for `ids`, `snc`, `dns`, and `externalSecrets`.
- `tests/validate-crds.py` (with `tests/requirements.txt`): renders the defaults and every example and checks each Config Connector resource against its CRD for one Config Connector release (`v1.161.0`, or `KCC_VERSION`). It reports a field the CRD does not have, a wrong type, a missing required field, and a kind or `apiVersion` that release does not serve. It needs network access and two Python packages (`jsonschema`, `PyYAML`). CI runs it, and `tests/run.sh`, on pull requests and before every release. The `kubectl apply --dry-run=client` step, which could not fail, is removed.

### Changed

- Missing required values now fail the render with a message instead of producing a resource Config Connector rejects: `ids` (`name`, `networkRefName` or `sharedVpc`, `severity`, `location`), `snc` (`name`, `networkRefName` or `sharedVpc`, `reservedPeeringRanges`, `service`), `dns.zone` (`name`) and its records, `dns.record` (`name`, `type`, `dnsZone`), a DNS record without `rrdatas` or `computeAddress`, and `externalSecrets` (`secretName`, and `secretKey` and `remoteSecretKey` in each `data` entry). Only input that already rendered an unusable resource is rejected. `refreshInterval`, `secretStoreName`, `secretStoreKind`, and `secretCreationPolicy` stay optional.
- `monitoring[].notificationChannel[].displayName` is no longer rendered. `MonitoringNotificationChannel` has no such field in the CRD (Config Connector v1.161.0), so the API server dropped it or flagged it, and it never reached Google Cloud. Alert policies and uptime checks keep their `displayName`.

### Fixed

- The `values.yaml` Slack notification channel sample used `sensitiveLabels.auth_token` and `displayName`. The CRD has `authToken` and no channel `displayName`, so a copy of the sample lost the token. The sample is corrected.
- `LoggingLogView` in v1.10.0 had no parent. The CRD requires exactly one of `projectRef`, `folderRef`, `organizationRef`, and `billingAccountRef`, and every view rendered by v1.10.0 (declared under `logging.logBucket[]` or in `logging.logView`) set none, so Config Connector's CRD does not accept it. If you applied v1.10.0 with views, upgrade to the release with this fix. Nothing else in v1.10.0 is affected, and a release without views renders as before. A view under a bucket now takes the bucket's parent. A top-level view takes an explicit parent first, then one derived from `bucketRef.external` (`projects/`, `folders/`, `organizations/`, and `billingAccounts/` paths), then the parent of a bucket in this chart, then the chart's project. A `bucketRef` with a `namespace` or an unrecognized path gets no default, so set a parent there. An explicit parent always wins. Rendered output changes only for views, such as the ones in `examples/08-regional-log-bucket-and-views.yaml`. Confirmed against the CRD at Config Connector v1.161.0, not yet against a live cluster.

The rendered output of the defaults and of every earlier example is identical, except for the views above and the Slack channel added to example 05.

## [v1.10.0] - 2026-12-10

### Added

- `logging.logBucket[].view` and `logging.logView`: [`LoggingLogView`](https://cloud.google.com/config-connector/docs/reference/resource-docs/logging/logginglogview). Views declared under a bucket take it as `bucketRef` and inherit its parent and deletion policy. `logView` covers a bucket this chart does not create (`bucketRefName`, or `bucketRef` with `external` or `name`) and accepts `projectRef`, `folderRef`, `organizationRef`, or `billingAccountRef`. The Kubernetes name is `<projectID>-<bucket>-<view>`.
- `iamPolicyMember` on a view grants on that view by default, including `roles/logging.viewAccessor`. `resourceRef` with `kind: LoggingLogView` now defaults its `apiVersion`. Grants on a managed view need a Config Connector release with `IAMPolicyMember` support for `LoggingLogView` (v1.161.0 or later, [k8s-config-connector #14804](https://github.com/GoogleCloudPlatform/k8s-config-connector/pull/14804)).
- `existing: true` on a view, for one Cloud Logging already provides (`_AllLogs`) or one created outside Git. No `LoggingLogView` is rendered. Config Connector cannot grant on a view it does not manage, so each grant is a project-level `IAMPolicyMember` with the condition `resource.name == "<view path>"`.
- `members` on every `iamPolicyMember` entry (`iam`, `pubsub`, and views): grants one role to a list of members, rendering one `IAMPolicyMember` named `<name>-<sanitized member>`. Entries with `member` or `memberFrom` render as before.
- `logging.logBucket[]`: `folderRef` and `projectRef` parents, `enableAnalytics`, `resourceID` (for a built-in bucket such as `_Default` whose name is not a valid Kubernetes name), `allowResourceDeletion`, and `customAnnotations`. `name` and `location` are now validated, and a bucket above a project (`billing`, `organization`, `folderRef`) must have `resourceID` `_Default` or `_Required`, the only buckets Cloud Logging has there.
- `logging.logMetric[].loggingLogBucketRefName`: a `logBucket` in this chart. Config Connector only supports the `external` form of `loggingLogBucketRef` on a metric, so the chart renders `projects/<projectID>/locations/<location>/buckets/<bucket>` from `logBucket`, and rejects a bucket that is not in a project.
- Docs for the `_Default` sink and restricted fields. A `logSink` with `resourceID: _Default` repoints the sink, so set `filter` and any `exclusions` to its current values (a sink with no filter routes every log entry), and `uniqueWriterIdentity: true` if its writer is not `cloud-logs@system.gserviceaccount.com`. Restricted fields have no Config Connector field: set them with `gcloud logging buckets create|update --restricted-fields=...`.
- `examples/08-regional-log-bucket-and-views.yaml`: an `eu` bucket with retention, `standard` and `postgres` views, grants, and a `_Default` sink repointed at the bucket.
- `tests/run.sh`: render tests for the logging, views, and `members` paths. CI runs it.

### Fixed

- `logging.logBucket[].description` is quoted, so a value with `:` or `#` no longer renders invalid YAML.

## [v1.9.0] - 2026-11-20

### Added

- `iamCustomRole`: project and organization [`IAMCustomRole`](https://cloud.google.com/config-connector/docs/reference/resource-docs/iam/iamcustomrole). `resourceID` keeps the GCP role id, including underscores, while the Kubernetes name is sanitized.
- `workloadIdentityPool` and nested `provider`: [`IAMWorkloadIdentityPool`](https://cloud.google.com/config-connector/docs/reference/resource-docs/iam/iamworkloadidentitypool) and [`IAMWorkloadIdentityPoolProvider`](https://cloud.google.com/config-connector/docs/reference/resource-docs/iam/iamworkloadidentitypoolprovider), including OIDC and AWS providers.
- `serviceIdentity`: [`ServiceIdentity`](https://cloud.google.com/config-connector/docs/reference/resource-docs/serviceusage/serviceidentity) for Google-managed service agents.
- `pubsub.topic` and `pubsub.subscription`: [`PubSubTopic`](https://cloud.google.com/config-connector/docs/reference/resource-docs/pubsub/pubsubtopic) and [`PubSubSubscription`](https://cloud.google.com/config-connector/docs/reference/resource-docs/pubsub/pubsubsubscription), including push with OIDC, retry, dead letter, BigQuery, and Cloud Storage delivery. Same-project Config Connector objects use `*RefName`. `external` keeps the GCP resource name for an unmanaged object or another project.
- `logging.logSink`: [`LoggingLogSink`](https://cloud.google.com/config-connector/docs/reference/resource-docs/logging/logginglogsink) for project, folder, and organization sinks. `writerIdentity` grants the sink's unique writer on a Pub/Sub topic or log bucket destination, or on an explicit `resourceRef`. Log bucket references keep the unsanitized bucket name used by `logging.logBucket`.
- `assetFeed`: [`AssetFeed`](https://cloud.google.com/config-connector/docs/reference/resource-docs/asset/assetfeed).
- `iam[].iamPolicyMember`: `resourceRef` for non-project resources and `memberFrom` for log sink writers, service identities, service accounts, SQL instances, and BigQuery connections. Existing project bindings are unchanged.
- Per-resource `allowResourceDeletion` on these new resources and on `iam` entries, so one set of objects can be deleted while the rest of the project stays on abandon.

## [v1.8.0] - 2026-07-27

### Added

- `k8s[].nodePool[].nodeConfig` / `templates/gke.yaml`: full [`ContainerNodePool`](https://cloud.google.com/config-connector/docs/reference/resource-docs/container/containernodepool#spec) `nodeConfig` support, including `spot`, `preemptible` (with validation that both cannot be `true` simultaneously), `advancedMachineFeatures`, `bootDiskKMSCryptoKeyRef`/`bootDiskKMSCryptoKeyRefName`, `confidentialNodes`, `ephemeralStorageConfig`, `ephemeralStorageLocalSsdConfig`, `fastSocket`, `gcfsConfig`, `guestAccelerator`, `gvnic`, `hostMaintenancePolicy`, `kubeletConfig`, `labels`, `linuxNodeConfig`, `localNvmeSsdBlockConfig`, `localSsdCount`, `loggingVariant`, `minCpuPlatform`, `nodeGroupRef`/`nodeGroupRefName`, `reservationAffinity`, `resourceLabels`, `sandboxConfig`, `serviceAccountRef`/`serviceAccountRefName`, `soleTenantConfig`, `taint`, `windowsNodeConfig`, and `workloadMetadataConfig`.
- `k8s[].nodePool[]` / `templates/gke.yaml`: added `namePrefix`, `networkConfig` (with `subnetworkRef`/`subnetworkRefName`), `nodeLocations`, `placementPolicy` (with `policyNameRef`/`policyNameRefName` referencing a `ComputeResourcePolicy`), `version`, and extended `autoscaling` to support `locationPolicy`, `totalMinNodeCount`, and `totalMaxNodeCount` (total limits automatically replace the per-zone `minNodeCount`/`maxNodeCount` when set), covering the remainder of the `ContainerNodePool` spec. All new object-style refs (`nodeGroupRef`, `serviceAccountRef`, `bootDiskKMSCryptoKeyRef`, `subnetworkRef`, `policyNameRef`) follow the chart's existing `*RefName` (project-prefixed) / raw `*Ref` (`external`/`name`/`namespace`) convention for consistency with other resources.

## [v1.7.0] - 2026-06-02

### Added

- `computeHealthCheck` / `templates/computehealthcheck.yaml`: [`ComputeHealthCheck`](https://cloud.google.com/config-connector/docs/reference/resource-docs/compute/computehealthcheck) — global or regional health checks with HTTP/HTTPS/HTTP2/TCP/SSL/gRPC probe types, thresholds, logging, and optional `resourceID` / `customAnnotations`.
- `computeInstanceTemplate` / `templates/computeinstancetemplate.yaml`: [`ComputeInstanceTemplate`](https://cloud.google.com/config-connector/docs/reference/resource-docs/compute/computeinstancetemplate) — instance templates with disk sources (`sourceDiskRefName` / `sourceImageRefName` / `sourceSnapshotRefName` or raw refs), network interfaces (`networkRefName` / `subnetworkRefName` / `sharedVpc`, `natIpRefName` for `ComputeAddress`), scheduling, service accounts, shielded VM, and related CNRM fields.
- `computeInstanceGroupManager` / `templates/computeinstancegroupmanager.yaml`: [`ComputeInstanceGroupManager`](https://cloud.google.com/config-connector/docs/reference/resource-docs/compute/computeinstancegroupmanager) — zonal or regional MIGs with `instanceTemplateRefName`, `healthCheckRefName` (auto-healing), canary `versions`, `updatePolicy`, `statefulPolicy`, `distributionPolicy`, and default `projectRef` to `projects/<projectID>`.

## [v1.6.0] - 2026-05-24

### Added

- `computeDisk` / `templates/computedisk.yaml`: [`ComputeDisk`](https://cloud.google.com/config-connector/docs/reference/resource-docs/compute/computedisk) — zonal and regional persistent disks with `location`, sizing/type, image/snapshot/source disk refs (`*RefName` or `*Ref`), encryption keys, guest OS features, replica zones, async primary disk, and zonal `resourcePolicies` attachment per CNRM spec.
- `computeResourcePolicy` / `templates/computeresourcepolicy.yaml`: [`ComputeResourcePolicy`](https://cloud.google.com/config-connector/docs/reference/resource-docs/compute/computeresourcepolicy) — snapshot schedule policies (daily/hourly/weekly), instance schedule policies, group placement policies, and disk consistency group policies.

## [v1.5.1] - 2026-03-31

### Fixed

- `monitoring[].alertPolicy` / `templates/monitoring.yaml`: `spec.resourceID` is rendered only when `resourceID` is set in values (import/acquisition). When omitted, nothing is forced in YAML—no default to `.name`, so you do not need to track or cross-reference GCP ids in values for normal policies.

## [v1.5.0] - 2026-03-31

### Added

- `computeInstance` / `templates/computeinstance.yaml`: [`ComputeInstance`](https://docs.cloud.google.com/config-connector/docs/reference/resource-docs/compute/computeinstance) — required `spec` (full CNRM shape via YAML, including optional `resourceID` inside `spec`), optional `allowStoppingForUpdate` (metadata annotation `cnrm.cloud.google.com/allow-stopping-for-update`), metadata `labels` / `customAnnotations`, standard CNRM annotations.
- `monitoring[].uptimeCheckConfig` / `templates/monitoring.yaml`: [`MonitoringUptimeCheckConfig`](https://docs.cloud.google.com/config-connector/docs/reference/resource-docs/monitoring/monitoringuptimecheckconfig) — optional `projectRef` (defaults to `external: projects/<projectID>`), `displayName`, `timeout`, optional `resourceID`, `period`, `contentMatchers`, `selectedRegions`, `monitoredResource`, `httpCheck`, `tcpCheck`, `resourceGroup`, metadata `labels` / `customAnnotations`.
- `ComputeRouterNAT` support via `computeRouterNat` in `templates/computerouternat.yaml` (Cloud NAT on a Cloud Router), including optional rules, subnetwork lists, manual NAT IPs, logging, timeouts, and dynamic port settings per [Config Connector](https://cloud.google.com/config-connector/docs/reference/resource-docs/compute/computerouternat).
- `ComputeRoute` support via `computeRoute` in `templates/computeroute.yaml` (VPC routes), including `networkRef` / `networkRefName` / `sharedVpc`, next hops (gateway, IP, VPN tunnel, instance, ILB), `priority`, and `tags` per [Config Connector](https://cloud.google.com/config-connector/docs/reference/resource-docs/compute/computeroute).

### Changed

- `monitoring[].notificationChannel` / `templates/monitoring.yaml`: `description` and `enabled` are emitted only when set in values (`hasKey`), avoiding null/empty YAML when omitted.
- `staticIp` / `templates/computeaddress.yaml`: full [`ComputeAddress`](https://cloud.google.com/config-connector/docs/reference/resource-docs/compute/computeaddress) spec support (`address`, `description`, `ipv6EndpointType`, `networkTier`, `subnetworkRef`, optional `resourceID`, `customAnnotations`). `addressType` and `ipVersion` default to `EXTERNAL` and `IPV4` when omitted. `prefixLength` can be set to `0` when provided explicitly.
- `firewall` / `templates/computefirewall.yaml`: aligned with full [`ComputeFirewall`](https://cloud.google.com/config-connector/docs/reference/resource-docs/compute/computefirewall) spec — optional `resourceID`, raw `networkRef`, deprecated `enableLogging`, `priority`/`disabled` with explicit `0`/`false`, and corrected service account ref lists.
- `vpcPeering` / `templates/computenetworkpeering.yaml`: aligned with full [`ComputeNetworkPeering`](https://cloud.google.com/config-connector/docs/reference/resource-docs/compute/computenetworkpeering) spec — optional `resourceID`, raw `networkRef`, `hasKey` for all boolean and `stackType` fields (explicit `false` / `IPV4_ONLY`), validation for required `peerNetworkRef` and network selection, `peerNetworkRef` name path uses `gcpObjectRef` for consistent `namespace` handling.
- `monitoring[].alertPolicy` / `templates/monitoring.yaml`: aligned with [`MonitoringAlertPolicy`](https://docs.cloud.google.com/config-connector/docs/reference/resource-docs/monitoring/monitoringalertpolicy) — optional `resourceID`, `documentation`, `severity`, metadata `labels` / `customAnnotations`, `enabled` defaulting when omitted, `notificationChannels` via `gcpObjectRef` (`name` with prefix, `external`, `namespace`). `alertStrategy` and `conditions` remain structured via YAML (full nested condition types).

## [v1.4.0] - 2026-02-06

### Changed

- DNS: Records are now nested under each zone (`dns.zone[].record`) instead of a top-level `dns.record` list. The zone reference is derived from the parent zone, so `dnsZone` is no longer required on each record. The previous top-level `dns.record` format (with `dnsZone` on each record) is still supported for backward compatibility.

## [v1.3.11] - 2026-01-19

### Added

- VPC Network Peering support via ComputeNetworkPeering resource
  - Same-project and cross-project peering configurations
  - Auto-format cross-project paths using `project` and `network` fields
  - Manual external path support for advanced use cases
- Firewall Rules support via ComputeFirewall resource
  - Allow and deny rules with protocol and port specifications
  - Source filtering: IP ranges, tags, service accounts
  - Target filtering: tags, service accounts
  - Egress rules with destination ranges
  - Priority control and logging options

## [v1.3.10] - 2026-01-18

### Changed

- Removed `sharedVpc.hostProjectId` field - host project enablement now always uses the current project for consistency with chart's per-project deployment model

## [v1.3.9] - 2026-01-18

### Added

- Comprehensive Shared VPC support across all network-dependent resources
  - Two configuration patterns: local VPC (`networkRefName`) and Shared VPC (`sharedVpc` object with auto-path building)
  - Supported resources: GKE clusters, Cloud SQL, Cloud IDS, Cloud VPN (Router and Gateway), Service Networking Connection
  - Top-level `sharedVpc.attachToHostProject` setting eliminates redundant project specifications across resources
  - Automatic subnetwork region extraction from GKE cluster location (supports both regional and zonal clusters)
  - Network reference validation prevents misconfigurations
- Helper functions for Shared VPC operations: `cnrm-chart.sharedVpcHostProject`, `cnrm-chart.extractRegion`, `cnrm-chart.sharedVpcNetworkPath`, `cnrm-chart.sharedVpcSubnetworkPath`, and `cnrm-chart.networkRef`

### Changed

- Reorganized `values.yaml` structure for improved clarity:
  - Moved Cloud SQL configuration from STORAGE to new DATABASES section
  - Added VPC NETWORK section separator
- Simplified network reference patterns to always auto-build GCP resource paths for consistency

## [v1.3.8] - 2026-01-18

### Added

  - Shared VPC capability using ComputeSharedVPCHostProject and ComputeSharedVPCServiceProject resources
  - Enable a project as a Shared VPC host to share VPC networks across multiple projects
  - Attach service projects to a Shared VPC host to use shared networks

### Changed

- Improved helper function variable naming in `_helpers.tpl` (sanitizeName function now uses descriptive variable names)
- Reorganized values.yaml: moved Shared VPC section to appear after project configuration and before VPC networks for better logical flow

## [v1.3.7] - 2026-01-17

- Fixed LoggingLogMetric annotations to exclude project-id (uses projectRef for project context)
- Fixed CloudIDSEndpoint annotations to exclude project-id (uses projectRef for project context)

## [v1.3.6] - 2026-01-17

- Removed resourceID from DNSRecordSet to prevent sync issues with existing DNS records

## [v1.3.5] - 2026-01-17

- Fixed values.yaml nodePool example: moved metadata, oauthScopes, and shieldedInstanceConfig inside nodeConfig block (correct nesting)
- Enhanced values.yaml documentation with section headers, improved comments, and better organization
- Added binaryAuthorization example to GKE cluster configuration
- Added ComputeRouterInterface and ComputeRouterPeer examples for BGP configuration
- Fixed typo in logging metric example (userAgent)
- Updated maintenance window duration to ISO 8601 format

## [v1.3.4] - 2026-01-17

### Changed

- Refactored deletion-policy annotation logic into dedicated helper function (cnrm-chart.deletionPolicy) for better code reusability

### Fixed

- Fixed ContainerCluster enableIntranodeVisibility to render explicit false value (previously only rendered when true)
- Fixed IAMPolicyMember annotations to exclude project-id (uses resourceRef for project context)
- Fixed IAMPolicy annotations to exclude project-id (uses resourceRef for project context)
- Fixed Service (API) annotations to exclude project-id (uses projectRef.name for project context)
- Fixed MonitoringMonitoredProject annotations to exclude project-id (uses metricsScope for project context)
- Fixed GKEHubFeature annotations to exclude project-id (uses projectRef.name for project context)

## [v1.3.3] - 2026-01-17

### Changed

- Updated GitHub Actions workflow to extract version-specific release notes for chart-releaser
- Updated bump-version.py script to handle CHANGELOG updates directly (avoiding bump2version multi-line config corruption)
- Updated bump-version.py with conventional commit keyword support (chore, docs, refactor, perf, test, build, ci)
- Updated bump-version.py with skip keywords support ([skip-bump], [no-bump])
- Updated bump-version.py with breaking change exclamation mark syntax support (feat!:, fix!:)
- Updated bump-version.py to properly write GitHub Actions outputs
- Updated actions/checkout from v5 to v6

### Fixed

- Fixed bumpversion configuration to prevent config file corruption
- Fixed CHANGELOG structure to follow Keep a Changelog standard with proper Unreleased section
- Fixed release notes not appearing in GitHub releases due to extraction issues

## [v1.3.2] - 2026-01-17

### Added

- Added `cnrm-chart.resourceName` helper to generate consistent, sanitized `projectName-resourceName` patterns
- Added `cnrm-chart.cnrmAnnotations` helper to standardize CNRM deletion-policy and project-id annotations
- Added `cnrm-chart.customAnnotations` helper to render user-defined custom annotations consistently
- Added ComputeRouterInterface support for BGP session establishment with VPN tunnels
- Added ComputeRouterPeer support for BGP peer configuration (advertised routes, BFD, MD5 auth)
- Added structured SQL ipConfiguration fields for SSL, private networking, and authorized networks
- Added GKE binaryAuthorization support for container image security enforcement
- Added ComputeSubnetwork flow logs support (aggregationInterval, flowSampling, metadata)
- Added ComputeSubnetwork privateIpGoogleAccess field for Private Google Access
- Added IAMPolicyMember conditional IAM support (title, description, expression)
- Added IAMServiceAccount displayName field for human-readable names
- Added CloudIDSEndpoint resourceID field for naming consistency

### Changed

- Refactored all templates to use `cnrm-chart.resourceName` helper for resource naming (20+ templates)
- All resource names now automatically sanitized to ensure Kubernetes compliance (lowercase, alphanumeric, hyphens)
- Refactored all resource references (networkRef, clusterRef, routerRef, etc.) to use naming helper for consistency
- Refactored all metadata annotations blocks to use `cnrm-chart.cnrmAnnotations` helper (net -185 lines of code)
- Refactored custom annotations rendering to use `cnrm-chart.customAnnotations` helper
- Improved GKE templates to use `{{- with }}` for nested objects (`management`, `nodeConfig`, `shieldedInstanceConfig`)
- Boolean fields in nested objects now render explicit values when parent is defined (e.g., `autoRepair: false`)
- Node pool tags now use captured variables to properly reference original node pool names within `with` blocks
- Consolidated Cloud VPN resources into single `cloudvpn.yaml` file (previously 4 separate files)
- Enhanced SQL ipConfiguration from basic `toYaml` to structured fields with proper resource references
- Updated ComputeAddress to support full networkRef spec (name, external, namespace)
- Updated ServiceNetworkingConnection to use naming helper for all resource references
- Added resourceID fields to DNS resources for consistency with Config Connector best practices
- Improved DNS template variable naming from generic ($name1, $name2) to descriptive ($dotsToHyphens, $dkimCleaned, $k8sName)
- IAMServiceAccount description field now optional (previously required)

### Fixed

- Fixed GKE ContainerCluster template to properly handle optional fields with `{{- if }}` checks
- Fixed ContainerNodePool template to prevent nil pointer errors when optional fields are not provided
- Fixed ContainerNodePool to use `{{- with .nodeConfig }}` for cleaner context switching and proper field access
- Fixed nodePool tags to always include default `<nodePoolName>-nodes` tag, with optional custom tags appended
- Fixed `shieldedInstanceConfig` path to correctly reference `.nodeConfig.shieldedInstanceConfig` within node pool context
- Added proper conditionals for: `releaseChannel`, `datapathProvider`, `enableIntranodeVisibility`, `enableShieldedNodes`, `verticalPodAutoscaling`, `management`, `nodeConfig`, `shieldedInstanceConfig`, `initialNodeCount`, `nodeLocation`, `maxPodsPerNode`

## [v1.3.1] - 2026-01-15

### Added

- Added Cloud VPN support with four new resource templates:
  - `computerouter.yaml` - Cloud Router for dynamic (BGP) routing
  - `computevpngateway.yaml` - HA VPN Gateway (Google Cloud side)
  - `computeexternalvpngateway.yaml` - External VPN Gateway (peer side definition)
  - `computevpntunnel.yaml` - VPN Tunnels connecting gateways
- Added comprehensive Cloud VPN configuration examples and documentation to `values.yaml`
- Added Cloud VPN resources to README supported resources list

## [v1.3.0] - 2026-01-15

### Added

- Added `_helpers.tpl` with `cnrm-chart.projectID` helper to consolidate project naming logic across all templates
- Added `cnrm-chart.validateProject` helper to prevent specifying both organizationId and projectFolderId
- Added `cnrm-chart.sanitizeName` helper to convert strings to valid Kubernetes resource names (lowercase, special chars to hyphens)
- Added `cnrm-chart.sanitizeEmail` helper to handle email addresses in resource names (for Cloud SQL IAM users)
- Added comprehensive documentation comments to all helper functions explaining inputs, outputs, and usage

### Changed

- Changed all templates to use `cnrm-chart.projectID` helper for consistent project name/ID resolution
- Changed CloudIDSEndpoint projectRef to use `name` reference instead of `external` for proper Kubernetes resource tracking

### Fixed

- Fixed SQLUser metadata name generation to properly handle dots, underscores, plus signs, and @ symbols in resourceID (e.g., service accounts and email addresses)
- Fixed SQLDatabase metadata name generation to sanitize uppercase letters and special characters
- Fixed IAM resource names (IAMServiceAccount, IAMPolicyMember, IAMPolicy) to sanitize uppercase letters and special characters
- Fixed LoggingLogMetric names to sanitize uppercase letters and special characters
- Fixed API Service names to sanitize dots and special characters (e.g., `container.googleapis.com`)
- Fixed MonitoringNotificationChannel labels field to be conditional, preventing errors when labels are not defined

## [v1.2.20] - 2025-11-13

### Fixed

- Fixed LoggingLogMetric metadata \ name when using underscores.

### Changed

- Changed LoggingLogMetric description to be quoted.

## [v1.2.19] - 2025-11-13

### Added

- Added new logging spec for LoggingLogMetric. See values file for example under logging.

### Changed

- Changed logging spec from a list of lists to maps of lists

## [v1.2.18] - 2025-10-29

### Updated

- Values file documentation about queryInsights

### Added

- Added replicaConfiguration.failoverTarget: false when using a Postgres SQLInstance set as READ_REPLICA_INSTANCE See [Here](https://github.com/GoogleCloudPlatform/k8s-config-connector/issues/5502)

## [v1.2.17] - 2025-10-27

### Fixed

- Fixed issue with SQLInstance updating at every sync interval due to nuances in backupConfiguration spec. See [Here](https://github.com/GoogleCloudPlatform/k8s-config-connector/issues/5502)

## [v1.2.16] - 2025-10-20

### Added

- Added the ability to specify additional SQLInstance parameters. More specifically, those that allow you to setup a Replica to a master instance.

## [v1.2.15] - 2025-09-10

### Fixed

- Only apply DNS fix when DNSRecord type is TXT.

## [v1.2.14] - 2025-09-10

### Fixed

- Escape rrdatas quotes per DNSRecord documentation.

## [v1.2.13] - 2025-09-10

### Fixed

- Issue with DNS records. Use single quote not double.

## [v1.2.12] - 2025-09-10

### Fixed

- Issue with DNS records getting quoted between strings due to using toYaml.

## [v1.2.11] - 2025-08-21

## Added

- Added ability to specify SQL Instance backup retention settings

## Updated

- Updated values comments to reference SQL Instance backup retention settings

## [v1.2.10] - 2025-05-22

### Updated

- Updated External-Secrets manifests to v1 from v1beta1

## [v1.2.9] - 2025-04-16

### Fixed

- Proper fix for Lowercase record type in metadata name

## [v1.2.8] - 2025-04-16

### Fixed

- Lowercase record type in metadata name

## [v1.2.7] - 2025-04-16

### Changed

- Changed DNS Record metadata to include type to prevent duplicate resources.

## [v1.2.6] - 2025-03-31

### Fixed

- Fixed DNS Record issue with _domainkey in metadata name.

## [v1.2.5] - 2025-03-20

### Fixed

- Fixed issue with hard-coded backup setting for SQL Instance depending on if MYSQL or POSTGRES

## [v1.2.4] - 2025-01-30

### Added

- Underscore TXT record example in values

### Fixed

- DNS Zone and Record metadata
- Dates in Changelog

## [v1.2.3] - 2025-01-21

### Fixed

- Removed project from values file.

### Removed

- v1.2.2 due to error with left over project in values

## [v1.2.2] - 2025-01-21 DO NOT USE

### Added

- Ability to set Firewall Enforcement Order on VPC
- Ability to set description on VPC

### Updated

- No longer hard code some VPC values. Specifically: "autoCreateSubnetworks", "mtu" and "routingMode".

## [v1.2.1] - 2024-10-18

### Added

- Ability to enable DeletionProtection for SQLInstance.
- Ability to set Deletion Policy on SQL Database resources.
- Automatically generate DNSManagedZone metadata name from name supplied in values.
- Cloud IDS Endpoint resources can now be specified.
- Ability to specify custom Annotations on the following resources:
    - VPC Network
    - Kubernetes Clusters
    - Kubernetes Node Pools
    - IAM Service Accounts
    - Cloud SQL Instances
    - Cloud IDS Endpoints

### Fixed

- Missing yaml extension on Compute Security Policy
- Spacing in ChangeLog
- "End" Templating

### Removed

- DNSManagedZone metadata name

### Updated

- Added Cloud IDS as supported resource in ReadMe.
- Improved ReadMe verbiage.

## [v1.2.0] - 2023-11-7

### Added

- Added the ability to specify locationPreference for SQL Instance.

### Changed

- SQL Users metadata name is generated using project name and instance name instead of just project name.
- SQL Database metadata name is generated using project name and instance name instead of just project name.

### Removed

- SQL Users name key no longer needed.

## [v1.1.5] - 2023-10-16

### Added

- Added the Ability to specify Query Insights Configuration

### Updated

- Updated ReadMe to include snippet about External Secrets.

## [v1.1.4] - 2023-09-13

### Added

- Added the ability to specify ipConfiguration on a SQL Instance.

## [v1.1.3] - 2023-06-28

### Fixed

- Changelog version match

## [v1.1.2] - 2023-06-28

### Changed

- Reverted chart-releaser back to v1.5.0

## [v1.1.1] - 2023-06-28

### Added

- Added the ability to use external-secrets operator to make secrets available in the cluster namespace. See 'externalSecrets' in the values file for comments.
- Added release-notes-file to chart-releaser config so that release notes show up on builds.

### Changed

- Modified MonitoringNotificationChannel to be able to use sensitiveLabels for labels that need values from a secret.
- chart-releaser to v1.6.0

## [v1.1.0] - 2023-06-14

### Added

- Added the configuration setting to not manage or create the GCP project. (createOrManageProject)
- Added ability to create Security Policies. (securityPolicy)

### Changed

- Added the ability to configure whether or not you want to keep resources when deleting. (allowResourceDeletion)

## [v1.0.10] - 2023-06-01

### Changed

- Changed hardcoded stackType to be specified in values (defaults to 'IPV4_ONLY') in ComputeSubnetwork (VPC subnet)
- stackType is omitted if setting purpose to 'INTERNAL_HTTPS_LOAD_BALANCER' or 'REGIONAL_MANAGED_PROXY'

## [v1.0.9] - 2023-06-01

### Added

- Added Purpose and Role to ComputeSubnetwork (VPC subnet)

## [v1.0.8] - 2023-05-16

### Added

- Added ability to configure cloud logging buckets (Org, Billing and Project levels)

## [v1.0.7] - 2023-04-10

### Changed

- Added more comments to values.yaml

## [v1.0.6] - 2023-04-10

### Added

- Removed bump config from helm

## [v1.0.5] - 2023-04-10

### Changed

- Added chart description
- Updated Chart Readme

## [v1.0.4] - 2023-04-10

### Changed

- Fixed some files and aligned versions.
- Added SkipBump Flag to bumpVersionAction

## [v1.0.2] - 2023-04-10

### Added

- Published helm repo using github pages \ releases

### Changed

- N/A

## [v1.0.0] - 2023-03-01

### Added

- Initial Version

### Changed

- N/A