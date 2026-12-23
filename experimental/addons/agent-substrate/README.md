# agent-substrate

Installs [Agent Substrate](https://github.com/agent-substrate/substrate), a Kubernetes-native runtime that runs many stateful AI agents ("actors") on a pool of shared workers. Everything is declarative: there is no installer step to run.

This is an experimental addon. It needs KubeVela v1.12.0-alpha.1 or later, and Kubernetes 1.35 or later with the `ClusterTrustBundle`, `ClusterTrustBundleProjection` and `PodCertificateRequest` feature gates, and `certificates.k8s.io/v1beta1` enabled before 1.37 (1.37 serves these APIs as `certificates.k8s.io/v1`; see Limitations).

## What it installs

In dependency order:

1. Namespaces `ate-system` and `podcertificate-controller-system`.
2. A bootstrap Job that creates the certificate authorities and signing keys. It only creates Secrets that are missing, so reruns and upgrades keep the existing keys.
3. The `substrate-crds`, `substrate-podcert` and `substrate-atelet` Helm charts from `oci://ghcr.io/kagent-dev/substrate/helm`.
4. A shared PostgreSQL in `ate-system` (certificate authentication, 500Mi volume) with Substrate's roles and schema.
5. The `substrate` Helm chart, once atelet is running and the database setup Job has completed.
6. A NetworkPolicy that lets the API server, and namespaces labelled `ate.dev/database-access=true`, reach the database.
7. The `workerpool` component definition (see below).

## Enable

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable experimental/agent-substrate
```

### On kind

[`kind/create-cluster.sh`](kind/create-cluster.sh) makes a local cluster that runs this addon and kagent from this checkout. It creates a kind cluster named `substrate` (Kubernetes 1.37, IPv4 only, proxy ARP on the nodes for gVisor networking, and CoreDNS answering AAAA queries empty so a slow IPv6 resolver cannot time out vela-core's webhook), installs KubeVela core 1.12.0 with Helm, then enables `agent-substrate` and `kagent` from their directories, and loads the sample agents. It needs docker, kind and kubectl, plus helm and a vela 1.12.0 CLI (`VELA_BIN`) unless you pass `--cluster-only`.

```shell
experimental/addons/agent-substrate/kind/create-cluster.sh            # cluster, KubeVela, both addons, sample agents
experimental/addons/agent-substrate/kind/create-cluster.sh --cluster-only
experimental/addons/agent-substrate/kind/load-samples.sh              # the sample agents again, on the running cluster
experimental/addons/agent-substrate/kind/delete-cluster.sh
```

The sample agents are the ones in `examples/kagent`. They need `ANTHROPIC_API_KEY`, from the environment or from a `.env` file at the catalog root (gitignored); without it they are skipped and the cluster still comes up. The key is stored in Secret `kagent/kagent-anthropic`. A sample with its own `deploy.sh` pushes its skill images to `SKILLS_REGISTRY` and `SKILLS_REPOSITORY`, or, when they are not set, to a registry `load-samples.sh` runs in the cluster (`kind/skills-registry.yaml`: no TLS, no credentials, local use only).

It refuses to touch an existing cluster with the same name unless you pass `--recreate`. `--zscaler` mounts a proxy CA into the nodes. It writes `substrate.kubeconfig`, and `substrate.container.kubeconfig` for a dev container that reaches the host through `host.docker.internal`. `kind/test-create-cluster.sh` and `kind/test-load-samples.sh` check the scripts against stubbed tools. On 2026-12-22 the full run took 10 minutes on Rancher Desktop (4 CPU, 8 GB), with both addons enabled on the first try.

## Parameters

| Name | Default | Description |
| --- | --- | --- |
| `chartRepo` | `oci://ghcr.io/kagent-dev/substrate/helm` | Chart repository |
| `chartVersion` | `1.1.0` | Version of the four charts |
| `bootstrapOwners` | kagent controller, `ate-client` | Principals that own the install |
| `ingressAllowedSPIFFEIDs` | kagent controller | Identities allowed to send traffic to actors |
| `credentialNamespaces` | `kagent` | Namespaces the credential provider may read Secrets from |
| `databaseClients` | kagent controller | Database clients, as `namespace/serviceAccount=databaseUser`. The database admits only `kagent_owner_user` and `kagent_readwrite_user` |
| `imageCredentialProviderBinDir`, `imageCredentialProviderConfig` | empty | Host paths of the node's kubelet image credential provider. Set both so atelet can pull actor and skill images from a private registry |
| `opensslImage`, `kubectlImage` | pinned by digest | Images for the bootstrap and database Jobs. The kubectl default is 1.36, within the version skew of Kubernetes 1.35 to 1.37 |

## Private registries

atelet pulls actor and skill images itself, with no registry credentials by default. An
image in a private registry then fails with `could not pull image`, and the kagent Agent
that uses it stays at `ActorTemplateRetrying`. Point atelet at the node's kubelet
credential provider to fix it. On EKS with Amazon Linux 2023 nodes:

```bash
vela addon enable experimental/agent-substrate \
  imageCredentialProviderBinDir=/etc/eks/image-credential-provider \
  imageCredentialProviderConfig=/etc/eks/image-credential-provider/config.json
```

The node role still needs pull access to the repository. Leave both empty on nodes
without a provider, such as Kind: atelet mounts the paths from the host and will not start
if they are missing.

## The workerpool component

The addon installs one component definition, `workerpool`. It writes one `ate.dev/v1` WorkerPool, with parameters checked against the substrate 1.1.0 CRD. Agents can only use a pool in their own namespace, so every namespace with agents needs one.

| Parameter | Default | Becomes |
| --- | --- | --- |
| `replicas` | `1` | `spec.replicas` |
| `sandboxClass` | `gvisor` (or `microvm`) | the one `spec.sandboxClasses` entry; cannot change after creation |
| `sandboxConfig` | unset: the class's default SandboxConfig | `configRef.name` |
| `workerImage` | `ghcr.io/kagent-dev/substrate/ateworker-<sandboxClass>:v1.1.0` | `spec.workerImage`. Set it when `chartVersion` is not `1.1.0` |
| `podLabels`, `podAnnotations`, `resources`, `nodeSelector`, `tolerations`, `nodeAffinity`, `priorityClassName` | unset | `spec.template` |
| `serviceAccount` | unset: Substrate creates and uses `ateworker` | `spec.template.serviceAccountName` (must exist) |

`vela dry-run` refuses a pool name over 63 characters, a `workerImage` built for the other sandbox class (`ateworker-microvm` with `gvisor`), and pod label or annotation keys in `ate.dev`. The pool is healthy once its sandbox class resolved to a SandboxConfig (condition `Resolved`) and `readyReplicas` reached `replicas`; the status message says which.

`podLabels` go on the worker pods. The WorkerPool's own labels (`metadata.labels`, set with a trait) are the ones Substrate copies to the registered workers, and the ones schedulers select by. For kagent, the kagent addon's `kagent-worker` trait sets them.

### Tests

```shell
uv run --no-project --with pyyaml python3 tests/run_tests.py [filter]
```

Render cases in `tests/render/` go through `vela dry-run --offline`; health cases in `tests/health/` evaluate the health policy with `cue`. The runner is [`hack/addons/definition-tests/definition_tests.py`](../../../hack/addons/definition-tests/definition_tests.py). They prove the template and its checks; the CRD's admission rules and the controller are not exercised.

Checked on a cluster on 2026-12-07 (EKS, Kubernetes 1.37, KubeVela 1.12.0-alpha.3): the addon reached `running` with every `ate-system` pod up, and a `workerpool` component with the kagent addon's `kagent-worker` trait became Resolved and Ready, with health message `1/1 workers ready`.

Checked again on 2026-12-22 on kind (Kubernetes 1.37.0, KubeVela 1.12.0), after an upgrade from Substrate 1.0.0 to 1.1.0: the addon reached `running` with every `ate-system` pod up. The Substrate CRDs did not change between the two versions. The rendered WorkerPools of every passing render case were accepted by `kubectl apply --dry-run=server`.

## Disabling deletes the data

`vela addon disable agent-substrate` removes the namespaces this addon created. That deletes the database (actor state and anything kagent stored), the snapshot store, and the generated keys. Enabling again creates new keys. Back up the database first if you need it.

## Limitations

- The certificate authorities expire after 365 days and nothing rotates them.
- From Kubernetes 1.37 the API server serves the pod certificate and trust bundle APIs only as `certificates.k8s.io/v1`, which kubelets before 1.37 cannot read. Every node needs a 1.37 kubelet, or the pods stay in `Init` with `ClusterTrustBundle projection is not supported in static kubelet mode`.
- vela-core's Application webhook downloads each chart within its 10-second timeout. On a fresh vela-core the first `vela addon enable` can fail with `context deadline exceeded` until the charts are cached; run it again.
- The snapshot store keys are generated once by the bootstrap Job and kept on reruns.
- Do not upgrade a 0.1.0 install in place. 0.2.0 turns the database from a Deployment into a StatefulSet on the same volume, so the old and new pods would both claim it, and 0.1.0 keeps its `rustfsadmin` keys. Disable both addons and enable them again (this deletes the data).
- The database setup runs `kubectl exec` from a Job. Its Role only allows that on the database pod, `kagent-postgresql-0`.
- The Jobs are plain `k8s-objects`. From KubeVela v1.12.0-alpha.4, `kstatus` keeps each Job's component unhealthy until the Job completes, so later steps wait for it. Earlier versions ignore `kstatus`: later steps start once the Job exists, and their pods retry until the Secrets, roles and schema are there.
