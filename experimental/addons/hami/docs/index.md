---
title: HAMi
---

The HAMi addon installs [HAMi](https://project-hami.io), which lets workloads share a GPU. A pod asks for a vGPU, a
slice of one card with so many MiB of its memory and such a share of its compute, and HAMi finds a card with room for
it and holds the pod to what it asked for, without any change to the pod's image.

HAMi is two parts: a scheduler, which places pods asking for vGPUs, and a device plugin on each GPU node, which splits
its cards into vGPUs and enforces each one's limits. A component asks for its share with the
[`hami/v1alpha1/gpu-share` trait](#sharing-a-gpu); its reference page is linked from the
[addon's overview](/addons/catalog/hami/).

The trait is the `v1alpha1` API line of the `hami` crate, so an Application names it in full, as
`hami/v1alpha1/gpu-share`, which stays on that line when a later one ships beside it. A bare `gpu-share` is refused,
naming the full type to use; the installed definition is `hami-v1alpha1-gpu-share`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

Label your GPU nodes first: HAMi's device plugin runs only on nodes labelled `gpu=on`, unless `gpuNodeLabels` names
other labels.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
kubectl label node <gpu-node> gpu=on
vela addon enable hami
```

This installs HAMi `2.11.0` from `https://project-hami.github.io/HAMi` into `hami-system`, on every cluster, or the ones
`clusters` names. Check it is running:

```shell
vela status addon-hami -n vela-system
```

The addon needs KubeVela 1.12 or later. HAMi's device plugin needs NVIDIA's driver and container toolkit on each GPU
node, as NVIDIA's own device plugin does; if NVIDIA's GPU Operator or device plugin is running there, HAMi's takes its
place, so turn theirs off on those nodes first.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/hami/parameters) page.

A parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no
parameter, the hidden `values` parameter passes the
[chart values](https://github.com/Project-HAMi/HAMi/blob/v2.11.0/charts/hami/values.yaml) as they are, and overrides
what the parameters set. Nothing checks them, so use them at your own risk.

### Chart version

`version` takes an exact chart version, `2.11.0` by default, or a range within one minor such as `~2.11.0`, at `2.11.0`
or later. A range takes the newest chart in it each time the addon's Application reconciles, so HAMi upgrades in place
when a new chart is published, without an addon upgrade. That is why the default is an exact version.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart through a Flux `HelmRelease` (Flux 2.3 or later), and `installWith=argo` through
an Argo CD `Application`. The release keeps its name and namespace whichever installer you pick, so switching between
them adopts the running release. HAMi's chart has no CRDs, so nothing is left behind on uninstall. Choosing `flux` makes
the addon depend on the fluxcd addon 4.0.0 or later, and `argo` on the argocd addon 1.0.0 or later (both in the
experimental registry for now), which `vela addon enable` installs first if they are missing. An older one already
enabled is refused: upgrade it first.

## Splitting the cards

`splitCount` is how many vGPUs each card offers, so how many pods can share it, 10 by default. A pod asking for no
memory gets the whole card's (`defaultMemory=0`), and one asking for no cores is not capped (`defaultCores=0`), so set
both when pods should get a fair slice without asking:

```shell
vela addon enable hami splitCount=4 defaultMemory=6144 defaultCores=25
```

`memoryScaling` above 1 offers more memory than a card has, spilling the rest into host memory: `1.5` on a 24 GiB card
offers 36 GiB of vGPUs. It trades speed for room, so leave it at 1 unless the pods are known to fit.

### Which node and which card

`nodePolicy` picks a node for a pod: `binpack`, the default, fills one GPU node before the next, so whole nodes stay
free for large jobs; `spread` shares pods across them. `gpuPolicy` picks the card on that node: `spread`, the default,
shares pods across cards, `binpack` fills a card first, and `topology-aware` keeps a pod's cards close together. A
component can choose otherwise for its own pods with the trait's `nodePolicy` and `gpuPolicy`.

## Sharing a GPU

The `hami/v1alpha1/gpu-share` trait gives the component's container its vGPUs:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: chat
  namespace: ml
spec:
  components:
    - name: serve
      type: webservice
      properties:
        image: ghcr.io/example/serve:1.4
      traits:
        - type: hami/v1alpha1/gpu-share
          properties:
            memory: 8192
            cores: 50
```

Each replica gets one vGPU with 8192 MiB of a card's memory and half its compute; three replicas can share a 24 GiB
card. `gpus: 2` gives the container two vGPUs, on two different cards, each with that memory and compute. Memory is in
MiB, or `memoryPercent` gives a share of each card's instead. `container` names another container than the one called
after the component.

The trait works on Deployments, StatefulSets, Jobs and CronJobs. It sets the container's limits, so HAMi's resources
appear in the workload as you would write them yourself:

| Trait | Container limit |
| --- | --- |
| `gpus: 2` | `nvidia.com/gpu: 2` |
| `memory: 8192` | `nvidia.com/gpumem: 8192` |
| `memoryPercent: 25` | `nvidia.com/gpumem-percentage: 25` |
| `cores: 50` | `nvidia.com/gpucores: 50` |

`gpuTypes` and `excludeGpuTypes` choose card models, `gpuTypes: [A100]` matching any card whose model contains `A100`;
`mode` asks for `mps` or `mig` sharing where a node offers it. Those are set as pod annotations HAMi reads.

Changing the trait's properties changes the pod template, so a Deployment rolls its pods.

List `hami/v1alpha1/gpu-share` after any trait that sets the container's resources. The built-in `resource` trait
replaces the container's limits whole, so after `hami/v1alpha1/gpu-share` it drops HAMi's; before it, both sets of
limits are kept.

### Which pods HAMi schedules

HAMi's webhook sends a pod to HAMi's scheduler when it asks for HAMi's resources; every other pod keeps the default
scheduler. `excludeNamespaces` keeps the webhook out of namespaces entirely. The webhook fails open, so a pod created
while HAMi is down goes to the default scheduler, which cannot place it on a vGPU, so it stays `Pending` until it is
recreated.

## Quotas with Kueue

To put a quota on how much GPU each team uses, enable the [Kueue addon](/addons/catalog/kueue/) with `hamiQuotas=true`.
Kueue then counts each workload's vGPU memory and cores as totals, and queues the workloads that would take a team over
its share. The Kueue addon's [Sharing GPUs fairly with HAMi](/addons/catalog/kueue/guide#sharing-gpus-fairly-with-hami) has
a queue for it.

## Trying it without GPUs

HAMi's scheduler can be tried on any cluster by giving a node fake cards. **Use a test node only**: a pod placed on a
fake card gets no GPU and no limit is enforced, and with no device plugin to finish each bind, HAMi binds one pod per
node every 5 minutes (`node lock contention`). The fake cards stay on the node until you take them off (step 4).

1. Enable the addon with the device plugin off:

   ```shell
   vela addon enable hami devicePlugin=false
   ```

2. Write what a device plugin would: the vGPU count, memory and cores in the node's capacity. This gives the node two
   24 GiB cards split 10 ways:

   ```shell
   kubectl patch node <node> --subresource=status --type=json -p '[
     {"op":"add","path":"/status/capacity/nvidia.com~1gpu","value":"20"},
     {"op":"add","path":"/status/capacity/nvidia.com~1gpumem","value":"49152"},
     {"op":"add","path":"/status/capacity/nvidia.com~1gpucores","value":"200"}]'
   ```

3. Name the cards in an annotation:

   ```shell
   kubectl annotate node <node> 'hami.io/node-nvidia-register=[
     {"id":"GPU-MOCK-0","index":0,"count":10,"devmem":24576,"devcore":100,"type":"NVIDIA-MOCK","health":true,"numa":0,"mode":"hami-core"},
     {"id":"GPU-MOCK-1","index":1,"count":10,"devmem":24576,"devcore":100,"type":"NVIDIA-MOCK","health":true,"numa":0,"mode":"hami-core"}]'
   ```

   HAMi then places pods on the fake cards, and refuses one with no room (`CardInsufficientCore`,
   `CardInsufficientMemory`), as it would with real ones.

4. When you're done, delete the pods that use them, then take the cards off the node, with the lock HAMi leaves there:

   ```shell
   kubectl annotate node <node> hami.io/node-nvidia-register- hami.io/mutex.lock-
   kubectl patch node <node> --subresource=status --type=json -p '[
     {"op":"remove","path":"/status/capacity/nvidia.com~1gpu"},
     {"op":"remove","path":"/status/capacity/nvidia.com~1gpumem"},
     {"op":"remove","path":"/status/capacity/nvidia.com~1gpucores"}]'
   ```

The chart's own mock device plugin, `values.mockDevicePlugin.enabled`, writes the same from the annotation; in chart
2.11.0 its image cannot read the chart's device config and crashes, so the addon has no parameter for it.

## Already running HAMi

If you installed HAMi with Helm already, as the release `hami` in `hami-system`, the defaults adopt it in place. A
release by another name is taken over with `releaseName`:

```shell
vela addon enable hami releaseName=my-hami
```

To keep running HAMi another way and use the trait only, enable the addon with `chartInstall=false`.

[Already running hami?](/addons/catalog/hami/already-running) has what each installer does with a release it finds, what
the addon refuses, and how to let your own Argo CD Application or Flux HelmRelease go.

## Known limitations

- **NVIDIA cards only.** HAMi supports other vendors' accelerators, but the addon's parameters and the
  `hami/v1alpha1/gpu-share` trait cover NVIDIA's. Other vendors' settings go through `values`.
- **`monitoring=true` needs the Prometheus operator's CRDs** installed first. The addon doesn't install them.
- **A later trait can drop the `hami/v1alpha1/gpu-share` limits.** A trait that replaces a container's resources,
  such as `resource`, undoes `hami/v1alpha1/gpu-share` listed before it, and neither trait can see the other; list
  `hami/v1alpha1/gpu-share` last.
- **The `hami/v1alpha1/gpu-share` trait reports what it asked for, not what the pod got.** A trait's status sees only
  what the trait creates, so a pod waiting for a card with room shows as `Pending` on the component.
- **VelaUX cannot add the trait to an application yet.** It lists them by their installed names, such as
  `hami-v1alpha1-gpu-share`, and writes that name as the type, which KubeVela refuses for a crate's definition. Write the
  Application in YAML, with the full `hami/v1alpha1/gpu-share` type, until VelaUX knows crates.

## Uninstall

```shell
vela addon disable hami
```

Pods already running on a vGPU keep it; new pods asking for HAMi's resources stay `Pending` until HAMi is back.
The chart's install hook makes the webhook's certificate Secret, `hami-scheduler-tls`, outside the release, so it stays
in `hami-system`; delete the namespace to remove it.
