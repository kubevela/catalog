---
title: KServe
---

The KServe addon installs [KServe](https://kserve.github.io/website/), which serves machine learning models on
Kubernetes behind a standard inference API: a scikit-learn or XGBoost model from a bucket, a PyTorch or ONNX model on
Triton, or a Hugging Face model with an OpenAI-compatible endpoint. A model is one component,
[`kserve/v1alpha1/inference-service`](#serve-your-first-model), naming its format and where it is stored; KServe picks the
model server, runs it, and scales it. With `llm=true` the addon adds KServe's LLMInferenceService controller, built on
[llm-d](https://llm-d.ai), for [large language models](#large-language-models-with-llm-d). Each definition has its own
reference page, linked from the [addon's overview](/addons/catalog/kserve/).

The definitions are the `v1alpha1` API line of the `kserve` crate, so an Application names each one in full, as
`kserve/v1alpha1/inference-service`, which stays on that line when a later one ships beside it. A bare
`inference-service` is refused, naming the full type to use; the installed definition is
`kserve-v1alpha1-inference-service`. See [Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how
a crate's definitions are named.

:::info
Version 1.0.0 of the addon installs KServe `v0.21.0` and needs KubeVela 1.12 or later and
Kubernetes 1.33 or later. Coming from the `model-serving` addon, which runs Seldon Core? See
[Moving from model-serving](#moving-from-model-serving).
:::

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kserve
```

This installs KServe into the `kserve` namespace, on every cluster KubeVela manages, in three Helm releases from
`oci://ghcr.io/kserve/charts`, as KServe's own install guide does:

1. `kserve-crd`, the CRDs;
2. `kserve-resources`, the controller and its webhooks;
3. `kserve-runtime-configs`, the serving runtimes, once the controller is available, since they go through its
   webhooks.

The defaults run models in **Standard** mode, a Deployment, a Service and a HorizontalPodAutoscaler per model, reachable
inside the cluster only. Standard mode needs nothing but cert-manager 3.0.0 or later, which the addon enables first
as a dependency, on the same clusters. KServe brings its own self-signed issuer for its webhooks, so cert-manager needs no setup.

Check it is running:

```shell
vela status addon-kserve -n vela-system
```

The namespace is fixed: KServe's CRDs name `kserve` in their webhook and certificate settings.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/kserve/parameters) page.

A parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no
parameter, the hidden `values` parameter is a free-form override of a chart's values, applied over what the parameters
set. The addon installs several charts, so `values` is keyed by chart name:

```shell
vela addon enable kserve values.kserve-resources.kserve.storage.storageSpecSecretName=my-storage-config
```

The `vela` CLI reads a value starting with `{` as a struct, so a Go template such as `domainTemplate` can't be set
this way, and quoting it sends the quotes too, which breaks the chart's JSON config and stops the controller starting.

The values each chart takes are in its `values.yaml` for the pinned version:
[kserve-resources](https://github.com/kserve/kserve/blob/v0.21.0/charts/kserve-resources/values.yaml),
[kserve-runtime-configs](https://github.com/kserve/kserve/blob/v0.21.0/charts/kserve-runtime-configs/values.yaml) and,
with `llm=true`,
[kserve-llmisvc-resources](https://github.com/kserve/kserve/blob/v0.21.0/charts/kserve-llmisvc-resources/values.yaml).
Nothing checks them, so use it at your own risk. `releaseName` is refused: each chart keeps its own release.

### Installing with Flux or Argo CD

By default the charts install with KubeVela's built-in
[`helmchart`](/docs/next/end-user/components/references#helmchart) component. If your platform runs its charts through
Flux or Argo CD, the addon can hand KServe to them instead:

| `installWith` | The addon creates | CRDs | Needs |
| --- | --- | --- | --- |
| `vela` (default) | A Helm release per chart, through `helmchart` | Minimal (`kserve-crd-minimal`) | Nothing else |
| `flux` | A `HelmRepository` (OCI) and a `HelmRelease` per chart in `vela-system`, each waiting for the one before | Full (`kserve-crd`) | The fluxcd addon 4.0.0 or later (Flux 2.3 or later) |
| `argo` | An Argo CD `Application` per chart in `argocd`, retrying until the charts before it have applied | Full (`kserve-crd`) | The argocd addon 1.0.0 or later (Argo CD 3.1 or later) |
| `chartInstall=false` | No chart: the definitions only, beside a KServe you install yourself | Yours | KServe `v0.21.0` or later |

Choosing `flux` makes the addon depend on the fluxcd addon 4.0.0 or later, and `argo` on the argocd addon 1.0.0 or later
(both in the experimental registry for now), which `vela addon enable` installs first if they are missing. An older one
already enabled is refused: upgrade it first.

```shell
vela addon enable kserve installWith=flux
```

**Why the `vela` installer takes the minimal CRDs.** KServe's full `InferenceService` CRD is 660 KB, and the `vela`
installer rewrites every CRD a chart applies on each reconcile, which it does with a replace because a
patch would record a last-applied annotation over the API server's 256 KiB limit
([kubevela#7782](https://github.com/kubevela/kubevela/issues/7782)). The minimal chart has the same kinds and
printer columns without the OpenAPI schema, so the API server takes a model's fields unchecked: the addon's definitions
still type what they render, and KServe's webhook refuses a model it can't read. Flux and Argo CD apply the full CRDs with
Helm and with server-side apply, and leave them alone until they change. The release is named `kserve-crd` either way,
so switching installer later adopts it.

The addon does not depend on Flux or Argo CD unless you choose them, so install the one you pick first.

### Already running KServe

If you installed KServe with `helm install` as KServe's guide does, the default releases (`kserve-crd`,
`kserve-resources`, `kserve-runtime-configs` in `kserve`) are adopted in place, with no restart. An install from
before KServe 0.17, one `kserve` release, needs KServe's own migration to the split charts first. To keep your own
install and take only the definitions:

```shell
vela addon enable kserve chartInstall=false
```

## Serve your first model

A scikit-learn model of the iris data set, from KServe's public examples bucket:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: iris
  namespace: ml-demo
spec:
  components:
    - name: sklearn-iris
      type: kserve/v1alpha1/inference-service
      properties:
        modelFormat: sklearn
        storageUri: gs://kfserving-examples/models/sklearn/1.0/model
        resources:
          requests: {cpu: 100m, memory: 512Mi}
          limits: {cpu: "1", memory: 1Gi}
```

KServe picks the `kserve-sklearnserver` runtime for the format, downloads the model into the pod, and serves it. Once
`vela status iris -n ml-demo` shows the component healthy, send it two flowers:

```shell
kubectl port-forward -n ml-demo svc/sklearn-iris-predictor 8080:80 &
curl -s localhost:8080/v1/models/sklearn-iris:predict \
  -H 'Content-Type: application/json' \
  -d '{"instances": [[6.8, 2.8, 4.8, 1.4], [6.0, 3.4, 4.5, 1.6]]}'
```

```json
{"predictions": [1, 1]}
```

The component's status says how the model is doing: `Ready`, or the first part that isn't (`PredictorReady: ...`), or
`Model failed to load: <reason>: <message>` when the model server can't load what `storageUri` points at, which is
the line you need from a wrong path. Its details carry the model's `url` and in-cluster `address`, the runtime KServe
chose, the deployment mode and the model's load state.

## Generative models

KServe's Hugging Face runtime serves a model straight from the Hugging Face Hub, with an OpenAI-compatible API. A small
one runs on CPU:

```yaml
    - name: qwen
      type: kserve/v1alpha1/inference-service
      properties:
        modelFormat: huggingface
        storageUri: hf://Qwen/Qwen2.5-0.5B-Instruct
        args: ["--model_name=qwen"]
        resources:
          requests: {cpu: "1", memory: 4Gi}
          limits: {cpu: "2", memory: 6Gi}
```

```shell
kubectl port-forward -n ml-demo svc/qwen-predictor 8080:80 &
curl -s localhost:8080/openai/v1/chat/completions -H 'Content-Type: application/json' \
  -d '{"model": "qwen", "messages": [{"role": "user", "content": "What is KubeVela?"}]}'
```

A gated model needs a Hugging Face token. Give it by reference, never in the Application:

```yaml
        env:
          - name: HF_TOKEN
            secretRef: {name: hf-token, key: token}
```

For a GPU, add the `kserve/v1alpha1/accelerator` trait: it sets the device as a request and limit on the model's container,
and the node selector and tolerations of the nodes that have one.

```yaml
      traits:
        - type: kserve/v1alpha1/accelerator
          properties:
            count: 1                       # nvidia.com/gpu by default; amd.com/gpu, a MIG profile, ...
            tolerations:
              - {key: nvidia.com/gpu, operator: Exists, effect: NoSchedule}
```

## Exposing models

By default a model is reachable inside the cluster only, at `<name>-predictor.<namespace>`. To reach models from
outside, set `ingress`:

| `ingress` | KServe makes, per model | Set too |
| --- | --- | --- |
| `none` (default) | Nothing beyond the Service | |
| `ingress` | A Kubernetes Ingress | `ingressClassName`, such as `traefik` or `nginx`; the class's controller must be running |
| `gateway` | A Gateway API HTTPRoute | `gateway`, as `namespace/name`; the Gateway API CRDs, an implementation and the Gateway must exist |

Each model's host is `<name>-<namespace>.<domain>`, with `domain` defaulting to `example.com`. On k3d, Traefik and
sslip.io make that work with no DNS:

```shell
vela addon upgrade kserve ingress=ingress ingressClassName=traefik domain=127.0.0.1.sslip.io
curl -s http://sklearn-iris-ml-demo.127.0.0.1.sslip.io/v1/models/sklearn-iris:predict -d @iris.json
```

`urlScheme` sets the scheme a model reports in its `url`; TLS itself is your Ingress's or Gateway's.

## Model storage and credentials

`storageUri` takes `gs://`, `s3://`, `hf://`, `pvc://<claim>/<path>`, `oci://` (a model packaged as an image, mounted
without a download), `http(s)://`, `hdfs://` and `webhdfs://`.

KServe hands a model its storage credentials through the service account it runs as. For S3, put the keys in a Secret,
attach it to a ServiceAccount, and name that account in `serviceAccountName`:

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: models-s3
  namespace: ml-demo
  annotations:
    serving.kserve.io/s3-endpoint: minio.minio.svc:9000
    serving.kserve.io/s3-usehttps: "0"
stringData:
  AWS_ACCESS_KEY_ID: ...
  AWS_SECRET_ACCESS_KEY: ...
---
apiVersion: v1
kind: ServiceAccount
metadata:
  name: models-s3
  namespace: ml-demo
secrets:
  - name: models-s3
```

For an S3-compatible store every model uses, such as a MinIO beside the cluster, set the endpoint once on the addon
with the `s3` parameter instead of annotating each Secret.

## Scaling and stopping

`replicas` fixes a model's replica count. For a range, use the `kserve/v1alpha1/autoscaling` trait, which takes over from
`replicas`:

```yaml
      traits:
        - type: kserve/v1alpha1/autoscaling
          properties: {minReplicas: 1, maxReplicas: 3, metric: cpu, target: 70}
```

What a model can scale on depends on its mode. Standard mode scales on `cpu` or `memory` with a
HorizontalPodAutoscaler, never below one replica. Knative mode scales on `concurrency` or `rps`, and down to zero
when `minReplicas` is 0. The trait can't see which mode the addon runs, so a metric the mode can't use isn't refused:
KServe reports it in the model's status.

`stop: true` takes a model's pods away and keeps the InferenceService, so it comes back as it was with `stop: false`.
A stopped model counts as healthy, with the message `Stopped`.

## Serving runtimes

With `runtimes=true`, the default, the addon installs KServe's ClusterServingRuntimes: scikit-learn, XGBoost,
LightGBM, PMML, Paddle, AutoGluon, TensorFlow Serving, TorchServe, Triton, MLServer (MLflow), Hugging Face and vLLM. A
model names its format and KServe picks the runtime; `runtime` names one outright.

A platform team can offer a runtime of its own, such as an approved image from an internal registry, with the
`kserve/v1alpha1/serving-runtime` component. `scope: namespace`, the default, makes a ServingRuntime for models in the
Application's namespace; `scope: cluster` a ClusterServingRuntime for every namespace:

```yaml
    - name: approved-sklearn
      type: kserve/v1alpha1/serving-runtime
      properties:
        scope: cluster
        image: registry.example.com/kserve/sklearnserver:v0.21.0
        formats: [{name: sklearn, version: "1", priority: 2}]
        protocols: [v1, v2]
        args: ["--model_name={{.Name}}", "--model_dir=/mnt/models", "--http_port=8080"]
```

A runtime has no status of its own in KServe, so its component has no health: its message says what it serves, such
as `Serves sklearn 1 over v1, v2`, or `Disabled`.

## Large language models with llm-d

`llm=true` adds two more charts, `kserve-llmisvc-crd` and `kserve-llmisvc-resources` (the LLMInferenceService
controller), the llm-d presets in `kserve-runtime-configs`, and the `kserve/v1alpha1/llm-inference-service` component. Where an
InferenceService runs one model server, an LLMInferenceService runs vLLM behind llm-d's inference scheduler, which
routes each request by prefix cache and load, with prefill and decode on separate pods if you ask for it, and an
OpenAI-compatible endpoint on a Gateway API gateway.

It needs, already running:

- the Gateway API CRDs, and an implementation of them, such as Envoy Gateway, with a Gateway for models to attach to
  (the addon's `gateway` parameter, or a component's `gatewayRef`). By default (`gatewayAPI=envoy-gateway`) the addon
  depends on the envoy-gateway addon 1.0.0 or later, which `vela addon enable` installs first; with `gatewayAPI=existing`
  it uses the implementation the cluster already runs. The Gateway is yours to create either way;
- `installWith=flux` or `installWith=argo`, for now (see [Limitations](#limitations)).

The chart brings the Gateway API Inference Extension CRDs (InferencePool) with it. LeaderWorkerSet is needed only
for models spread over several nodes.

```shell
vela addon enable kserve installWith=flux llm=true ingress=gateway gateway=envoy-gateway-system/kserve
```

```yaml
    - name: qwen
      type: kserve/v1alpha1/llm-inference-service
      properties:
        model:
          uri: hf://Qwen/Qwen2.5-0.5B-Instruct
          name: qwen
      traits:
        - type: kserve/v1alpha1/accelerator
          properties: {count: 1}
```

The component is healthy once KServe reports it `Ready`; until then its message names the first part that isn't, such
as `RouterReady: <reason>: <message>`. Its details carry the URL and the presets KServe applied. The
LLMInferenceService API (`v1alpha2`) is alpha upstream and can change between KServe minors.

## Knative mode

`deploymentMode=Knative` makes Knative the default for models (and a model can pick either mode with its own
`deploymentMode`). Knative mode scales to zero and keeps a revision per change, and needs Knative Serving and Istio, or
Kourier, running first. There is no catalog addon for them yet, so install them by hand, following KServe's
[Knative installation guide](https://kserve.github.io/website/docs/admin-guide/serverless).

## Chart version

Every chart moves together, at `version`. The default is exact. A range takes the newest chart in it each time the
addon's Application reconciles, so KServe upgrades in place when a new chart is published:

```shell
vela addon enable kserve installWith=flux 'version=~v0.21.0'
```

KServe is still 0.x, where any minor can break, so the version is exact or a range within one 0.x minor, such as
`~v0.21.0`. `0.21.x`, `^v0.21.1` and `>=v0.21.0 <v0.22.0` are taken too; `>=v0.21.0 <v0.23.0`, `>=v0.21.0 <v1` and a
range with no upper bound are refused. The charts are in an OCI repository, from which the `vela` installer pulls by
exact version only, so a range needs `installWith=flux` or `argo`. Versions before `v0.21.0` are refused.

## CRDs and disabling

```shell
vela addon disable kserve
```

Disabling removes the controllers and runtimes, and with `keepCRDs=true`, the default, keeps KServe's CRDs and so every
InferenceService and LLMInferenceService in them. Each installer keeps them its own way:

| Installer | How the CRDs stay |
| --- | --- |
| `vela` | A garbage-collect rule leaves every CustomResourceDefinition the addon's charts applied |
| `flux` | Every HelmRelease marks each CRD it renders `helm.sh/resource-policy: keep`, which Helm leaves at uninstall |
| `argo` | The CRD charts' Applications have no `resources-finalizer`, so deleting them leaves what they applied |

With `keepCRDs=false` the CRDs go with the addon, and every model with them.

Either way, the `kserve` namespace stays, with the webhook certificates cert-manager issued for it
(`kserve-webhook-server-cert` and `llmisvc-webhook-server-cert`): cert-manager leaves the Secrets it makes. Delete the
namespace once you're done with KServe, on each cluster it ran on.

KubeVela refuses to disable an addon while an Application uses its definitions. Delete those Applications first, or
disable with `--force`, which leaves them and their models: with the CRDs kept, the models go on serving, though
nothing updates them until the addon is back.

## Moving from model-serving

The `model-serving` addon runs Seldon Core v1 with Ambassador. It doesn't install on any Kubernetes a KubeVela 1.12 hub
runs on, and Seldon's `SeldonDeployment` has no KServe equivalent to upgrade into, so there is no upgrade path: KServe
is a new addon, and the two can run side by side while you move, since their CRDs differ.

A `model-serving` component:

```yaml
    - name: iris
      type: model-serving
      properties:
        predictors:
          - name: default
            graph:
              name: classifier
              implementation: sklearn
              modelUri: s3://models/iris
```

becomes:

```yaml
    - name: iris
      type: kserve/v1alpha1/inference-service
      properties:
        modelFormat: sklearn
        storageUri: s3://models/iris
```

A Seldon inference graph of several steps has no one-component equivalent; KServe's InferenceGraph is planned for a
later version of the addon.

## Limitations

- **LLM serving needs `installWith=flux` or `argo`.** With `llm=true` the `vela` installer has five charts, and
  KubeVela's admission check renders every one of them, past its 10 second timeout. Past that, the installer rewrites
  each CRD on every reconcile, and the LLMInferenceService CRDs are 880 KB each, with a conversion webhook whose CA
  bundle cert-manager injects: each rewrite empties it until cert-manager puts it back. So `llm=true` with
  `installWith=vela` is refused.
- **Prerequisites for a mode aren't checked.** The Gateway for `llm=true`, the Gateway API and its implementation for
  `ingress=gateway`, and Knative and Istio for `deploymentMode=Knative`, are yours to install first.
  Without them, enabling works but models never become ready, and their status says why.
- **Nothing keeps the Inference Extension CRDs on Argo CD.** `kserve-llmisvc-resources` ships them beside the
  controller, not in a CRD chart, so its Application keeps its `resources-finalizer`. Argo CD 3.1 and 3.6 left other
  addons' CRDs in place on uninstall, since it recorded no tracking id on them, but that is not checked for KServe:
  back up the InferencePools KServe made before disabling. Flux keeps them, as it keeps every CRD a HelmRelease renders.
- **Argo CD and the storage container CRD.** Both CRD charts carry the ClusterStorageContainer CRD, and leave it to
  whichever release has it, by asking the cluster. Argo CD renders without the cluster, so with `llm=true` both of its
  CRD Applications claim that CRD and Argo CD reports it as shared.
- **Image pull secrets don't reach the InferenceGraph router.** KServe `v0.21.0`'s chart writes the router's list
  into its JSON config as Go text, so the addon sets `imagePullSecrets` on the controllers only. InferenceGraph has no
  component in this version of the addon.
- **VelaUX cannot add these definitions to an application yet.** It lists them by their installed names, such as
  `kserve-v1alpha1-inference-service`, and writes that name as the type, which KubeVela refuses for a crate's
  definition. Write the Application in YAML, with the full `kserve/v1alpha1/inference-service` type, until VelaUX
  knows crates.

## Upgrading

This is the addon's first version, so there is nothing to upgrade from. Later versions that pin a new KServe add a
check here, refusing a downgrade below the version you run.
