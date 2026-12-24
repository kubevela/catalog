---
title: kro
---

The kro addon installs [kro](https://kro.run), the Kube Resource Orchestrator, a Kubernetes SIGs project. A
ResourceGraphDefinition (RGD) declares a new Kubernetes API: a schema for its spec and status, and the resources that
make up one instance of it, joined by CEL expressions. kro writes a CRD for the API, and for each instance it creates
those resources in the order their references give, keeps them in step, and reports back on the instance's status.

Platform teams use it to publish APIs such as a `WebApp` or a `Database` without writing a controller; application teams
then create instances of them. kro overlaps KubeVela's own definitions, so the addon suits teams that already write
their APIs in kro, or that use APIs someone else wrote in it.

The addon's definitions are the `v1alpha1` API line of the `kro` crate, so an Application names each one in full, as
`kro/v1alpha1/rgd`; the installed definition is `kro-v1alpha1-rgd`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/kro/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kro
```

This installs kro `0.10.0`, from the project's chart in its OCI registry, `oci://registry.k8s.io/kro/charts`, into
`kro-system`, on every cluster, or the ones `clusters` names. Check it is running:

```shell
vela status addon-kro -n vela-system
```

The addon needs KubeVela 1.12 or later, and kro's chart needs Kubernetes 1.35 or later, so the addon is refused on
an older cluster unless `chartInstall=false`, which installs the definitions alone, beside a kro you run another way.

`version` takes kro's version with or without the `v`: `0.10.0` and `v0.10.0` both install the chart tagged `0.10.0`,
since the chart's OCI tags have no `v` while kro's releases do. It is exact, at `0.10.0` or later within 0.10: the
CRDs come from that one release, and a later kro minor needs a later version of the addon.

### CRDs

kro's CRDs are ResourceGraphDefinition and Graph (`kro.run`) and the internal GraphRevision (`internal.kro.run`).
Before the chart, on each cluster, a Job of the addon's applies them server-side from the kro release that `version`
names, and every installer then installs the chart without CRDs of its own. So the CRDs upgrade with the addon, which
Helm never does for a chart's `crds/`: a new `version` is a new Job, which applies that release's CRDs before the chart
moves on. The Job runs again only when `version` (or `crdsURL`) changes. While it fails, the addon shows it as not
healthy and retries; its log says why:

```shell
kubectl -n vela-system get jobs | grep kro-crds
kubectl -n vela-system logs job/<that job>
```

kro publishes its CRDs only in its repository, so the Job downloads them from `raw.githubusercontent.com`, and each
cluster needs to reach it. Where it can't, put a mirror of the files behind `crdsURL`, laid out as
`<crdsURL>/v<version>/helm/crds/<file>`, for each of `internal.kro.run_graphrevisions.yaml`, `kro.run_graphs.yaml` and
`kro.run_resourcegraphdefinitions.yaml`. The Job runs `alpine/k8s` (kubectl and curl), pinned by digest, as a non-root
user with a ServiceAccount that may only read and write CustomResourceDefinitions.

### What disabling leaves

Disabling the addon never deletes kro's CRDs, whichever installer, nor the CRD each ResourceGraphDefinition made, so the
RGDs, their instances and the resources kro created for them all stay in place, with nothing reconciling them.

Every RGD and instance carries kro's finalizer, which only a running kro clears, so clear them out before you disable
the addon, on each cluster it runs on:

1. Delete the instances, and wait for them to go: kro deletes what each one made, in reverse order.
2. Delete the RGDs, and wait for them to go. Unless `deleteInstanceCRDs` is on, the CRD each one made stays: delete
   those too, such as `kubectl delete crd webapps.kro.run`.
3. Disable the addon, then delete kro's CRDs and its namespace:

   ```shell
   vela addon disable kro
   kubectl delete crd resourcegraphdefinitions.kro.run graphs.kro.run graphrevisions.internal.kro.run
   kubectl delete namespace kro-system
   ```

After the disable, deleting an RGD or instance hangs on that finalizer. Either enable the addon again and delete them
as above, or take the finalizer off each one, which leaves whatever kro made for it in place:

```shell
kubectl patch <kind> <name> -n <namespace> --type=merge -p '{"metadata":{"finalizers":null}}'
```

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later; `installWith=argo`
writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the experimental registry, and
the addon enables either dependency when it is missing; an older one already enabled is refused. The CRDs come from the
Job, as above, whichever installer.

```shell
vela addon enable kro installWith=flux
```

### What kro may manage

kro's controller creates whatever kinds your RGDs' resources name, so what it may touch is the main choice the addon
leaves you. `controllerAccess` sets it:

| `controllerAccess` | kro may manage | So |
| --- | --- | --- |
| `unrestricted` (the default, as kro's own chart) | every kind, cluster-wide | every RGD works as written |
| `aggregation` | kro's own APIs, plus whatever ClusterRoles labelled `rbac.kro.run/aggregate-to-controller: "true"` grant | each RGD needs such a ClusterRole for the kind it makes (`aggregationRole` on the `rgd` component makes it), and for each kind its resources create or read. Without the first the RGD never goes Active; without the others its instances fail on a permission error |

With `aggregation`, the `rgd` component makes the role for its own kind when you ask: set `aggregationRole: true` and
`schema.plural`. The role is a ClusterRole named `kro:controller:<plural>.<group>`, labelled for kro's aggregation, that
grants the kind and its `status`, and it goes when the component does. It needs `schema.plural` because kro names the
kind's resource with an English pluraliser the definition can't repeat (`PodInfo` becomes `podinfoes`), so the
component refuses the role without it. For an RGD that already exists without `schema.plural`, set it to the plural kro
already serves, which `kubectl api-resources --api-group=<group>` lists: a different one makes a new CRD.

```yaml
    - name: web-app
      type: kro/v1alpha1/rgd
      properties:
        aggregationRole: true
        schema:
          kind: WebApp
          plural: webapps
          ...
```

The kinds an RGD's resources use are still yours to grant. This ClusterRole lets kro manage the Deployments and
Services that `WebApp` instances in the example below get:

```yaml
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: kro-workloads
  labels:
    rbac.kro.run/aggregate-to-controller: "true"
rules:
  - apiGroups: ["apps"]
    resources: ["deployments"]
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
  - apiGroups: [""]
    resources: ["services"]
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
```

`deleteInstanceCRDs` lets kro delete the CRD an RGD made when the RGD is deleted. It is off by default, so deleting an
RGD leaves its CRD and instances. Either way, delete an RGD's instances before the RGD: kro stops serving the kind once
its RGD goes, so an instance left behind keeps its finalizer and can't be deleted, and with `deleteInstanceCRDs` on the
CRD stays `Terminating` with it. Creating the RGD again brings kro back to finish both.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/kro/parameters) page. A parameter
left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no parameter, the
hidden `values` parameter passes chart values as they are, as in kro's
[chart values for 0.10.0](https://github.com/kubernetes-sigs/kro/blob/v0.10.0/helm/values.yaml). They override what
the parameters set. Nothing checks them, so use it at your own risk.

`replicas` scales the controller, of which one leads at a time. `featureGates` switches kro's alpha features on by name;
`GraphKind`, for the Graph API, is one of them, and the addon has no definition for Graph yet.

Already running kro, from a `helm install`, your own Argo CD Application or a Flux HelmRelease? [Already running
kro?](/addons/catalog/kro/already-running) has what the addon does with it, what it refuses, and how to hand it over.

## A new API, and an instance of it

`kro/v1alpha1/rgd` writes an RGD. Its `schema` names the new kind and gives its spec and status in
kro's [SimpleSchema](https://kro.run/docs/concepts/rgd/schema), and `resources` lists what each instance gets, each a
`template` with CEL expressions in `${...}`. In VelaUX the schema's spec and status and each template are YAML editors.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: web-app-api
  namespace: platform
spec:
  components:
    - name: web-app
      type: kro/v1alpha1/rgd
      properties:
        schema:
          kind: WebApp
          spec:
            image: string | default=nginx:1.29
            replicas: integer | default=1 minimum=1
          status:
            availableReplicas: ${deployment.status.availableReplicas}
        resources:
          - id: deployment
            template:
              apiVersion: apps/v1
              kind: Deployment
              metadata:
                name: ${schema.metadata.name}
              spec:
                replicas: ${schema.spec.replicas}
                selector:
                  matchLabels:
                    app: ${schema.metadata.name}
                template:
                  metadata:
                    labels:
                      app: ${schema.metadata.name}
                  spec:
                    containers:
                      - name: web
                        image: ${schema.spec.image}
            readyWhen:
              - ${deployment.status.availableReplicas == deployment.spec.replicas}
          - id: service
            template:
              apiVersion: v1
              kind: Service
              metadata:
                name: ${schema.metadata.name}
              spec:
                selector:
                  app: ${schema.metadata.name}
                ports:
                  - port: 80
```

The RGD is cluster-wide, named after the component. The new kind, `WebApp`, is in the `kro.run` group at `v1alpha1`
unless `group` and `apiVersion` say otherwise; its kind, group, version and scope can't change once the RGD exists.
A resource can read an existing object instead of creating one, with `externalRef`, and `includeWhen` and `forEach`
make a resource optional or a collection. The RGD is healthy once kro has accepted the graph and serves the kind, and
its status names the API it made; when kro refuses the graph, the status says why.

`kro/v1alpha1/instance` creates an instance of any kind an RGD made, with its `spec` in the shape the RGD's schema
gives:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: web
spec:
  components:
    - name: shop
      type: kro/v1alpha1/instance
      properties:
        apiVersion: kro.run/v1alpha1
        kind: WebApp
        spec:
          image: nginx:1.29
          replicas: 2
```

kro then creates the Deployment and Service named `shop` in `web`. The instance is healthy once kro reports it `ACTIVE`
and its `Ready` condition is true; where an RGD's author writes conditions of their own and leaves `Ready` out, `ACTIVE`
alone is enough. Its status names the RGD it came from.

The kind must be one an RGD made. Every RGD's kind has a group, so an `apiVersion` without one, such as `v1`, is
refused. The definition can't tell a kro kind from any other with a group, so name one an RGD made: its health reads
kro's instance status, which no other kind has.

### An RGD and its instances in one Application

The examples above keep the RGD and its instances in separate Applications, which is the simplest way. Delete the
instances' Application first: kro stops serving a kind once its RGD goes, so an instance deleted after it keeps its
finalizer and never goes.

To keep them in one Application, have each instance depend on its RGD and add a `garbage-collect` policy with
`order: dependency`, so deleting the Application deletes the instances, and waits for them, before the RGD. Without
the policy KubeVela deletes both at once, and the Application stays deleting, with the instance and its resources left
behind, until the RGD is created again.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: settings
  namespace: platform
spec:
  components:
    - name: app-config
      type: kro/v1alpha1/rgd
      properties:
        schema:
          kind: AppConfig
          spec:
            greeting: string | default=hello
        resources:
          - id: cm
            template:
              apiVersion: v1
              kind: ConfigMap
              metadata:
                name: ${schema.metadata.name}-config
              data:
                greeting: ${schema.spec.greeting}
    - name: shop-config
      type: kro/v1alpha1/instance
      dependsOn: [app-config]
      properties:
        apiVersion: kro.run/v1alpha1
        kind: AppConfig
        spec:
          greeting: hello from the shop
  policies:
    - name: delete-instances-first
      type: garbage-collect
      properties:
        order: dependency
```
