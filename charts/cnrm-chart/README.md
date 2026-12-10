# Config Connector Chart

This chart helps you deploy Google Cloud Projects and Infrastructure using GCP's [Config Connector](https://cloud.google.com/config-connector/docs/overview) addon.

## Overview

The chart enables Infrastructure as Code (IaC) deployment of GCP resources, allowing you to manage your entire cloud infrastructure through Kubernetes manifests. This integrates seamlessly with CI/CD pipelines (e.g., ArgoCD, Flux) for automated infrastructure deployment.

## Table of Contents

- [Prerequisites](#prerequisites)
- [Quick Start](#quick-start)
- [Usage](#usage)
- [Examples](#examples)
- [Supported Resources](#currently-supported-resources)
- [Configuration](#configuration)
- [Important Notes](#important-notes)

## Intent

This chart evolved from specific organizational use cases. While it covers the majority of common infrastructure needs, it does not represent all resources or resource options available in Config Connector. Contributions via PRs and Issues are welcome!

## Prerequisites

Before using this chart, ensure you have:

1. **Config Connector installed and running**
   - An existing Kubernetes cluster with Config Connector installed, OR
   - A working Config Connector instance that can deploy resources

2. **Required IAM Permissions**
   - The Config Connector service account must have **Project Creator** IAM permissions on the GCP Organization where projects and resources will be deployed
   - This allows the source Config Connector instance to create and manage GCP projects and infrastructure

3. **External Secrets Operator (Optional)**
   - This chart supports secrets via the [external-secrets operator](https://external-secrets.io/latest/)
   - If using external secrets, ensure the operator is installed and configured correctly

## Architecture

<img src="images/cnrmDesign.png" alt="Config Connector Architecture Diagram">

> **Note:** The diagram may not be visible in packaged charts. See the repository for the full documentation.

## Currently Supported Resources

- Projects
- API's
- VPC Networks
- VPC Network Peering
- Firewall Rules
- Shared VPC (Host and Service Projects)
- Kubernetes Clusters
- Kubernetes Node Pools
- IAM Service Accounts
- IAM Policies
- IAM Custom Roles
- Workload Identity Pools and Providers
- Service Identities
- Pub/Sub Topics and Subscriptions
- Compute Addresses
- Service Networking Connections
- Cloud DNS
- gkeHub (Fleet)
- SSL Policies
- Organization Policies (`OrgPolicyPolicy`)
- Cloud Monitoring
- Cloud SQL
- Logging Buckets
- Log Views (with IAM grants)
- Log Sinks
- Asset Feeds
- Security Policies
- Cloud IDS
- Cloud VPN (Compute Router, VPN Gateway, External VPN Gateway, VPN Tunnel)
- Cloud NAT (ComputeRouterNAT)
- VPC Routes (ComputeRoute)
- Compute Instances (ComputeInstance)
- Persistent Disks (ComputeDisk)
- Compute Resource Policies (ComputeResourcePolicy)
- Health Checks (ComputeHealthCheck)
- Instance Templates (ComputeInstanceTemplate)
- Managed Instance Groups (ComputeInstanceGroupManager)

## Quick Start

1. **Add the Helm repository:**
   ```console
   $ helm repo add pursechicken https://pursechicken.github.io/helm-charts
   $ helm repo update
   ```

2. **Install the chart:**
   ```console
   $ helm install my-infrastructure pursechicken/cnrm-chart -f my-values.yaml
   ```

## Usage

### As a Chart Dependency

Use the chart as a dependency in your own chart:

```yaml
# Chart.yaml
dependencies:
- name: cnrm-chart
  version: "1.8.0"  # Match the released chart version in Chart.yaml
  repository: "https://pursechicken.github.io/helm-charts"
```

Then update dependencies:

```console
$ helm dep update
```

### Configuration

Specify your configuration in a values file. The included [values.yaml](./values.yaml) contains comprehensive documentation with comments explaining each option.

**Key configuration areas:**
- Project settings (name, ID, organization, billing)
- VPC networks and subnets
- GKE clusters and node pools
- Cloud SQL instances
- IAM service accounts, custom roles, workload identity, and policies
- Pub/Sub topics and subscriptions
- DNS zones and records
- Monitoring, logging, and asset feeds
- Security policies

See the [Examples](#examples) section for ready-to-use configurations.

## Examples

The chart includes example values files demonstrating different deployment scenarios:

- **[Simple Development Environment](./examples/01-simple-dev-environment.yaml)** - Minimal setup for development and testing
- **[Production Multi-Region](./examples/02-production-multi-region.yaml)** - Production setup with high availability across regions
- **[Shared VPC Service Project](./examples/03-shared-vpc-service-project.yaml)** - Service project using Shared VPC from a host project
- **[Complete Infrastructure](./examples/04-complete-infrastructure.yaml)** - Comprehensive reference implementation with all major features
- **[Monitoring, routing, NAT, and compute](./examples/05-monitoring-routing-and-compute.yaml)** - Uptime check, a Slack channel with its token from `externalSecrets`, routes, Cloud NAT, snapshot policy, and a VM
- **[IAM, Pub/Sub, logging, and asset feeds](./examples/07-iam-pubsub-logging-and-assets.yaml)** - Custom roles, workload identity, Pub/Sub push, log sinks, and asset feeds
- **[Regional log bucket and views](./examples/08-regional-log-bucket-and-views.yaml)** - Log bucket with retention, filtered views and their IAM grants, and a repointed `_Default` sink
- **[Organization policy](./examples/09-org-policy.yaml)** - Project policies: Vertex AI structured outputs, boolean and list constraints, `dryRunSpec`, and `reset`
- **[Cloud IDS](./examples/10-cloud-ids.yaml)** - A Cloud IDS endpoint with the private services access it needs

See the [examples README](./examples/README.md) for detailed documentation on each example, use cases, and patterns demonstrated.

### Testing Examples

Validate example configurations before deploying:

```console
$ helm template my-release . -f examples/01-simple-dev-environment.yaml
```

Run the render tests (needs only `helm`):

```console
$ tests/run.sh
```

Check the rendered resources of the defaults and of every example against the Config Connector CRDs. This finds a field the CRD does not have (Config Connector would silently drop it) and a required field that is not set, which the render tests cannot. It needs network access and two Python packages:

```console
$ python3 -m venv .venv && .venv/bin/pip install -r tests/requirements.txt
$ .venv/bin/python tests/validate-crds.py
```

The CRDs are fetched for one Config Connector release, `v1.161.0` by default. Set `KCC_VERSION` to check against another, and `GITHUB_TOKEN` to avoid GitHub's anonymous rate limit. A resource whose CRD is missing at that release (an older Config Connector than the chart needs) fails the check. CI runs both tests. A schema check cannot tell that a reference points at the wrong name, so read the rendered references of a new example.

## Configuration

The [values.yaml](./values.yaml) file contains all configurable options with detailed comments. Key sections include:

- **Project Configuration** - Project creation, organization, billing
- **VPC Networks** - Network and subnet configuration
- **GKE Clusters** - Kubernetes cluster and node pool settings
- **Cloud SQL** - Database instance configuration
- **IAM** - Service accounts, custom roles, workload identity pools, and policy bindings
- **Pub/Sub** - Topics and subscriptions, including push, dead letter, and IAM
- **DNS** - Managed zones and record sets
- **Monitoring & Logging** - Alert policies, log buckets, log views, log sinks, and asset feeds
- **Security** - Firewall rules, security policies, SSL policies, organization policies

## Important Notes

### Resource Coverage

- Not all Config Connector resources and options are available in this chart
- Resources are added based on organizational needs
- PRs and feature requests are welcome

### Deployment Scope

- The chart assumes you are deploying projects and resources **external** to the project where Config Connector is running
- Resources are managed by Config Connector in the target project(s)

### Deletion Policy

- **By default**, resources use the `"abandon"` deletion policy for safety
- This means deleting resources from Config Connector **does not delete them in GCP**
- You can enable deletion by setting `allowResourceDeletion: true` in your values
- Custom roles, workload identity pools and providers, service identities, Pub/Sub, log sinks, asset feeds, and IAM entries can set `allowResourceDeletion` on that block. That overrides the chart value for those objects only
- ⚠️ **CAUTION**: Enabling deletion means resources will be permanently deleted in GCP when removed from Config Connector

### Log buckets, views, and the `_Default` sink

- Bucket location cannot be changed. To move new logs to another location (global to eu, for example), create a bucket there and repoint the `_Default` sink at it with `logging.logSink` (`resourceID: _Default`, `destination.loggingLogBucketRefName`). Logs already in the old bucket stay there until retention ends, and `_Required` stays in `global`.
- Set the `_Default` sink's `filter` (and any `exclusions`) explicitly to what `gcloud logging sinks describe _Default` returns: a sink with no filter routes every log entry. If its `writerIdentity` is not `cloud-logs@system.gserviceaccount.com`, set `uniqueWriterIdentity: true`, because Cloud Logging rejects a change from true to false. To roll back, point the sink's `loggingLogBucketRef.external` at the global `_Default` bucket (`logging.googleapis.com/projects/<project>/locations/global/buckets/_Default`).
- A sink's bucket destination renders as `loggingLogBucketRef.external`: `logging.googleapis.com/projects/<project>/locations/<location>/buckets/<bucket>`. `destination.loggingLogBucketRefName` is the name of a `logging.logBucket` in this chart as written there (case-sensitive), not its Kubernetes name. The project, location, and bucket id (`resourceID`, else `name`) come from that bucket, so it has to be in a project. For any other bucket, set `loggingLogBucketRef.external` to the full path. The API rejects a path without the `logging.googleapis.com/` prefix (`unknown service name: projects`), so the chart adds it when it is missing.
- `loggingLogBucketRef.name` still renders, but Config Connector can fail to resolve it (`unable to resolve missing value: project`). Use `external` or `loggingLogBucketRefName`. Neither makes Config Connector wait for the bucket, so wait until the bucket is Ready before applying the sink.
- A sink's default `writerIdentity` grant targets the destination bucket, which has no IAM policy, so it cannot be applied. Set `resourceRef` to the destination project (`kind: Project`, `external: projects/<id>`) with `roles/logging.bucketWriter`. The default stays as it is because `IAMPolicyMember.resourceRef` is immutable.
- Views are declared under `logging.logBucket[].view`, or in `logging.logView` for a bucket this chart does not create. `iamPolicyMember` on a view grants on it (typically `roles/logging.viewAccessor`), and `members` grants one role to several members. Grants on a managed view need Config Connector v1.161.0 or later.
- `existing: true` is for a view Cloud Logging already provides, such as `_AllLogs`. Config Connector cannot grant on a view it does not manage, so each grant renders as a project-level `IAMPolicyMember` with the condition `resource.name == "<view path>"`. Google allows 20 conditional bindings per role and principal.
- Restricted fields are not part of the `LoggingLogBucket` resource. Set them with `gcloud logging buckets create|update --restricted-fields=...` (an update replaces the whole list). The chart leaves them alone. A bucket with restricted fields cannot be queried in Observability Analytics, and a linked BigQuery dataset ignores them.
- Do not set `locked: true` on a bucket until its retention policy is final. Locking cannot be undone.

### Organization policies

- `orgPolicy` renders [`OrgPolicyPolicy`](https://cloud.google.com/config-connector/docs/reference/resource-docs/orgpolicy/orgpolicypolicy) (the v2 Organization Policy API). The parent defaults to the chart's project. `folderRef` and `organizationRef` are available, but org-wide policy normally lives outside this chart, so a project policy is the intended use.
- The chart does not render `OrgPolicyCustomConstraint` (it defines new constraints, and an organization can only be its parent) or the legacy `ResourceManagerPolicy`. Nothing here needs them.
- Config Connector replaces the whole policy at the parent. A rule that already exists there (set in the console or with `gcloud`) and is missing from `orgPolicy` is removed. Read it first with `gcloud org-policies describe <constraint> --project=<id>`.
- `inheritFromParent` is passed through as written. Unset means `false` to the API: the policy becomes the root, and what the parent allows stops applying. Set it to `true` to add to the parent's rules.
- The default deletion policy is `abandon`. With `allowResourceDeletion: true`, removing the entry deletes the policy and the constraint goes back to its default. For `vertexai.allowedPartnerModelFeatures` that means structured outputs stop working.
- `dryRunSpec` takes the same fields as `spec` and only audits. Try a change there before moving it into `spec`.
- The Config Connector service account needs `roles/orgpolicy.policyAdmin` on the parent, `orgpolicy.googleapis.com` has to be enabled on the project Config Connector bills, and the cluster needs a Config Connector release that has the `OrgPolicyPolicy` CRD.
- Scenarios, all in `examples/09-org-policy.yaml`:

  | Scenario | Fields |
  | --- | --- |
  | Allow Claude structured outputs on Vertex AI | `values.allowedValues` with one `publishers/anthropic/models/<model>:structured_outputs` entry per model, `inheritFromParent: true` |
  | Turn a boolean constraint on | `rules: [{enforce: true}]` |
  | Turn it on, exempt tagged resources | a rule with `condition` (tag match) and `enforce: false`, plus one unconditional `enforce: true` |
  | Allow only listed values (locations, services, models) | `rules[].values.allowedValues`, `inheritFromParent: false` for a root policy or `true` to add to the parent |
  | Block everything, or lift a block | `rules: [{denyAll: true}]` or `[{allowAll: true}]` |
  | Audit before enforcing | `dryRunSpec` instead of `spec` |
  | Go back to Google's default | `spec: {reset: true}` |
  | Managed constraint (`*.managed.*`) | `rules: [{enforce: true, parameters: {...}}]` |
  | Same constraint on another project | `projectRef` with `name` set to keep the Kubernetes name unique |

- `vertexai.allowedPartnerModelFeatures` allows `structured_outputs` for named Claude models on Vertex AI (first scenario in the example). The constraint only enables the feature. It does not check what a JSON schema holds, so keep customer data out of schemas sent to a model provider.

### Testing & Compatibility

- The chart has been tested with Config Connector running in a GCP Kubernetes cluster with Workload Identity
- It may work with other Config Connector deployments, but the service account must have proper permissions
- The most important requirement is that the Config Connector service account has the necessary IAM permissions

## Upgrading

When upgrading the chart:

1. Review the [CHANGELOG.md](./CHANGELOG.md) for breaking changes
2. Test the upgrade in a non-production environment first
3. Backup your values file before upgrading
4. Use `helm upgrade` with your values file:

   ```console
   $ helm upgrade my-infrastructure pursechicken/cnrm-chart -f my-values.yaml
   ```

## Uninstalling

To uninstall the chart:

```console
$ helm uninstall my-infrastructure
```

**Important:** Due to the default `"abandon"` deletion policy, GCP resources will **not** be automatically deleted. You must manually delete them in the GCP Console or via `gcloud` CLI if you want to remove the infrastructure.

If you have `allowResourceDeletion: true` enabled, resources will be deleted when the Helm release is removed.

## Contributing

Contributions are welcome! Please:

- Open an issue to discuss major changes
- Submit PRs for new resources or features
- Follow existing code patterns and conventions
- Update documentation as needed

## Support

For issues, questions, or contributions:
- Open an issue on the [GitHub repository](https://github.com/pursechicken/helm-charts)
- Review the [examples](./examples/README.md) for common patterns
- Check the [values.yaml](./values.yaml) for configuration options