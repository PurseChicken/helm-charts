# CNRM Chart Examples

This directory contains example values files demonstrating different deployment scenarios using the cnrm-chart. Each example showcases specific patterns and use cases.

## Example Files

### 1. Simple Development Environment (`01-simple-dev-environment.yaml`)

**Use Case:** Quick setup for development and testing

**Features:**
- Single region deployment (us-central1)
- Basic VPC network with one subnet
- Single GKE cluster with minimal configuration
- Basic firewall rules
- Cost-optimized node pool (e2-medium)

**When to Use:**
- Development environments
- Testing and experimentation
- Learning the chart patterns
- Quick prototypes

**Key Patterns Demonstrated:**
- Basic VPC network and subnet configuration
- Simple GKE cluster setup
- Basic firewall rules
- Secondary IP ranges for GKE

---

### 2. Production Multi-Region Deployment (`02-production-multi-region.yaml`)

**Use Case:** Production environment with high availability

**Features:**
- Multi-region VPC network (us-central1, us-east1)
- Multiple GKE clusters across regions
- Production-grade security (Shielded Nodes, Binary Authorization)
- Comprehensive monitoring and logging
- Cost management enabled
- GKE Hub (Fleet) configuration for multi-cluster management

**When to Use:**
- Production workloads requiring high availability
- Multi-region deployments
- Environments requiring enhanced security
- Applications needing regional redundancy

**Key Patterns Demonstrated:**
- Multi-region network configuration
- Multiple GKE clusters
- Production security settings
- Monitoring and alerting setup
- GKE Hub/Fleet integration
- Custom annotations for resource tagging

---

### 3. Shared VPC Service Project (`03-shared-vpc-service-project.yaml`)

**Use Case:** Service project that uses Shared VPC from a host project

**Features:**
- Attaches to existing Shared VPC host project
- Creates GKE cluster using shared network
- Cloud SQL with private IP on shared VPC
- Firewall rules on shared network
- IAM service accounts

**When to Use:**
- Organizations using Shared VPC architecture
- Service projects that need to use centralized networking
- Multi-project environments
- When network management is centralized

**Key Patterns Demonstrated:**
- Shared VPC configuration (`sharedVpc.attachToHostProject`)
- Using `sharedVpc` object in cluster configuration
- Network references for shared VPC resources
- Cross-project resource references

**Prerequisites:**
- Host project must exist and have Shared VPC enabled
- Host project must grant necessary permissions to service project

---

### 4. Complete Infrastructure (`04-complete-infrastructure.yaml`)

**Use Case:** Comprehensive infrastructure with all major features

**Features:**
- Multiple VPC networks with peering
- Multiple GKE clusters
- Cloud SQL with read replicas
- DNS zones and records
- Static IP addresses
- Service networking connections
- IAM service accounts and policies
- Security policies (WAF, SSL)
- Monitoring and logging
- Log-based metrics

**When to Use:**
- Reference implementation
- Complex infrastructure requirements
- Learning all chart capabilities
- Production environments with diverse needs

**Key Patterns Demonstrated:**
- VPC peering configuration
- Static IP addresses (external and internal)
- Service networking connections
- Cloud SQL with read replicas
- DNS zone and record management
- Security policies
- Comprehensive IAM setup
- Advanced monitoring and logging

---

### 5. Monitoring, routing, NAT, disks, and compute (`05-monitoring-routing-and-compute.yaml`)

**Use Case:** Smaller self-contained sample for **uptime checks**, **VPC routes**, **Cloud NAT**, **snapshot policies**, **persistent disks**, and a **Compute Engine VM** (no GKE).

