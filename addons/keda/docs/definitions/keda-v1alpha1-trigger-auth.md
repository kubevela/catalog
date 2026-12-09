## Examples

### A bearer token

Reads a Prometheus bearer token from a `keda-credentials` Config called `prometheus`, created with
`vela config create prometheus --template=keda-credentials -n shop type=bearer bearerToken=TOKEN`, for a trigger to
name in its `authentication`.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-scaling
  namespace: shop
spec:
  components:
    - name: prometheus
      type: keda/v1alpha1/trigger-auth
      properties:
        credentials:
          secret: prometheus
          type: bearer
```

### An Azure storage account

Reads a storage account's connection string from a `keda-credentials` Config called `storage`, created with
`vela config create storage --template=keda-credentials -n shop type=azure-storage connection='DefaultEndpointsProtocol=https;AccountName=...'`,
for `azure-blob` and `azure-queue` triggers.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-scaling
  namespace: shop
spec:
  components:
    - name: storage
      type: keda/v1alpha1/trigger-auth
      properties:
        credentials:
          secret: storage
          type: azure-storage
```

### The Datadog Cluster Agent

Connects `datadog` triggers with `clusterAgent` to the Datadog Cluster Agent's metrics API in the `datadog` namespace,
signing in as the `datadog-metrics-reader` ServiceAccount, which must be allowed to read DatadogMetrics through the
Cluster Agent and needs an entry in the keda addon's `tokenAudiences`.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-scaling
  namespace: shop
spec:
  components:
    - name: datadog
      type: keda/v1alpha1/trigger-auth
      properties:
        datadogClusterAgent:
          serviceAccountName: datadog-metrics-reader
```
