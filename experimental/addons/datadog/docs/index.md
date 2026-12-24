---
title: Datadog
---

The datadog addon puts Datadog into an Application's workflow. Its steps call Datadog's API as a rollout goes: record
the deployment for DORA Metrics, hold a rollout back while monitors or SLOs say the service is unwell, soak a new
version and fail if anything triggers, mute monitors while it rolls out, and run Synthetic tests against it. Two
sources read from Datadog for the rest of the Application, the IP ranges Datadog publishes and an entity from the
Software Catalog, and a trait tags a workload for the Datadog Agent on its node.

Nothing runs in the cluster: the addon installs definitions and a config template, and the steps run in KubeVela's
own workflow. It doesn't install the Datadog Agent. For that, and for Datadog resources such as monitors and SLOs kept
as Kubernetes objects, use the [datadog-operator addon](/addons/catalog/datadog-operator/); the two sit side by side.

The definitions are the `v1alpha1` API line of the `datadog` crate, so an Application names each one in full, as
`datadog/v1alpha1/monitor-gate`; the installed definition is `datadog-v1alpha1-monitor-gate`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/datadog/).

## Install

The addon is in the catalog's experimental registry, which the first command adds. It needs KubeVela 1.12 or later.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable datadog
```

## Keys

The steps and the `catalog-entity` source read the keys from a Config made from the `datadog-credentials` template,
in the Application's own namespace. Make one per namespace that uses the steps:

```shell
vela config create datadog -t datadog-credentials -n shop \
  site=datadoghq.eu apiKey=<your API key> appKey=<your application key>
```

`site` is the Datadog site your organisation signs in at, `datadoghq.com` (US1) by default. The steps look for a
Config named `datadog`; to use another, give its name to each step as `credentials`.

The Config writes two objects into the namespace: a Secret named for the Config, holding `api-key` and `app-key`, and a
ConfigMap `<config>-site`, holding the site and whether there is an application key. The steps never read the Secret
into a value: they name it, and KubeVela puts the keys into the request's headers as it sends it, so a key never
appears in a step's message, its outputs, the Application's status or the ResourceTracker. `catalog-entity` reads the
Secret itself, since a source can't name one, and leaves the keys out of what it caches and of any error it raises.

Where a request goes comes from the site, which must be one of Datadog's: anyone who can edit the ConfigMap can move
the keys between Datadog's sites, but never send them anywhere else.

An API key alone is enough for `deployment`. Everything else needs an application key, scoped to what it does:

| Definition | Application key scope |
| --- | --- |
| `deployment` | `dora_metrics_read`, to find a run's deployment before recording it |
| `monitor-gate` | `monitors_read` |
| `slo-gate` | `slos_read` |
| `mute`, `unmute` | `monitors_downtime` |
| `synthetics` | `synthetics_write`, `synthetics_read` |
| `catalog-entity` | `apm_service_catalog_read` |

A step refused by Datadog fails and names the scope it needed.

## Gating a rollout

Steps run in order, so a gate goes where it should hold the workflow:

- `slo-gate`, before the deploy, stops a rollout while an SLO is breached or low on error budget. It checks once.
- `monitor-gate`, after the deploy, either waits for monitors to pass (`wait`, the default, up to `timeout`), checks
  them once (`check`), or soaks: it waits `duration` and fails if any monitor triggers in that time (`soak`).
  It names its monitors under `monitors`, by `ids` or by `tags`, one of the two.
- `synthetics`, after the deploy, triggers Synthetic tests and waits for their results. Each run counts toward
  Datadog's Synthetics billing, so it triggers once per workflow run, and a step that waits, or a controller that
  restarts, polls the same batch rather than starting another.

A gate that matches nothing fails, so a typo in a tag or query never lets a rollout through. `timeout` and `duration`
count from when the step first ran, and Datadog's own clock tells the time, so a soak survives a controller restart.

A step that waits retries with KubeVela's backoff: once a second at first, then less and less often, down to once a
minute while nothing changes. So a soak or a wait can run up to a minute past its `duration` or `timeout`.
A 429 or a 5xx from Datadog waits and tries again; anything else Datadog refuses fails the step with Datadog's reason.

## Recording deployments

`deployment` records the Application's rollout in DORA Metrics, starting when the workflow run started and finishing
when the step runs, so put it after the steps that deploy. The deployment's id names the namespace, the Application
and the run, so with an application key a retry or a restarted controller finds it already recorded and records
nothing. A new revision, `vela workflow restart` or `vela rollback` starts a new run, and counts as a new deployment.
Without an application key the step can't look first, so a retry after Datadog answered can record it twice.

## Muting monitors

`mute` makes a downtime that ends by itself after `duration`, at most 4 hours, so a workflow that fails half-way never
leaves monitors muted. It names them under `monitors`, one by `id` or every monitor carrying the `tags` given. `unmute` ends it sooner: pass it `mute`'s `downtimeID` output, as the
example on `mute`'s page does. The downtime's message names the
Application and the run, so you can tell the step's downtimes from others in Datadog.

## Sources

Sources need the `EnableCelExpressions` feature gate on the controller, and each Application opts in with the
annotation `app.oam.dev/cel-expressions: "true"`; see [Sources](/docs/getting-started/sources) for how properties read them.
`ip-ranges` needs no key and caches each site's list for a day; `catalog-entity` caches an entity for ten minutes, per
namespace. If Datadog can't be reached when a cached value is due to refresh, both keep serving the last one they read.

## Tagging workloads

The `service` trait sets [unified service tagging](https://docs.datadoghq.com/getting_started/tagging/unified_service_tagging/)
on a Deployment, StatefulSet, DaemonSet, CronJob or Job, and connects its container to the Datadog Agent on the node,
through the agent's sockets (the default) or the node's address. It does what the datadog-operator's admission
controller does, for clusters that run the agent without it.

The `datadog` trait from earlier versions of the addon is still installed, so Applications that use it keep working,
but it isn't documented any more; move to `datadog/v1alpha1/service`, which takes `env`, `version` and the service
name in the same way.

## What disabling leaves

Disabling the addon is refused while Applications still use its definitions; delete them first. Disabling removes the
definitions and the `datadog-credentials` template. Configs made from it stay, with their Secrets and `-site`
ConfigMaps, since they're yours: delete them with `vela config delete`. What the sources cached stays in `vela-system`,
as Secrets named for the source, holding what they read and never a key, until KubeVela's source cache clean-up finds
them unused past their time to live.