**Features:**
- `monitoring[].uptimeCheckConfig` — [`MonitoringUptimeCheckConfig`](https://cloud.google.com/config-connector/docs/reference/resource-docs/monitoring/monitoringuptimecheckconfig) (HTTP example; `projectRef` uses chart defaults)
- `computeRoute` — default internet route via `nextHopGateway`
- `computeRouter` + `computeRouterNat` — NAT on a regional Cloud Router
- `computeResourcePolicy` + `computeDisk` — daily snapshot schedule attached to a zonal disk
- `computeInstance` — full CNRM [`spec`](https://cloud.google.com/config-connector/docs/reference/resource-docs/compute/computeinstance) under `spec:` (boot disk from image, NIC on chart-created subnet)
- `monitoring[].notificationChannel` (Slack) with `sensitiveLabels` reading a Secret that `externalSecrets` fills from a secret store

**When to Use:**
- Regression testing / `helm template -f examples/...` coverage for these value paths
- Copy-paste starting points for uptime + egress + standalone VMs

**Key Patterns Demonstrated:**
- Prefixed Kubernetes names for refs (e.g. subnetwork `ex05-sample-ex05-subnet` for `subnetworkRef.name`)
- Generic placeholders (`example.invalid`, `ex05-sample`) — replace for real endpoints and projects
- `externalSecrets` creates only the `ExternalSecret`: the External Secrets Operator and the store must already exist. `secretKeyRef.name` is the Secret name exactly as written (no project prefix), in the same namespace as the channel. `refreshInterval` and `secretCreationPolicy` are optional, while `secretName` and each data entry's `secretKey` and `remoteSecretKey` are required

---

### 7. IAM, Pub/Sub, logging, and asset feeds (`07-iam-pubsub-logging-and-assets.yaml`)

**Use Case:** Customer-managed project connection: identities, federation, Pub/Sub push, log sinks, and asset feeds.

**Features:**
- `serviceIdentity` for the Pub/Sub and Cloud Asset service agents
- `iamCustomRole`, including an organization role that inherits the chart deletion policy
- Service accounts whose bindings use `memberFrom` and a non-project `resourceRef`
- `workloadIdentityPool` with an OIDC provider and an AWS provider
- Pub/Sub topics and subscriptions: push with OIDC, dead letter, BigQuery, and Cloud Storage
- `logging.logSink` with `uniqueWriterIdentity` and writer grants on the destination topic and a storage bucket
- `assetFeed` for resource updates

**When to Use:**
- Regression testing for these value paths
- A starting point for a connection whose names and endpoints come from the consumer chart

**Key Patterns Demonstrated:**
- Chart-level `allowResourceDeletion: false` with `true` on the connection objects
- `resourceID` preserving a custom-role id that contains an underscore
- `expirationPolicy.ttl: ""` so a push subscription does not expire
- `memberFrom.logSinkRef` and `memberFrom.serviceIdentityRef`

---

### 8. Regional log bucket and views (`08-regional-log-bucket-and-views.yaml`)

**Use Case:** Keep a project's logs in one location, limit who sees what with views, and repoint the `_Default` sink.

**Features:**
- `logging.logBucket` in the `eu` multi-region with 30-day retention (not locked)
- `logBucket[].view`: a `standard` view and a `postgres` view, and `existing: true` grants on the built-in `_AllLogs` view (conditional project-level grants)
- `logging.logView` for a view on a bucket this chart does not create
- `iamPolicyMember` on views with `members` (one role, several members), plus project-level `roles/logging.fieldAccessor`
- `logging.logSink` with `resourceID: _Default` pointed at the new bucket

**When to Use:**
- Moving logs to another location, where the bucket location cannot be changed
- Giving engineers and partners a filtered view of a bucket
- Regression testing for these value paths

**Key Patterns Demonstrated:**
- YAML anchors to declare a member list once and reuse it
- Restricted fields are a `gcloud` step that the chart cannot express (see the comments in the file)
- Rollback by pointing the sink back at the global `_Default` bucket
- Setting the `_Default` sink's `filter` explicitly

---

### 9. Organization policy (`09-org-policy.yaml`)

**Use Case:** Pick-and-choose `orgPolicy` entries, starting with allowing Claude structured outputs on Vertex AI.

**Features:**
- `vertexai.allowedPartnerModelFeatures` with one `structured_outputs` entry per model and `inheritFromParent: true`
- Boolean constraints: `enforce: true`, and a tag-conditional exemption
- List constraints: `allowedValues` with a value group (`in:us-locations`), `denyAll`, `allowAll`
- `dryRunSpec` to audit before enforcing, and `reset` to restore a default
- A managed constraint with `parameters`
- `projectRef` and `name` to set the same constraint on more than one project

**When to Use:**
- A project in an organization needs structured outputs, which the constraint denies by default
- Starting point for a baseline of project policies
- Regression testing for the `orgPolicy` value paths

**Key Patterns Demonstrated:**
- Every entry replaces the whole policy for its constraint, so read the existing one first
- Audit with `dryRunSpec` before moving a restrictive list into `spec`
- `abandon` deletion policy: removing an entry leaves the policy in place
- Placeholders only (`ex09-sample`, `ex09-sandbox`, models, tag, and domains). Replace them with your own

---

### 10. Cloud IDS (`10-cloud-ids.yaml`)

**Use Case:** A Cloud IDS endpoint that inspects traffic on a VPC network.

**Features:**
- `ids` with a local network (`networkRefName`), a commented Shared VPC alternative (`sharedVpc`), `severity`, a zone `location`, and `threatExceptions`
- The private services access Cloud IDS needs: a `VPC_PEERING` `staticIp` range and an `snc` connection

**When to Use:**
- Threat detection on a network (Cloud IDS is billed for every hour an endpoint exists)

**Key Patterns Demonstrated:**
- Cloud IDS only inspects mirrored traffic, and packet mirroring is not part of this chart
- Network references take the short name (`ex10-net`). The chart adds the project prefix, so a name that already has it gets it twice
- Placeholders only (`ex10-sample` and the threat ids). Replace them with your own

---

## Common Patterns Across Examples

### Resource Naming
All examples follow the chart's naming convention:
- Kubernetes resource names: `{projectName}-{resourceName}`
- GCP resource IDs: Use the name as specified in values

### Annotations
Examples show how to use:
- Standard CNRM annotations (deletion policy, project ID)
- Custom annotations for tagging and metadata

### Network References
Examples demonstrate:
- Local VPC references (`networkRefName`)
- Shared VPC references (`sharedVpc` object)
- Helper functions for network path construction

### Conditional Configuration
Examples show:
- Optional fields using `{{- if }}` blocks
- Nested objects using `{{- with }}` blocks
- Complex structures using `toYaml`

## Testing Examples

To test any example, use Helm template command:

```bash
# Test example 1
helm template test-release . -f examples/01-simple-dev-environment.yaml

# Test example 2
helm template test-release . -f examples/02-production-multi-region.yaml

# Test example 3 (requires host project configuration)
helm template test-release . -f examples/03-shared-vpc-service-project.yaml

# Test example 4
helm template test-release . -f examples/04-complete-infrastructure.yaml

# Test example 5 (uptime checks, routes, NAT, ComputeInstance)
helm template test-release . -f examples/05-monitoring-routing-and-compute.yaml

# Test example 7 (IAM, Pub/Sub, log sinks, asset feeds)
helm template test-release . -f examples/07-iam-pubsub-logging-and-assets.yaml

# Test example 8 (regional log bucket, views, _Default sink)
helm template test-release . -f examples/08-regional-log-bucket-and-views.yaml

# Test example 9 (organization policy)
helm template test-release . -f examples/09-org-policy.yaml

# Test example 10 (Cloud IDS)
helm template test-release . -f examples/10-cloud-ids.yaml

# Render tests, including every example
tests/run.sh

# Check every rendered resource against the Config Connector CRDs (needs network access,
# and `pip install -r tests/requirements.txt` in a virtual environment)
python3 tests/validate-crds.py
```

## Customization

When adapting these examples:

1. **Replace placeholder values:**
   - Project names and IDs
   - Billing account IDs
   - Organization IDs
   - IP address ranges
   - Email addresses for alerts

2. **Adjust resource sizes:**
   - Node pool machine types
   - Database tiers
   - Disk sizes
   - Cluster sizes

3. **Modify network configuration:**
   - CIDR ranges
   - Regions and zones
   - Subnet configurations

4. **Update security settings:**
   - Firewall rules
   - Source IP ranges
   - IAM roles and permissions

## Best Practices

1. **Start Simple:** Begin with example 1 and add complexity as needed
2. **Use Custom Annotations:** Tag resources for better organization
3. **Protect Production:** Set `allowResourceDeletion: false` for production
4. **Enable Monitoring:** Always configure logging and monitoring for production
5. **Test First:** Use `helm template` to validate before deploying
6. **Review Generated Manifests:** Check the output before applying

## Additional Resources

- [Chart README](../README.md) - Full chart documentation
- [Values File](../values.yaml) - Complete values reference with comments
- [Helm Documentation](https://helm.sh/docs/) - Helm usage guide
- [Config Connector Documentation](https://cloud.google.com/config-connector/docs/overview) - CNRM resource reference