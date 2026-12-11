# Dapr (experimental)

Installs [Dapr](https://dapr.io), the Distributed Application Runtime, which gives each app a sidecar with state,
pub/sub, bindings, secrets, service invocation, actors and workflows behind one API, from its chart into `dapr-system`,
on every cluster, or the ones `clusters` names.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable dapr                    # Dapr 1.19.3
vela addon enable dapr installWith=flux   # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

| Definition | Type | What it is |
| --- | --- | --- |
| `dapr/v1alpha1/state-store` | Component | A state store, its fields typed for every stable and beta store |
| `dapr/v1alpha1/pubsub` | Component | A pub/sub broker, typed the same way |
| `dapr/v1alpha1/binding` | Component | An input or output binding |
| `dapr/v1alpha1/secret-store` | Component | A secret store |
| `dapr/v1alpha1/config-store` | Component | A configuration store |
| `dapr/v1alpha1/component` | Component | HTTP middleware, the binary store, and any alpha component, checked against components-contrib's schema |
| `dapr/v1alpha1/resiliency` | Component | Timeouts, retries and circuit breakers, and what they apply to |
| `dapr/v1alpha1/configuration` | Component | The sidecars' tracing, metrics, features, middleware and access control |
| `dapr/v1alpha1/sidecar` | Trait | Gives a Deployment's or StatefulSet's pods a Dapr sidecar |
| `dapr/v1alpha1/subscription` | Trait | Subscribes the app to a topic |
| `dapr/v1alpha1/existing-component` | Source | Reads a Component another Application made, checking its kind and that it is for the app |
| `dapr-publish-injection`, `dapr-subscribe-injection`, `dapr-publish-message-broker`, `dapr-subscription` | Trait | 1.0.0's, as released |

No definition takes a credential's value: Component fields holding one take a reference to a Secret or a secret store.

This replaces the experimental dapr 1.0.0, which ran Dapr 1.6 through the fluxcd addon. The upgrade from it is a
reinstall, refused until 1.0.0 is disabled: see Upgrading from 1.0.0 in `docs/upgrading.md`.

Needs KubeVela 1.12 or later and Kubernetes 1.35 or later. `version` is an exact Dapr version from 1.17.0, moved one
minor at a time. The CRDs come from the release's tag through a Job and upgrade with it; disabling leaves them, with
every Component, and the scheduler's volumes.

## The Component definitions

The five building-block definitions and `component`'s schema are generated from components-contrib's
`component-metadata-bundle.json` for the Dapr version `parameter.cue` pins. After changing that version:

```shell
hack/dapr-components/sync.sh
```

## Tests

```shell
vela def test experimental/addons/dapr/tests
```
