---
title: Dapr
---

The dapr addon installs [Dapr](https://dapr.io), the Distributed Application Runtime. Dapr runs a sidecar beside each
app that gives it state, pub/sub, bindings, secrets, service invocation, actors and workflows through one API, and
leaves the backing services (Redis, Kafka, a cloud's queues) to Components the platform writes. Apps call
`localhost`; which Redis or which broker sits behind a name is the platform team's to choose, and to change.

The addon's definitions are the `v1alpha1` API line of the `dapr` crate, so an Application names each one in full,
as `dapr/v1alpha1/state-store`; the installed definition is `dapr-v1alpha1-state-store`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/dapr/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable dapr
```

This installs Dapr `1.19.3` from its chart at `https://dapr.github.io/helm-charts` into `dapr-system`, on every
cluster, or the ones `clusters` names: its operator, sidecar injector, Sentry (which issues the sidecars' mTLS
certificates), placement and scheduler. Each cluster runs its own Dapr, as sidecars need a control plane beside them.
Check it is running:

```shell
vela status addon-dapr -n vela-system
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.35 or later, the oldest Dapr 1.19 is tested on.
`chartInstall=false` installs the definitions alone, without that floor.

`version` takes an exact Dapr version, from `1.17.0` to the newest 1.19. A range is refused, since the CRDs come from
one release. Dapr upgrades one minor at a time, so going from 1.17 straight to 1.19 is refused, as is a downgrade: see
[Upgrading](/addons/catalog/dapr/upgrading).

### CRDs

The chart installs without its CRDs. A Job ahead of it applies them from the Dapr release's tag on GitHub, with
server-side apply, on every install and upgrade, so they upgrade with Dapr, as Dapr's own upgrade guide asks. Each
cluster needs to reach `raw.githubusercontent.com`, or a mirror with the same layout named in `crdsURL`.

Disabling the addon leaves the CRDs, on every installer, so every Component, Subscription, Resiliency and
Configuration stays in place, with no sidecar reading them until Dapr is back.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later; `installWith=argo`
writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the experimental registry, and
the addon enables either dependency when it is missing; an older one already enabled is refused. The addon waits until
Flux or Argo CD has Dapr running before it reports healthy.

```shell
vela addon enable dapr installWith=flux
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/dapr/parameters) page. A parameter
left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no parameter, the
hidden `values` parameter passes [chart values](https://github.com/dapr/dapr/blob/v1.19.3/charts/dapr/values.yaml)
as they are. They override what the parameters set. Nothing checks them, so use it at your own risk.

`highAvailability` runs three replicas of each control plane service, with a PodDisruptionBudget each. `mtls` is on by
default. `monitoring` annotates the control plane and sidecars for Prometheus to scrape. `logLevel` and `jsonLogs`
are for the control plane; each app's sidecar takes its own from the sidecar trait. `resources`, `nodeSelector`,
`tolerations` and `priorityClassName` apply to every control plane service; the chart keeps them on Linux nodes and
sets no other affinity. `imageRegistry` points the control plane and the sidecars at a mirror.

The scheduler, which keeps actor reminders, workflow timers and scheduled jobs, runs three replicas, each with a
volume, by default. `schedulerStorageSize` and `schedulerStorageClass` set those volumes at the first install; the
scheduler keeps them as they were made. `schedulerStorage=in-memory` runs it without volumes, losing what it holds
whenever a scheduler pod restarts.

Already running Dapr, from a `helm install` or `dapr init -k`, your own Argo CD Application or a Flux HelmRelease?
[Already running dapr?](/addons/catalog/dapr/already-running) has what the addon does with it, what it refuses, and
how to hand it over.

## A state store and an app

Dapr's hello world: a Node.js app that keeps an order in a Redis state store, through its sidecar. The store is a
component, the app a `webservice` with the sidecar trait, in one Application. The store's password comes from the
`redis` Secret, which a Redis chart such as Bitnami's makes.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: hello-dapr
  namespace: default
spec:
  components:
    - name: statestore
      type: dapr/v1alpha1/state-store
      properties:
        type: redis
        metadata:
          redisHost: redis-master.default.svc:6379
          redisPassword:
            name: redis
            key: redis-password
    - name: nodeapp
      type: webservice
      properties:
        image: ghcr.io/dapr/samples/hello-k8s-node:latest
        ports:
          - port: 3000
            expose: true
      traits:
        - type: dapr/v1alpha1/sidecar
          properties:
            appPort: 3000
```

The store's name is the component's, `statestore`, which is the name the app passes to Dapr's state API. The sidecar
injector adds a `daprd` container to the app's pods, which loads the store when it starts. The store component is
healthy once the Component exists, and the trait's status names the app id and the port Dapr reaches it on.

Components for every stable and beta building block have a definition each, their fields typed from components-contrib's
schema for Dapr 1.19.3, the addon's default `version`, so a mistyped field or a missing required one is refused before
anything is applied. With `version` on 1.17 or 1.18, a field added since is accepted, and the older Dapr doesn't read
it:

| Definition | Type | What it is |
| --- | --- | --- |
| [`state-store`](/addons/catalog/dapr/definitions/dapr-v1alpha1-state-store) | Component | Where apps and actors keep state |
| [`pubsub`](/addons/catalog/dapr/definitions/dapr-v1alpha1-pubsub) | Component | The broker apps publish to and subscribe through |
| [`binding`](/addons/catalog/dapr/definitions/dapr-v1alpha1-binding) | Component | An external system that triggers an app, or that it calls out to |
| [`secret-store`](/addons/catalog/dapr/definitions/dapr-v1alpha1-secret-store) | Component | Where apps, and other Components' references, read secrets |
| [`config-store`](/addons/catalog/dapr/definitions/dapr-v1alpha1-config-store) | Component | Configuration items apps read and watch |
| [`component`](/addons/catalog/dapr/definitions/dapr-v1alpha1-component) | Component | HTTP middleware, the binary store, and any alpha component, checked against the same schema |
| [`resiliency`](/addons/catalog/dapr/definitions/dapr-v1alpha1-resiliency) | Component | Timeouts, retries and circuit breakers, and what they apply to |
| [`configuration`](/addons/catalog/dapr/definitions/dapr-v1alpha1-configuration) | Component | Tracing, metrics, features, middleware pipelines and access control for the sidecars that take it |
| [`sidecar`](/addons/catalog/dapr/definitions/dapr-v1alpha1-sidecar) | Trait | Gives a Deployment's or StatefulSet's pods a Dapr sidecar |
| [`subscription`](/addons/catalog/dapr/definitions/dapr-v1alpha1-subscription) | Trait | Subscribes the app to a topic, with routing rules and a dead letter topic |
| [`existing-component`](/addons/catalog/dapr/definitions/dapr-v1alpha1-existing-component) | Source | Reads a Component another Application made, checking it's the kind the app expects and for its app |

### Components the platform publishes

Where a platform team publishes the Components, as in the state store page's example, an app's Application reads one
with the [`existing-component`](/addons/catalog/dapr/definitions/dapr-v1alpha1-existing-component) source. It stops
the Application before deploying when the Component is missing, isn't the building block the app expects, or is
scoped to other apps, rather than leaving the app's first call to fail, and gives the name for the app's own
settings.

## Credentials

No definition takes a credential's value. A field that holds one, such as `redisPassword`, takes a reference,
`{name, key}`, which Dapr resolves when the sidecar loads the Component: to a Secret in the Application's namespace,
or, with `secretStore`, to a [secret store](/addons/catalog/dapr/definitions/dapr-v1alpha1-secret-store) such as
Vault. Written inline it's refused. That keeps every credential out of the Application and out of what KubeVela
records about the objects it applies, and lets the Secret rotate without touching the Application. Enabling the addon
waits on no credential.

## Definitions from 1.0.0

Addon 1.0.0's traits, `dapr-publish-injection`, `dapr-subscribe-injection`, `dapr-publish-message-broker` and
`dapr-subscription`, ship as they were, so Applications using them keep working. New work is better on the crate's
definitions, which type their fields, take credentials only by reference, and cover every building block.

## Disabling

```shell
vela addon disable dapr
```

Disabling uninstalls Dapr's control plane. Sidecars already running keep running, but without Sentry, placement and
the scheduler, so restart or remove apps' pods first. It leaves, on every installer:

- Dapr's CRDs, and every Component, Subscription, Resiliency and Configuration in them.
- The scheduler's volumes, one per replica, which Kubernetes keeps when a StatefulSet goes. They hold the reminders,
  timers and jobs the scheduler had, and a later install with the same namespace picks them up again. To let them go:

  ```shell
  kubectl -n dapr-system delete pvc -l app=dapr-scheduler-server
  ```

- The namespace. Once nothing else of yours is in it, on each cluster the addon ran on:

  ```shell
  kubectl delete namespace dapr-system
  ```

## Upgrading

Dapr upgrades one minor at a time, and the addon refuses a step that skips one. The CRDs upgrade with it. An upgrade
from addon 1.0.0, which ran Dapr 1.6, is a reinstall: see
[Upgrading from 1.0.0](/addons/catalog/dapr/upgrading#upgrading-from-100).
