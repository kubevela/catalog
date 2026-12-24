# datadog

Workflow steps and sources that call Datadog's API, and a trait that tags a workload for the Datadog Agent. Nothing
runs in the cluster: the addon installs definitions, as the `v1alpha1` line of the `datadog` crate, and the
`datadog-credentials` config template.

| Definition | Kind | Does |
| --- | --- | --- |
| `datadog/v1alpha1/deployment` | workflow step | Records the Application's rollout as a DORA deployment, once per workflow run |
| `datadog/v1alpha1/monitor-gate` | workflow step | Waits for monitors to pass, checks them once, or soaks and fails if one triggers |
| `datadog/v1alpha1/slo-gate` | workflow step | Fails while an SLO is breached or low on error budget |
| `datadog/v1alpha1/mute` | workflow step | Mutes monitors with a downtime that ends by itself |
| `datadog/v1alpha1/unmute` | workflow step | Ends a downtime `mute` made |
| `datadog/v1alpha1/synthetics` | workflow step | Triggers Synthetic tests and waits for their results |
| `datadog/v1alpha1/ip-ranges` | source | The IP ranges Datadog publishes for a site |
| `datadog/v1alpha1/catalog-entity` | source | An entity from the Software Catalog: owner, tier, lifecycle, tags |
| `datadog/v1alpha1/service` | trait | Unified service tagging and the agent's sockets for a workload |

The `datadog` trait from 0.0.6 stays installed, so Applications that use it keep rendering.

## Install

Needs KubeVela 1.12 or later.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable datadog
vela config create datadog -t datadog-credentials -n <namespace> site=datadoghq.com apiKey=<API key> appKey=<application key>
```

The keys go to a Secret in the Application's namespace and only ever into a request's headers, never into a step's
message, outputs or the Application's status. See the [guide](https://kubevela.io/addons/catalog/datadog/guide) for
the scopes each definition needs, and each definition's page for an example.
