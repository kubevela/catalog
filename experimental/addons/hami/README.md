# HAMi

Installs [HAMi](https://project-hami.io), which lets workloads share NVIDIA GPUs: a pod asks for a slice of a card's
memory and compute, and HAMi places it on a card with room and holds it to that slice. The chart installs with the
built-in `helmchart` component on every cluster, or the ones `clusters` names, or through Flux or Argo CD.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
kubectl label node <gpu-node> gpu=on
vela addon enable hami
```

| Definition | Type | What it is |
| --- | --- | --- |
| `hami/v1alpha1/gpu-share` | Trait | Gives a container vGPUs, each with a share of a card's memory and compute |

The trait is the `v1alpha1` API line of the `hami` crate, so an Application names it in full, as
`type: hami/v1alpha1/gpu-share`; a bare `gpu-share` is refused.

Needs KubeVela 1.12 or later, Kubernetes 1.23 or later, and NVIDIA's driver and container toolkit on the GPU nodes. With the Kueue addon's
`hamiQuotas`, Kueue puts quotas on what each team shares: see the [addon docs](docs/index.md#quotas-with-kueue).

## Tests

```shell
vela def test experimental/addons/hami/tests
```
