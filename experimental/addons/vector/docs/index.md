---
title: Vector
---

The Vector addon installs [Vector](https://vector.dev)'s node agent on every node, so every pod's logs are collected in
one place, and then leaves it to each team where its own logs go. A platform team enables the addon with the sinks it
runs for everyone; an app team picks how much of that it wants, from its own Application:

| A team wants | It uses | Its logs pass through |
| --- | --- | --- |
| Its logs in the platform's sinks, parsed and filtered | The [`logs` trait](#sending-a-components-logs) on a component | The shared node agent, then the relay |
| Sinks of its own, with credentials in its own namespace | An [`aggregator` component](#an-aggregator-of-your-own) | The shared node agent, then its own aggregator |
| Metrics counted from its logs, for Prometheus | The [`log-metrics` trait](#metrics-from-logs) on a component | The shared node agent, which serves the metrics |
| Its logs never on the shared agent at all | A [dedicated agent](#dedicated-agents), which the platform team adds | Its own node agent, then its own aggregator |

Where the platform already runs the Datadog Agent on every node, the addon can
[take the logs from it](#taking-logs-from-the-datadog-agent) instead of running a node agent of its own. Everything in
the table works the same way, apart from dedicated agents.

The definitions are the `v1alpha1` API line of the `vector` crate, so an Application names each one in full, as
`vector/v1alpha1/logs`, which stays on that line when a later one ships beside it. A bare `logs` is refused, naming the
full type to use; the installed definition is `vector-v1alpha1-logs`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable vector
```

This installs Vector's chart `0.63.0` from `https://helm.vector.dev` into the `vector` namespace, on every cluster, or
the ones `clusters` names, as a DaemonSet called `vector` (or a Deployment, with
[`source=datadog-agent`](#taking-logs-from-the-datadog-agent)). With no `sinks` it collects every log and sends none of them
anywhere: teams can still run [aggregators of their own](#an-aggregator-of-your-own). Check it is running:

```shell
vela status addon-vector -n vela-system
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.30 or later, for its
[admission policy](#who-can-change-a-pipeline). Everything it installs goes in the `vector` namespace, which can't be
changed: teams' aggregators reach the relay there by name.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/vector/parameters) page. For a chart
setting with no parameter, the hidden `values` parameter passes the
[chart values](https://github.com/vectordotdev/helm-charts/blob/develop/charts/vector/values.yaml) as they are, keyed by
release (`vector`, `vector-relay`, or `vector-<namespace>` for a dedicated agent), and overrides what the parameters set.
Nothing checks them, so use it at your own risk.

### Chart version

`version` takes an exact chart version, `0.63.0` by default, at `0.63.0` or later, or a range within one minor such as
`~0.63.0`. A range takes the newest chart in it each time the addon's Application reconciles, so Vector upgrades in
place when a new chart is published, without an addon upgrade. That is why the default is an exact version.

### Installing with Flux or Argo CD

`installWith=flux` installs the charts through Flux `HelmRelease`s (Flux 2.3 or later), and `installWith=argo` through
Argo CD `Application`s. The releases keep their names and namespace whichever installer you pick. Choosing `flux` makes
the addon depend on the fluxcd addon 4.0.0 or later, and `argo` on the argocd addon 1.0.0 or later (both in the
experimental registry for now), which `vela addon enable` installs first if they are missing.

### Beside the alloy addon

One log tailer per cluster. Two agents tailing the same pods send every line twice, and each one's place in the files
means nothing to the other. So while the [alloy addon](/addons/catalog/alloy) tails pod logs (its `logs.collect` at
`all` or `selected`), enabling this one is refused, naming `logs.collect=off`, and the alloy addon refuses the same the
other way round. Alloy with `logs.collect=off` sits beside Vector happily, and keeps its events, traces, profiles and
metrics.

With `source=datadog-agent` this addon skips its own check, since the Datadog Agent does the tailing, but the alloy
addon still refuses to tail logs beside it: it can only see that the vector addon is enabled, not its source.

To move from Alloy to Vector, turn Alloy's log tailing off first, then enable this addon:

```shell
vela addon enable alloy logs.collect=off
vela addon enable vector
```

Vector reads each pod's log file from the start, so lines Alloy already sent can arrive a second time, as far back as
the kubelet keeps them.

To move from Vector to Alloy, disable this addon first, then let Alloy tail the logs:

```shell
vela addon disable vector
vela addon enable alloy logs.collect=all
```

Teams' `logs` and `log-metrics` traits, and their aggregators, are this addon's, so take them out of their Applications
first, or move them to Alloy's `pod-logs` trait (with `logs.collect=selected`): `vela addon disable` refuses while an
Application still uses them.

## Platform sinks

`sinks` lists where the platform sends logs for every team that asks. They run in the relay, a Deployment called
`vector-relay` in the `vector` namespace, which only appears once there is a sink. The node agents never hold a sink's
credentials, and neither does any team's namespace, so a team's own VRL has nothing to read them from.

```yaml
sinks:
  - name: platform-loki
    type: loki
    endpoint: http://loki.o11y:3100
  - name: archive
    type: s3
    bucket: acme-logs
    region: eu-west-1
    credentials:
      accessKeyId: archive-key-id
      secretAccessKey: archive-secret
```

| `type` | Needs | Credentials (keys of the Secret) |
| --- | --- | --- |
| `loki` | `endpoint` | `user`, `password`, for basic auth |
| `elasticsearch` | `endpoint` | `user`, `password` |
| `http` | `endpoint` | `user`, `password` |
| `s3` | `bucket`, `region` | `accessKeyId`, `secretAccessKey`; leave them out to use the node's or the pod's own identity |
| `datadog` | nothing; `site` for a Datadog site other than `datadoghq.com`, such as `datadoghq.eu` | `apiKey`, required |
| `console` | nothing | none: it prints each event in the relay's log, for trying things out |

`credentials` names keys of one Secret, `vector-sink-credentials` in the `vector` namespace, on every cluster the relay
runs on. Enabling the addon doesn't wait for it, so it can be made before or after, by hand or by GitOps:

```shell
kubectl create namespace vector
kubectl -n vector create secret generic vector-sink-credentials \
  --from-literal=archive-key-id=AKIA... --from-literal=archive-secret=...
```

Until it holds every key the sinks name, the relay's pods wait for it (`kubectl -n vector get pods` shows
`CreateContainerConfigError`), and start on their own once it does. The addon reports healthy meanwhile: it can only
see that the charts installed, so check the relay's pods after enabling with credentials.

Once the addon is enabled, its Vector Sink Credentials Config template is an easier way to write the same Secret, on
VelaUX's Configs page or from the CLI, distributed to the `vector` namespace of each cluster. Name the Config
`vector-sink-credentials`, as the relay reads the Secret by that name:

```shell
vela config create vector-sink-credentials -t vector-sink-credentials \
  'credentials.archive-key-id=AKIA...' 'credentials.archive-secret=...'
vela config distribute vector-sink-credentials -t local/vector
```

The relay reads the credentials as it starts, so after changing them, restart it:
`kubectl -n vector rollout restart deploy/vector-relay`.

The relay stamps each Loki stream with `vector_namespace`, the namespace the logs came from, so a Loki query can keep
teams apart.

### Rate limits

`namespaceRateLimit` caps the events a second any one namespace may send, at each node agent and again at the relay,
so one noisy namespace can't crowd the rest out of the platform's sinks. It is a ceiling, not a quota: what passes it is
dropped, not queued. Leave it unset for no limit.

```shell
vela addon enable vector namespaceRateLimit=2000
```

### Redaction

`redact` removes what must never reach a log store, at the relay, before any platform sink: whatever a team's VRL does,
it passes through here. Each match, in any field of the event, becomes `[REDACTED]`.

| Switch | Redacts |
| --- | --- |
| `emails` | email addresses |
| `cards` | card numbers: four groups of four digits, or 16 digits together |
| `jwts` | JSON Web Tokens |
| `bearerTokens` | `Bearer` and the token after it |
| `awsKeys` | AWS access key IDs |
| `usSsns` | US Social Security numbers, by Vector's own filter |

`redactPatterns` adds regular expressions of your own, in Rust's regex syntax. From the CLI, double each backslash: the
CLI reads one as an escape, as Helm's `--set` does.

```shell
vela addon enable vector redact.emails=true redact.cards=true 'redactPatterns[0]=\\bACME-[0-9]{8}\\b'
```

`cards` also matches any 16 digits together, so an ID that long is redacted too. Events a team sends to sinks of its
own, from an aggregator, don't pass through the relay and aren't redacted: redact those in the aggregator's
`transform`.

## Sending a component's logs

The `vector/v1alpha1/logs` trait sends a component's logs to one or more of the platform's sinks, by the names the addon
was enabled with:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: storefront
  namespace: team-web
spec:
  components:
    - name: web
      type: webservice
      properties:
        image: nginx:1.29
      traits:
        - type: vector/v1alpha1/logs
          properties:
            parse:
              format: nginx
            keepOnly: (to_int(.status) ?? 0) >= 400
            sinks: [platform-loki]
```

Each event goes through three steps, all optional, in this order:

| Step | Takes | Does |
| --- | --- | --- |
| `parse.format` | `json`, `logfmt`, `klog`, `syslog`, `nginx` or `apache` | Parses the line and merges its fields into the event |
| `keepOnly` | A [VRL](https://vector.dev/docs/reference/vrl/) condition | Drops every event it doesn't hold for |
| `transform` | VRL | Changes each event kept, such as `del(.card_number)` |

Vector refuses a condition that can fail, and comparing a parsed field can, since Vector can't know its type: convert it
first, as `to_int(.status) ?? 0` does above. The gate's log names the error when it refuses one.

The trait writes the steps into a ConfigMap beside the component, which the node agents pick up within a few seconds.
The pods aren't touched, so adding or changing the trait restarts nothing.

The trait's status says it was configured, and nothing more: a trait sees only what it wrote, not what the node agents
made of it. Whether a pipeline went live is in the agents' [gate log](#how-a-change-goes-live).

### Multiline logs

Kubernetes collects a container's output line by line, so a stack trace arrives as one event per line.
`multilineStart` joins them: a line matching the regex starts an event, and the lines after it join it until the next
match.

```yaml
traits:
  - type: vector/v1alpha1/logs
    properties:
      multilineStart: ^\S
      sinks: [platform-loki]
```

`^\S` suits a trace indented under its first line; `^\d{4}-` suits lines that start with a date. Lines join only
within one container, and an event ends 2 seconds after its last line. The `log-metrics` trait and the `aggregator`
take `multilineStart` too, and join lines before parsing, so a parser sees the whole event.

### Sampling

`sample` sends one event in every `rate`, after parsing, `keepOnly` and `transform`, to cut a noisy component's volume.
`keep` is a VRL condition for events that always go, whatever the rate:

```yaml
traits:
  - type: vector/v1alpha1/logs
    properties:
      parse: {format: json}
      sample: {rate: 10, keep: .level == "error"}
      sinks: [platform-loki]
```

Here every error goes, and about one in ten of the rest. Sampling applies to the `logs` trait alone: the
`log-metrics` trait still counts every line.

## Metrics from logs

The `vector/v1alpha1/log-metrics` trait counts a component's log lines into Prometheus metrics, so an app that logs its
requests needs no exporter of its own. The node agents make the metrics and serve them on port 9598:

```yaml
traits:
  - type: vector/v1alpha1/log-metrics
    properties:
      parse:
        format: nginx
      metrics:
        - name: http_requests
          tags:
            status: status
        - name: http_bytes_sent
          type: sum
          field: size
```

| `type` | Makes | `field` |
| --- | --- | --- |
| `count` (the default) | a counter of the events | not used |
| `sum` | a counter that adds up the field | needed |
| `gauge` | the field's latest value | needed |
| `histogram` | the field's values, in buckets | needed |

`tags` adds labels, each read from an event field. `parse` and `keepOnly` work as they do in the
[`logs` trait](#sending-a-components-logs), and only the events `keepOnly` holds for are counted.

Prometheus sees each metric prefixed with its namespace, and labelled with the namespace, app and component, which the
gate sets itself, so no team can write into another's metrics. The example above, in `team-web`, makes
`team_web_http_requests` and `team_web_http_bytes_sent`, as written: nothing is added to a counter's name. The trait's
status lists the names.

The agents carry `prometheus.io/scrape` annotations. For prometheus-operator, `podMonitor=true` makes a PodMonitor for
them:

```shell
vela addon upgrade vector podMonitor=true
```

Every node's agent serves only what it counted on that node, so query the sum across them:
`sum by (status) (rate(team_web_http_requests[5m]))`.

## An aggregator of your own

The `vector/v1alpha1/aggregator` component runs a Vector of the team's own in its namespace. Every node agent sends it
every log of that namespace, and it sends them on to sinks the team names, with credentials from Secrets the team keeps
in its own namespace:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: payments
  namespace: team-payments
spec:
  components:
    - name: logs
      type: vector/v1alpha1/aggregator
      properties:
        parse:
          format: json
        keepOnly: .level != "debug"
        transform: del(.card_number)
        sinks:
          - name: team-loki
            type: loki
            endpoint: https://logs-prod-eu.grafana.net
            credentials:
              secret: grafana-cloud
```

```shell
kubectl -n team-payments create secret generic grafana-cloud \
  --from-literal=username=123456 --from-literal=password=glc_...
```

The aggregator takes the same `loki`, `elasticsearch`, `http`, `s3` and `console` sinks as the platform, plus
`datadog_logs`, and `platform`, which sends through the relay to the platform's own sinks:

```yaml
sinks:
  - name: to-platform
    type: platform
    platformSinks: [platform-loki]
```

A sink's `credentials.secret` names a Secret in the namespace. Its keys are `username` and `password` (Loki,
Elasticsearch, HTTP), `api-key` (Datadog) or `access-key-id` and `secret-access-key` (S3); name others with the same
keys, such as `password: token`. A sink's own `only` keeps only the events its VRL condition holds for, at that sink
alone.

Sink names can't start with `vector_`, which the aggregator keeps for its own steps.

### Pushing events

`receive.http: true` also takes events that pods in the namespace POST to the aggregator's Service on port 8080 as
JSON, for an app that would rather send its events than log them:

```shell
curl -X POST http://logs.team-payments:8080 -d '{"message": "order placed", "order": 1042}'
```

`receive.otlp: true` takes logs from OpenTelemetry SDKs and collectors, over gRPC on port 4317 and HTTP (protobuf) on
4318, so an app already exporting with OpenTelemetry points its logs exporter at the aggregator:

```shell
OTEL_EXPORTER_OTLP_LOGS_ENDPOINT=http://logs.team-payments:4317
```

A log record's body is the event's `message`, its attributes are `attributes`, and its resource's are `resources`
(`.resources."service.name"`). The aggregator takes OpenTelemetry's logs only; metrics and traces sent to it are
dropped.

Pushed events go through the same steps and sinks, but not dedupe or `multilineStart`, as they arrive whole.

### Repeats

The node agents resend what they can't confirm was received, and a namespace moving to or from a
[dedicated agent](#dedicated-agents) is read by both agents for a moment, so the aggregator drops an event it has
already seen: the same pod, container, timestamp and message. It remembers the last 20,000 events; raise `dedupeCache`
for a busy namespace, whose repeats can come further apart than that.

### Health

The aggregator is healthy once its pods are ready. A config Vector refuses keeps the new pod from becoming ready while
the old one carries on, and the status says where to look:

```shell
vela status payments -n team-payments
kubectl -n team-payments logs deploy/logs
```

Only the node agents and, with `receive.http`, the namespace's own pods can reach the aggregator: a NetworkPolicy
refuses the rest.

## How a change goes live

Teams never write Vector's config directly. Each node agent runs a gate beside it, which builds that agent's config for
each namespace from the ConfigMaps the trait and the aggregator write, checks it with Vector's own validator, and only
then makes it live. A change Vector refuses never reaches the agent: the namespace keeps its last good config, and the
gate says why in its log:

```shell
kubectl -n vector logs ds/vector -c gate
```

```
accepted team-web
refused team-ci: Transform errors x Transform "app_team_ci_build":  error[E203]: syntax error (last good config still live)
refused team-x: pipeline vector-logs-x-y: "s3-mine" is not one of the platform's sinks: platform-loki archive (last good config still live)
```

The gate refuses a trait naming a sink the platform doesn't have, and VRL that calls `get_env_var`.

### Who can change a pipeline

The ConfigMaps the gates read carry the label `vector.addons.oam.dev/kind`. With `admissionPolicy.enabled` (the
default), a ValidatingAdmissionPolicy refuses any write to them except KubeVela's, so a team changes its logs through
its Application and nothing else. `admissionPolicy.allowed` names anyone else who may, such as a GitOps controller.

## Dedicated agents

For a team whose logs must never pass through the shared agent, `dedicatedAgents` gives its namespace a node agent of
its own, `vector-<namespace>`, which reads that namespace alone and keeps its place on each node apart, in
`/var/lib/vector-<namespace>`. The team runs an [aggregator](#an-aggregator-of-your-own) of its own to receive them.

```shell
vela addon upgrade vector dedicatedAgents.team-bank=true
```

The shared agent lets go of the namespace once the dedicated one has run for two minutes without a restart, through a
short Job in `vela-system` that labels the namespace `vector.dev/collector=dedicated`. Until then both agents read it,
and the aggregator drops the [repeats](#repeats). A dedicated agent that restarts in those two minutes leaves the
namespace with the shared agent, and the Job tries again.

Setting it false, `dedicatedAgents.team-bank=false`, hands it back the same way: the Job takes the label off, waits two and a half
minutes for the shared agent to catch up, and only then does the addon remove the dedicated agent.

A dedicated agent needs up to 512Mi as it starts, and settles well below that.

## Taking logs from the Datadog Agent

Where the Datadog Agent already reads every pod's logs, `source=datadog-agent` uses it in place of Vector's node agent.
The Datadog Agent sends every log to a collector, a Deployment called `vector` in the `vector` namespace, which does
what the node agent would: teams' `logs` and `log-metrics` traits, their aggregators and the relay all work as
described above.

```shell
vela addon enable vector source=datadog-agent
```

The Datadog Agent then sends its logs to Vector and not to Datadog. To keep them in Datadog as well, add a
[`datadog` platform sink](#platform-sinks) and send to it from the teams' `logs` traits.

### Setting up the Datadog Agent

The Datadog Agent needs three settings, which the addon can't make for it:

| Setting | Why |
| --- | --- |
| Logs sent to `http://vector.vector.svc:8282`, as an Observability Pipelines Worker | So the collector receives them |
| The pod labels `app.oam.dev/name`, `app.oam.dev/component` and `vector.dev/collect` as the tags `oam_app`, `oam_component` and `vector_collect` | Teams' traits pick their component's logs by the first two; the third lets a pod [opt out](#opting-a-pod-out) |
| Container logs read from their files under `/var/log/pods` | The collector checks each line's namespace against its file's path. It is the Datadog Agent's default on Kubernetes |

With the [datadog-operator addon](/addons/catalog/datadog-operator), or any `DatadogAgent`, in its `agentSpec`
parameter or the `DatadogAgent`'s spec:

```yaml
global:
  podLabelsAsTags:
    app.oam.dev/name: oam_app
    app.oam.dev/component: oam_component
    vector.dev/collect: vector_collect
override:
  nodeAgent:
    env:
      - name: DD_OBSERVABILITY_PIPELINES_WORKER_LOGS_ENABLED
        value: "true"
      - name: DD_OBSERVABILITY_PIPELINES_WORKER_LOGS_URL
        value: http://vector.vector.svc:8282
```

With Datadog's Helm chart, in its values:

```yaml
datadog:
  logs:
    enabled: true
    containerCollectAll: true
  podLabelsAsTags:
    app.oam.dev/name: oam_app
    app.oam.dev/component: oam_component
    vector.dev/collect: vector_collect
agents:
  containers:
    agent:
      env:
        - name: DD_OBSERVABILITY_PIPELINES_WORKER_LOGS_ENABLED
          value: "true"
        - name: DD_OBSERVABILITY_PIPELINES_WORKER_LOGS_URL
          value: http://vector.vector.svc:8282
```

Only the Datadog Agent's pods may send to the collector: a NetworkPolicy lets in pods in the `datadogAgent.namespace`
namespace (`datadog` by default) with the `datadogAgent.podLabels` labels (the Datadog Operator's
`agent.datadoghq.com/component: agent` by default). For an agent installed another way, check its pods' labels with
`kubectl -n datadog get pods --show-labels` and set `datadogAgent.podLabels` to match. The policy needs a network
plugin that enforces NetworkPolicy; on EKS, that is the VPC CNI's network policy agent.

### What keeps a team to its own logs

The Datadog Agent tags each line with its pod's namespace, but a pod's annotations can add tags of their own, and
can have the agent read any file it can see, another namespace's logs included, tagged as the pod that asked:

```yaml
annotations:
  ad.datadoghq.com/app.logs: '[{"type": "file", "path": "/var/log/pods/team-web_*/*/*.log"}]'
```

What a pod can't change is the file a line came from. So the collector counts a line for a namespace only when it has
exactly one namespace tag, exactly one `/var/log/pods/<namespace>_<pod>_<uid>/<container>` path, and the two name the
same namespace. It takes the pod, its UID and the container from that path too. Any other line is dropped, and counted
in the collector's `quarantined_events_total` metric on port 9598, which the [PodMonitor](#metrics-from-logs) scrapes:

| `reason` | The line had |
| --- | --- |
| `namespace tags` | no namespace tag, or more than one: a pod adding its own |
| `path tags` | more than one path |
| `path` | a path outside `/var/log/pods`: a file a pod asked the agent to read |
| `path namespace` | a path in another namespace than its tag: another namespace's logs, read at a pod's asking |

`claimed_namespace` is the namespace the line was tagged with, so the count shows who asked. The same annotations work
in Datadog itself, whatever reads the agent's logs, so the count is worth an alert.

### Opting a pod out

A pod labelled `vector.dev/collect=false` is left out, as with Vector's own agent. The Datadog Agent still reads it; to
stop that too, annotate the pod `ad.datadoghq.com/logs_exclude: "true"`.

### What else is different

- **No dedicated agents.** The Datadog Agent reads every node's logs, so `dedicatedAgents` is refused. A team that wants
  its logs on no shared agent [pushes them](#pushing-events) to its own aggregator instead.
- **The collector does every node's work.** It runs `datadogAgent.replicas` pods (2 by default), with the `resources`
  parameter for each. A namespace sending a flood costs the collector, not each node: in a test, one namespace writing
  as fast as it could took the collector to 6 cores. `namespaceRateLimit` caps what each namespace sends on, and the
  collector's resources cap the rest.
- **Multiline is best effort.** The Datadog Agent spreads its connections across the collector's pods, so a message
  split over several lines can arrive on two pods when the agent reconnects, and `multilineStart` then joins each part
  on its own. With one replica it always arrives whole; the Datadog Agent's own
  [multiline rules](https://docs.datadoghq.com/agent/logs/advanced_log_collection/) are the other
  way.

## Known limitations

- The `log-metrics` trait's metric names are checked when it is applied, but two components in one namespace naming the
  same metric with different types aren't: the gate accepts both, and Prometheus reads whichever it scrapes. Give each a
  name of its own.
- The `logs` trait can't check its `sinks` against the platform's when it is applied, since a definition can't read the
  addon's parameters. The gate refuses an unknown one, and says so in its log.
- Disabling the addon leaves the `vector.dev/collector=dedicated` label on a dedicated agent's namespace, so enabling it
  again would skip that namespace. Take the label off first:
  `kubectl label namespace team-bank vector.dev/collector-`.
- A dedicated agent's `/var/lib/vector-<namespace>` stays on each node after the agent is removed. It holds only
  Vector's read positions.

## Uninstall

```shell
vela addon disable vector
```

This removes the agents, the relay and their ConfigMaps. Teams' aggregators are their own Applications' and stay.
