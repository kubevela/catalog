# KServe

Installs [KServe](https://kserve.github.io/website/) `v0.21.0`, which serves machine learning and generative AI
models behind a standard inference API, with definitions for the models and the runtimes that serve them. The charts
install with the built-in `helmchart` component, or through Flux or Argo CD, into the `kserve` namespace on every
cluster (or those `clusters` names). cert-manager 3.0.0 or later is a dependency, enabled first.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kserve                                          # Standard mode, cluster-local models
vela addon enable kserve ingress=ingress ingressClassName=traefik # models behind an Ingress
vela addon enable kserve installWith=flux llm=true                # with LLMInferenceService (llm-d)
```

A model is a `kserve/v1alpha1/inference-service` component naming its format and storage URI. `kserve/v1alpha1/serving-runtime` offers
a runtime of your own; the `kserve/v1alpha1/autoscaling` and `kserve/v1alpha1/accelerator` traits scale a model and give it GPUs. With
`llm=true`, `kserve/v1alpha1/llm-inference-service` serves a large language model on llm-d. The guide is in
[docs/index.md](docs/index.md); every parameter and definition is on the addon's page at
https://kubevela.io/addons/catalog/kserve.

The definitions are the `v1alpha1` API line of the `kserve` crate, so an Application names them in full, as
`type: kserve/v1alpha1/inference-service`; a bare `inference-service` is refused.

The addon installs several charts in order: `kserve-crd`, `kserve-resources`, then `kserve-runtime-configs`, and with
`llm=true`, `kserve-llmisvc-crd` and `kserve-llmisvc-resources`. They are listed in `_install.charts` in
`template.cue`, which the shared install in `resources/install.cue` (synced from `hack/addon-install`) reads. The `vela`
installer takes `kserve-crd-minimal` under the release name `kserve-crd` and refuses `llm=true` (the guide's
Limitations say why); Flux and Argo CD take the full CRDs.
`metadata.cue` installs `kserve/v1alpha1/llm-inference-service` only in its `llm` scenario, and adds the envoy-gateway
addon as a dependency when `llm=true`, unless `gatewayAPI=existing` says the cluster already runs the Gateway API.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. For the `model-serving` addon, which runs Seldon Core and
has no upgrade path into KServe, see the guide's "Moving from model-serving".

## Tests

```shell
vela def test experimental/addons/kserve/tests
```
