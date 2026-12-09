## AWS, GCP and Azure

The autoscaler trait and the scaled-job component have a typed form for each AWS, GCP and Azure service KEDA scales
on. Pick the service as the trigger's `type` and fill in its fields: no `metadata` map to get right, numbers and
switches typed, and anything secret refused with a pointer to where it belongs. One trait takes them beside `cpu`,
`memory`, a schedule or any other trigger, so a workload scaling on CPU and on a Kinesis stream has a single
ScaledObject.

| Cloud | Trigger types |
| --- | --- |
| AWS | `aws-sqs-queue`, `aws-kinesis-stream`, `aws-dynamodb`, `aws-dynamodb-streams`, `aws-cloudwatch` |
| GCP | `gcp-pubsub`, `gcp-storage`, `gcp-spanner`, `gcp-cloudtasks`, `gcp-stackdriver` |
| Azure | `azure-servicebus`, `azure-queue`, `azure-blob`, `azure-eventhub`, `azure-cosmosdb`, `azure-monitor`, `azure-app-insights`, `azure-log-analytics`, `azure-data-explorer`, `azure-pipelines` |

Each field keeps the name [KEDA's scaler page](https://keda.sh/docs/2.21/scalers/) gives the setting, so KEDA's own
docs read across, with a few exceptions written more plainly and rendered back as KEDA's: `clientId` for
`activeDirectoryClientId` (Azure Monitor and Application Insights), `projectId` for Cloud Tasks' `projectID` and
`poolId` for Azure Pipelines' `poolID`. CloudWatch's dimensions are lists, joined as KEDA reads them. The less common
settings sit under More in VelaUX.

KEDA has deprecated `gcp-cloudtasks`, `gcp-stackdriver` and `gcp-pubsub`, which read Cloud Monitoring through MQL, in
favour of its `prometheus` trigger on Google Cloud Managed Service for Prometheus. They still work, and KEDA has no
plan to remove them while Google supports MQL: see [KEDA's notice](https://keda.sh/blog/2025-09-15-gcp-deprecations/).

## Signing in

No trigger takes a credential. Each reads them through a [TriggerAuthentication](/addons/catalog/keda/guide#credentials),
made by the `keda/v1alpha1/trigger-auth` component and named in the trigger's `authentication`. A key, connection
string or client secret written into a trigger is refused, naming where it goes: KubeVela keeps what an Application
renders, so a secret in a trigger would end up in the ScaledObject and in KubeVela's record of it.

Prefer the cloud's workload identity, which needs no secret at all. The trigger-auth's `podIdentity` names the
provider, and KEDA's own ServiceAccount needs the identity as well, which the addon's `podIdentity` parameter sets:

| Cloud | `podIdentity.provider` | Otherwise, a `keda-credentials` Config of type |
| --- | --- | --- |
| AWS | `aws` (EKS Pod Identity or IRSA), with `roleArn` or `identityOwner: workload` | `aws-access-key` |
| GCP | `gcp` (GKE Workload Identity) | `gcp-service-account` |
| Azure | `azure-workload` (Azure Workload Identity) | `azure-storage` for `azure-blob` and `azure-queue`; `azure-servicebus`; `azure-eventhub`, holding the hub's and the checkpoint storage's connection strings; `azure-cosmosdb`; `azure-service-principal` for Monitor, Application Insights, Log Analytics, Data Explorer and Cosmos DB; `azure-pipelines`, a personal access token |

A Config is written straight to a Secret, so whoever holds the credentials makes it, and the Application only names it:

```shell
vela config create storage --template=keda-credentials -n shop type=azure-storage \
  connection='DefaultEndpointsProtocol=https;AccountName=shopuploads;AccountKey=...;EndpointSuffix=core.windows.net'
```

```yaml
components:
  - name: storage
    type: keda/v1alpha1/trigger-auth
    properties:
      credentials:
        secret: storage
        type: azure-storage
```

With Azure Workload Identity, a storage trigger names the account instead of reading a connection string: set
`accountName` on `azure-blob` and `azure-queue`, `storageAccountName` and `eventHubNamespace` on `azure-eventhub`, and
`endpoint` on `azure-cosmosdb`.

Some settings that aren't secret, such as Application Insights' `applicationInsightsId` and `tenantId`, or Azure
Pipelines' `organizationURL`, can come from the trigger, from the workload's environment (`applicationInsightsIdFromEnv`
names the variable) or through authentication. A trigger with none of the three is refused, saying so. A secret
KEDA reads from the environment, such as `connection`, takes `connectionFromEnv` the same way.

### Testing against LocalStack or Azurite

Every AWS trigger takes `awsEndpoint`, so it can point at LocalStack, with access keys from an `aws-access-key`
Config (LocalStack takes any). An `azure-storage` Config can hold Azurite's connection string, with its
`BlobEndpoint` and `QueueEndpoint` pointing at the Azurite Service; run Azurite with `--disableProductStyleUrl` when
that Service's name has a dot in it, or Azurite reads the account from the host name.

## Scaling on CPU and a Kinesis stream

```yaml
traits:
  - type: keda/v1alpha1/autoscaler
    properties:
      maxReplicas: 8
      triggers:
        - name: cpu
          type: cpu
          value: 70
        - name: shards
          type: aws-kinesis-stream
          streamName: clicks
          awsRegion: eu-west-1
          shardCount: 1
          authentication:
            name: aws
```

KEDA scales to whichever asks for more: one replica for each shard, or enough to bring CPU to 70%.

## A Job for each message in an Azure queue

```yaml
components:
  - name: thumbnails
    type: keda/v1alpha1/scaled-job
    properties:
      image: ghcr.io/example/thumbnails:1.4
      maxReplicas: 20
      triggers:
        - name: uploads
          type: azure-queue
          queueName: uploads
          queueLength: 1
          authentication:
            name: storage
```

## Datadog through the Cluster Agent

A `datadog` trigger with `clusterAgent` reads a DatadogMetric through the Datadog Cluster Agent rather than calling
Datadog's API. The trigger-auth's `datadogClusterAgent` connects it: the Cluster Agent's namespace, metrics Service
and port (by default `datadog`, `datadog-cluster-agent-metrics-api` and `8443`), and a ServiceAccount in the
trigger-auth's namespace that may read DatadogMetrics, whose short-lived token KEDA signs in with:

```yaml
components:
  - name: datadog
    type: keda/v1alpha1/trigger-auth
    properties:
      datadogClusterAgent:
        serviceAccountName: datadog-metrics-reader
```

The settings go in a ConfigMap named `<component>-datadog-cluster-agent`, since KEDA reads them only from a
TriggerAuthentication and none of them is secret. From KEDA 2.21, the ServiceAccount needs an entry in the addon's
`tokenAudiences`, with the audience the Cluster Agent checks tokens for (see
[Service account tokens](/addons/catalog/keda/guide#service-account-tokens-from-keda-221)). The Cluster Agent has to serve
its metrics API without registering the external metrics APIService KEDA holds: see
[One external metrics provider](/addons/catalog/keda/guide#one-external-metrics-provider).

## What the typed triggers know

The fields come from the scaler schema KEDA publishes with each release, for the version the addon installs by default
(2.21.1), with labels and help written for each. A setting KEDA reads only from a TriggerAuthentication has no field
and is refused, naming `authentication`; so is a secret KEDA would take in either place. For anything a typed form
doesn't offer, `type: other` takes the scaler's settings as KEDA names them, checked against the same schema.
