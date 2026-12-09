# KAITO

Installs [KAITO](https://github.com/kaito-project/kaito), the Kubernetes AI Toolchain Operator, which serves and
fine-tunes large language models and finds or provisions the GPU nodes they need. The chart installs with the built-in
`helmchart` component, or through Flux or Argo CD.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kaito                              # KAITO 0.13.0, on the GPU nodes you have
vela addon enable kaito nodeProvisioner=karpenter    # GPU nodes from Karpenter, installed first
vela addon enable kaito 'version=~0.13.0'            # the newest KAITO 0.13
```

| Definition | Type | Makes |
| --- | --- | --- |
| `kaito/v1alpha1/model` | Component | A Workspace serving a preset, a Hugging Face model id or a model server's image |
| `kaito/v1alpha1/model-set` | Component | An InferenceSet: replicas of a model |
| `kaito/v1alpha1/tuning` | Component | A Workspace running a LoRA or QLoRA tuning job |
| `kaito/v1alpha1/adapter` | Trait, on a model or model set | LoRA adapters served beside a preset |

The definitions are the `v1alpha1` API line of the `kaito` crate, so an Application names them in full, as
`type: kaito/v1alpha1/model`; a bare `model` is refused.

Needs KubeVela 1.12 or later and Kubernetes 1.35 or later. `nodeProvisioner` defaults to `byo`, the GPU nodes you
already have, so the install runs on any cluster; a model given by `image`, such as an AIKit one, serves on CPU. See
the [addon docs](docs/index.md) for GPU nodes, serving, tuning and the status messages.

`version` is an exact chart version, or a range within one `0.x` minor, such as `~0.13.0`, at `0.13.0` or later.
KAITO's RAG engine is a separate chart, and not part of this addon.

## Tests

```shell
vela def test experimental/addons/kaito/tests
```
