---
title: KAITO
---

The KAITO addon installs [KAITO](https://github.com/kaito-project/kaito), the Kubernetes AI Toolchain Operator. You
name a model, and KAITO finds or provisions the GPU nodes it needs and serves it with vLLM behind an OpenAI-compatible
API. It also fine-tunes models with LoRA or QLoRA. The addon gives application teams four definitions for that:
[serving a model](#serve-a-model), [running replicas of it](#scale-out), [tuning one](#fine-tune-then-serve-the-result),
and serving the adapters a tuning job makes. Each has its own reference page, linked from the
[addon's overview](/addons/catalog/kaito/).

The definitions are the `v1alpha1` API line of the `kaito` crate, so an Application names each one in full, as
`kaito/v1alpha1/model`, which stays on that line when a later one ships beside it. A bare `model` is refused, naming
the full type to use; the installed definition is `kaito-v1alpha1-model`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named.

:::info
The addon needs KubeVela 1.12 or later and Kubernetes 1.35 or later. It installs KAITO `0.13.0`.
:::

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kaito
```

This installs the KAITO `workspace` chart, `0.13.0`, from `https://kaito-project.github.io/kaito/charts/kaito` into
`kaito-workspace`, on every cluster KubeVela manages. To install on some clusters only, name them:

```shell
vela addon enable kaito clusters='{local}'
```

Check it is running:

```shell
vela status addon-kaito -n vela-system
kubectl get pods -n kaito-workspace
```

By default KAITO uses the GPU nodes you already have ([bring your own](#gpu-nodes)), so the install works on any
cluster, GPUs or not. Alongside the controller, it runs node feature discovery, which labels the nodes, and GPU feature
discovery and the NVIDIA device plugin, which only run on GPU nodes and so sit at zero pods on a cluster without any.

If you already installed KAITO by its own guide (`helm upgrade --install kaito-workspace kaito/workspace -n
kaito-workspace`), enabling the addon adopts that release in place, with no restart. If you followed the chart's README
instead and named the release `workspace`, add `releaseName=workspace`.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/kaito/parameters) page.

For a chart setting with no parameter, the hidden `values` parameter passes
[chart values](https://github.com/kaito-project/kaito/blob/v0.13.0/charts/kaito/workspace/values.yaml) as they are, and
overrides what the parameters set. Nothing checks them, so use it at your own risk. It is the way to the settings the
addon leaves alone: Azure node class changes, ModelMirror sizing, the production stack.

### Chart version

`version` takes an exact chart version, which is what the addon pins, or a range within one `0.x` minor, such as
`~0.13.0`. KAITO is still `0.x`, and its minor releases change its API (`0.13.0` changed how an InferenceSet picks its
nodes), so the addon refuses a range that reaches the next minor, such as `>=0.13 <1`:

```shell
vela addon enable kaito 'version=~0.13.0'
```

A range takes the newest chart in it each time the addon's Application reconciles, so KAITO upgrades in place when a new
patch release is published, without an addon upgrade. That is why the default is an exact version. The addon also
refuses a version below `0.13.0`.

Already running kaito, from a `helm install`, your own Argo CD Application or a Flux HelmRelease? [Already running
kaito?](/addons/catalog/kaito/already-running) has what the addon does with it, what it refuses, and how to hand it
over.

## GPU nodes

`nodeProvisioner` decides where KAITO's GPU nodes come from:

| `nodeProvisioner` | What it does | What it needs |
| --- | --- | --- |
| `byo` (default) | Uses the nodes you have, picking them by their GPUs or by the labels you give | GPU nodes with drivers and the device plugin, or the NVIDIA GPU Operator |
| `karpenter` | Provisions a node for each model with Karpenter | Karpenter running first, on Azure or AWS |
| `azure-gpu-provisioner` | Provisions AKS GPU node pools | AKS, and the gpu-provisioner. Deprecated upstream |

### Your own GPU nodes

With `byo`, a model either names the nodes it runs on with `nodeSelector`, or leaves KAITO to pick a node with a
suitable GPU. Your GPU nodes need their drivers installed. The addon's GPU feature discovery labels them with what GPU
they have, and its device plugin advertises the GPUs to Kubernetes.

If the cluster runs the [NVIDIA GPU Operator](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/overview.html),
it brings both of its own, so turn the addon's off:

```shell
vela addon enable kaito gpuFeatureDiscovery=false devicePlugin=false
```

Running both sets fails on clashing CRDs.

### Karpenter

Install Karpenter first, by upstream's guide for [Azure](https://kaito-project.github.io/kaito/docs/azure) or
[AWS](https://kaito-project.github.io/kaito/docs/aws). KAITO fails to start without Karpenter's NodeClass CRD. Then:

```shell
vela addon enable kaito nodeProvisioner=karpenter
```

On Azure that is all: KAITO uses the chart's two AKSNodeClasses, `image-family-ubuntu` (the default) and
`image-family-azure-linux`. On AWS, give the node role from Karpenter's setup, and KAITO creates an EC2NodeClass named
`default` for the cluster:

```shell
vela addon enable kaito nodeProvisioner=karpenter cloudProvider=aws clusterName=prod \
  karpenter.provider=aws karpenter.aws.nodeRole=KarpenterNodeRole-prod
```

`clusterName` is how Karpenter finds the cluster's subnets and security groups (`karpenter.sh/discovery`). With
Karpenter, a model takes `capacityType: spot` for spot nodes, and `nodeClass` to pick one of the node classes.

### Local NVMe

Some cloud GPU machines have local NVMe disks, and models load faster from them. `localNVMe=true` installs the local CSI
driver that uses them. It is off by default: it is a privileged DaemonSet on every node, and does nothing on machines
without those disks.

## Serve a model

A model by its KAITO preset name or its Hugging Face id:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: assistant
  namespace: ai
spec:
  components:
    - name: phi4-mini
      type: kaito/v1alpha1/model
      properties:
        model: microsoft/Phi-4-mini-instruct
        instanceType: Standard_NC24ads_A100_v4
        nodeSelector:
          apps: phi4-mini
```

KAITO's [presets](https://kaito-project.github.io/kaito/docs/presets) are tested and tuned upstream. Any other Hugging
Face model vLLM supports works too, on a best-effort basis. `instanceType` is required when KAITO provisions the nodes;
with your own nodes it narrows them to that machine size.

`model`, `instanceType`, `nodeSelector`, `gpuPartition` and `capacityType` can't change once the model is created: KAITO
sizes and places it from them. KubeVela refuses a change to any of them, and KAITO refuses one set afterwards that was
left out at first, such as a `nodeSelector` added to a running model. To change them, deploy the model under a new
name and move over.

### Gated models

A gated Hugging Face model needs a token. Put it in a Secret in the Application's namespace, under `HF_TOKEN`:

```shell
kubectl create secret generic hf-token -n ai --from-literal=HF_TOKEN=<your token>
```

and name it in `accessSecret: hf-token`.

### vLLM settings

`config` names a ConfigMap holding vLLM's settings under `inference_config.yaml`, as KAITO's
[inference guide](https://kaito-project.github.io/kaito/docs/inference) shows. `performanceMode` picks one of vLLM's
presets for latency or throughput, and `speculativeDecoding` turns on a preset's draft model where it has one.

### Reaching it

KAITO makes a Service named after the component, on port 80, serving the OpenAI API under `/v1`. The component's
status shows it as `endpoint`:

```shell
vela status assistant -n ai
```

From inside the cluster:

```shell
curl http://phi4-mini.ai.svc/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model": "phi-4-mini-instruct", "messages": [{"role": "user", "content": "Hello"}]}'
```

## Run a model without a GPU

`image` runs a model server's container image instead of a preset, as long as it listens on port 5000 with an
OpenAI-compatible API. [AIKit](https://kaito-project.github.io/aikit/docs/) packages models that way, and runs small ones
on CPU, which makes it a good way to try KAITO on a laptop cluster:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: llama
  namespace: ai
spec:
  components:
    - name: llama
      type: kaito/v1alpha1/model
      properties:
        image: ghcr.io/kaito-project/aikit/llama3.2:1b
        args: ["run", "--address=:5000"]
        resources:
          requests:
            memory: 3Gi
        nodeSelector:
          apps: llama
```

With your own nodes and no `nodeSelector`, KAITO looks for a GPU node, so label the node to run on first:

```shell
kubectl label node <node> apps=llama
```

Then, once it is healthy:

```shell
kubectl port-forward -n ai svc/llama 8080:80
curl http://localhost:8080/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model": "llama-3.2-1b-instruct", "messages": [{"role": "user", "content": "Hello"}]}'
```

Check a model's memory needs before running it: a 1B to 3B model takes 2 to 4 GiB. An image built for GPUs asks for
them with `gpus`.

## Scale out

`kaito/v1alpha1/model-set` takes the same model fields, plus `replicas`, and makes a KAITO InferenceSet. Each replica is a
Workspace of its own, on its own GPU nodes, with its own Service:

```yaml
    - name: phi4-pool
      type: kaito/v1alpha1/model-set
      properties:
        model: phi-4-mini-instruct
        replicas: 3
        nodeCountLimit: 3
```

`nodeCountLimit` caps the GPU nodes the replicas use between them. `autoUpgrade` moves the replicas onto each new vLLM
base image KAITO ships, optionally only in a maintenance window:

```yaml
        autoUpgrade:
          strategy: Surge
          schedule: "0 2 * * 6"
          duration: 4h
```

There is no single Service in front of the replicas. Upstream's answer to that is the
[Gateway API Inference Extension](https://kaito-project.github.io/kaito/docs/gateway-api-inference-extension), which
routes requests across them by load. Its feature gate, `gatewayAPIInferenceExtension`, also installs Flux's source and
helm controllers from KAITO's chart, which clash with the fluxcd addon or any Flux already running.

## Fine-tune, then serve the result

`kaito/v1alpha1/tuning` trains a LoRA or QLoRA adapter for a preset model from your data, and pushes it to an image:

```yaml
    - name: support-tone
      type: kaito/v1alpha1/tuning
      properties:
        model: phi-3-mini-128k-instruct
        instanceType: Standard_NC24ads_A100_v4
        input:
          urls:
            - https://example.com/datasets/support.parquet
        output:
          image:
            name: registry.example.com/adapters/support-tone:0.1.0
            pushSecret: registry-push
```

`pushSecret` is a `docker-registry` Secret that can push to that repository. The data can also come from an image or a
PersistentVolumeClaim, and the adapter can go to a claim instead. The component is healthy once the job finishes, so a
workflow can wait on it. Then serve the adapter on the model with the `kaito/v1alpha1/adapter` trait:

```yaml
    - name: phi3-mini
      type: kaito/v1alpha1/model
      properties:
        model: phi-3-mini-128k-instruct
      traits:
        - type: kaito/v1alpha1/adapter
          properties:
            adapters:
              - name: support-tone
                image: registry.example.com/adapters/support-tone:0.1.0
```

The trait works on a `kaito/v1alpha1/model` or a `kaito/v1alpha1/model-set` given by `model`. An adapter's `strength`, how strongly it
applies, needs the model served with `runtime: transformers`: vLLM, the default, refuses it, and so does the trait. Adapters need a preset: a model given by
`image` is refused, as is a tuning job.

## Reading the status

`vela status` shows KAITO's own messages, from the first condition that is holding the model up, in KAITO's order:
nodes, then the model, then serving it.

| Message | Means | Do |
| --- | --- | --- |
| `Waiting for KAITO` | KAITO hasn't reported yet | Check the controller is running in `kaito-workspace` |
| `NodeClaimReady: ...` | The GPU node isn't provisioned yet | Wait, or read Karpenter's events |
| `InferenceReady: Inference workload is not ready (last reconcile error: no ready GPU nodes present for BYO node selection; ...)` | With your own nodes, nothing matches | Add a GPU node, or give a `nodeSelector` |
| `InferenceReady: Inference workload is not ready` | The weights are downloading or the pods are starting | Wait; `kubectl logs -n <namespace> <name>-0` |
| `BenchmarkCompleted: ...` | Serving, and KAITO's startup benchmark is running | Wait, or set `benchmark: false` |
| `Serving <model> at http://...` | Healthy | |

The details show the `endpoint`, KAITO's `state`, the `nodes` the model runs on, the context length it serves
(`maxModelLen`) and, once the benchmark has run, its `throughput`. A model set shows how many of its replicas serve, and
a tuning job `Tuning <model> with qlora: running`, then `Tuned: pushed to <image>`.

`kubectl get workspace -n <namespace>` shows the same conditions as columns.

## Costs and clean-up

GPU nodes cost money while they run. Deleting a component deletes its Workspace, and KAITO releases the nodes it
provisioned for it. A tuning job keeps its Workspace, and its node, until you delete the component, so delete it once the
adapter is pushed.

Disabling the addon with the default `vela` installer or with `installWith=flux` keeps KAITO's CRDs, and so every
Workspace and InferenceSet and the nodes behind them, unless `keepCRDs=false`: on Flux the HelmRelease marks each CRD
`helm.sh/resource-policy: keep`, which Helm's uninstall leaves. With `keepCRDs=false`, Helm deletes KAITO's own CRDs, every
model with them, and the GPU nodes KAITO provisioned. With `installWith=argo`, Argo CD leaves the CRDs, and KAITO's
two `validation.*.kaito.sh` webhook configurations, in place; delete them by hand when removing KAITO for good, since
the webhooks refuse every Workspace while no controller answers them.

## Uninstall

Delete the Applications that use the definitions first, then:

```shell
vela addon disable kaito
```

## Limitations

- **Karpenter is yours to install.** `nodeProvisioner=karpenter` needs Karpenter running first, and enabling the addon
  doesn't check for it: with Karpenter missing, the KAITO controller fails to start. `installWith=flux` and `argo` are
  different: they make the addon depend on the fluxcd addon 4.0.0 or later and the argocd addon 1.0.0 or later (both in
  the experimental registry for now), which `vela addon enable` installs first if they are missing.
- **The CRDs in the chart's `crds/` folder are installed once and never upgraded**: InferencePool, InferenceObjective,
  Karpenter's NodeClaim and node feature discovery's. KAITO's own CRDs are upgraded with the chart. If Karpenter is
  already installed, it owns `nodeclaims.karpenter.sh`.
- **With `installWith=argo`, Argo CD shows the chart OutOfSync for good.** KAITO's controller writes its own webhook
  certificate into the `workspace-webhook-cert` Secret and the two `validation.*.kaito.sh` webhook configurations, so
  they never match the chart. It is Healthy and the webhooks work; the drift is only in what Argo CD reports.
- **A model's definition can't see how the addon was enabled.** `capacityType` and `nodeClass` only mean something with
  Karpenter, and `instanceType` is required with auto-provisioning; KAITO's own webhook says so when the Application is
  deployed, rather than KubeVela when it is written.
- **VelaUX cannot add these definitions to an application yet.** It lists them by their installed names, such as
  `kaito-v1alpha1-model`, and writes that name as the type, which KubeVela refuses for a crate's definition. Write the
  Application in YAML, with the full `kaito/v1alpha1/model` type, until VelaUX knows crates.
