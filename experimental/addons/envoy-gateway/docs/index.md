---
title: Envoy Gateway
---

The envoy-gateway addon installs [Envoy Gateway](https://gateway.envoyproxy.io), which runs Envoy as an implementation
of the Kubernetes [Gateway API](https://gateway-api.sigs.k8s.io): a Gateway names the ports traffic comes in on, and
HTTPRoutes send it on to Services by host name and path. Platform teams use it to give a cluster its way in;
application teams attach their components to a Gateway with a trait.

The addon's definitions are the `v1alpha1` API line of the `envoy-gateway` crate, so an Application names each one in
full, as `envoy-gateway/v1alpha1/gateway`; the installed definition is `envoy-gateway-v1alpha1-gateway`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/envoy-gateway/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable envoy-gateway
```

This installs Envoy Gateway `1.10.0`, from the project's `gateway-helm` chart in its OCI registry,
`oci://docker.io/envoyproxy`, into `envoy-gateway-system`, on every cluster, or the ones `clusters` names, and creates
the `envoy-gateway` GatewayClass (`gatewayClass` names it otherwise). Check it is running:

```shell
vela status addon-envoy-gateway -n vela-system
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.34 or later.

### CRDs

Envoy Gateway needs its own CRDs, such as EnvoyProxy and SecurityPolicy, and the Gateway API's (Gateway, HTTPRoute and
the rest, from the experimental channel). Before the chart, on each cluster, a Job of the addon's applies them
server-side from the Envoy Gateway release that `version` names, and every installer then installs the chart without
CRDs of its own:

| CRDs | From the release's | Applied |
| --- | --- | --- |
| Envoy Gateway's | `envoy-gateway-crds.yaml` | Always |
| The Gateway API's | `install.yaml`, its CRDs only | Where the cluster has none, or the ones there are the addon's (labelled `addons.oam.dev/gateway-api: envoy-gateway`). A cluster provider's, such as k3s's, are left as they are |

So the CRDs upgrade with the addon: a new `version` is a new Job, which applies that release's CRDs before the chart
moves on. The Job runs again only when `version` (or `crdsURL`) changes. While it fails, the addon shows it as not
healthy and retries; its log says why:

```shell
kubectl -n vela-system get jobs | grep envoy-gateway-crds
kubectl -n vela-system logs job/<that job>
```

The Job downloads from GitHub releases, so each cluster needs to reach `github.com` and its release storage. Where it
can't, put a mirror of the two files behind `crdsURL`, laid out as `<crdsURL>/v<version>/envoy-gateway-crds.yaml` and
`<crdsURL>/v<version>/install.yaml`. The Job runs `alpine/k8s` (kubectl, curl and yq), pinned by digest, as a
non-root user with a ServiceAccount that may only read and write CustomResourceDefinitions.

Disabling the addon never deletes the CRDs, whichever installer, so every Gateway and route stays in place, with no
proxies until a controller takes them again.

It also leaves what the chart makes through its Helm hooks, which Helm never tracks: the certgen ServiceAccount and
Role, the Secrets certgen made (`envoy`, `envoy-gateway`, `envoy-oidc-hmac` and `envoy-rate-limit`), the namespace, and
a cluster-wide MutatingWebhookConfiguration, `envoy-gateway-topology-injector.<namespace>`. The webhook fails open, so
it does no harm, but it points at a Service that's gone. Once nothing else of yours is in the namespace, clear them on
each cluster the addon ran on:

```shell
kubectl delete mutatingwebhookconfiguration envoy-gateway-topology-injector.envoy-gateway-system
kubectl delete namespace envoy-gateway-system
```

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later; `installWith=argo`
writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the experimental registry, and
the addon enables either dependency when it is missing; an older one already enabled is refused. The CRDs come from the
Job, as above, whichever installer.

```shell
vela addon enable envoy-gateway installWith=flux
```

`version` is exact on every installer, since the CRDs come from one release: a range is refused.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/envoy-gateway/parameters) page. A
parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no
parameter, the hidden `values` parameter passes chart values as they are, keyed by chart: `envoy-gateway`. They override
what the parameters set. Nothing checks them, so use it at your own risk.

`replicas` scales the controller, of which one leads at a time; `highAvailability` adds a PodDisruptionBudget over it,
and needs `replicas` of 2 or more. Each Gateway's Envoy proxies are a Deployment of their own, which Envoy Gateway
creates in the addon's namespace.

## Upgrading from v0.1.0

The experimental envoy-gateway v0.1.0 applied Envoy Gateway's manifests itself, with no chart, and the Gateway API CRDs
of v0.6.0-rc2. Its controller image no longer starts, so nothing serves its Gateways today. 1.0.0 takes that install
over and upgrades it in place, so the Gateway API CRDs, and every Gateway and route in them, stay where they are, and
Envoy Gateway `1.10.0` starts serving them:

```shell
vela addon enable envoy-gateway migration.enabled=true
```

In VelaUX, switch on **Run Migrations** under **Upgrade** and choose **Upgrade**. Before the chart:

1. `installed-by-0x` checks the install is as v0.1.0 made it, and refuses otherwise (below).
2. `admission-0x` deletes v0.1.0's `gateway-api-admission` webhook, which refuses every Gateway, GatewayClass and
   HTTPRoute write once its server goes.
3. `takeover-0x` marks the `envoy-gateway-config` ConfigMap, the `envoy-gateway` Service and ServiceAccount as the
   `envoy-gateway` Helm release's, so the chart adopts them, and labels the Gateway API CRDs
   `addons.oam.dev/gateway-api: envoy-gateway`, so the CRDs Job upgrades them.
4. `recreate-0x` deletes the controller's Deployment, whose selector the chart changes and Kubernetes can't, so the
   chart creates it again.

The CRDs Job then stores every GRPCRoute and ReferenceGrant again. v0.1.0 stored them at `v1alpha2`, which today's
Gateway API CRDs no longer serve, so the Job applies Gateway API `v1.1.0`'s two CRDs, which serve both, writes each
object back at the newer version, and only then applies `1.10.0`'s CRDs. It downloads `v1.1.0` from GitHub releases;
where clusters can't reach GitHub, put a mirror behind `gatewayAPIURL`, laid out as
`<gatewayAPIURL>/v1.1.0/experimental-install.yaml`.

After the chart, `clean-up-0x` deletes what v0.1.0 applied that 1.0.0 has no use for and that holds no state: its
cluster roles and bindings, its roles, bindings and metrics Service, and the `gateway-system` namespace with the
admission server. It leaves `envoy-gateway-system`, the Secrets certgen made (the chart's certgen uses them), and
v0.1.0's two Envoy CRDs, `authenticationfilters.gateway.envoyproxy.io` and `envoyproxies.config.gateway.envoyproxy.io`,
which Envoy Gateway 1.10 doesn't serve. Delete those two once nothing of yours is in them. v0.1.0 shipped no
definitions, so there are none to replace.

Gateways aren't reconciled between the recreate and the chart's controller starting, usually under a minute. With
v0.1.0's controller not running, nothing was serving them before either.

The steps run as Jobs of `ghcr.io/kubevela/addon-migrate`. Where clusters can't pull from ghcr.io, point
`migration.image` at a mirror's copy. The steps run on each cluster v0.1.0 deployed to. v0.1.0 installed into
`envoy-gateway-system`, so the upgrade keeps that namespace, and refuses another.

### When the upgrade is refused

Without `migration.enabled=true` the upgrade is refused before anything changes:

```
upgrading from envoy-gateway v0.1.0, which applied Envoy Gateway's manifests itself: the chart can't install over
them. Set migration.enabled=true for the addon to take them over in place, recreating the controller, or disable
v0.1.0 first and enable this version fresh
```

When the install doesn't look as v0.1.0 made it, `installed-by-0x` stops the upgrade at `migrate-pre`, changing
nothing, and names what it found. `vela status addon-envoy-gateway -n vela-system` shows the step as not healthy; the
reason is in the Job's log:

```shell
kubectl -n vela-system logs -l app.oam.dev/name=addon-envoy-gateway,batch.kubernetes.io/job-name --tail=3 --prefix
```

```
installed-by-0x refused: envoy-gateway v0.1.0's install in envoy-gateway-system isn't as the addon made it, so the
chart can't take it over safely: Service envoy-gateway is missing. Re-enable v0.1.0 to put them back and upgrade
again, or disable v0.1.0 and enable this version fresh
```

### If it fails part-way

A failure after the takeover started (the chart failing to install, say) leaves the CRDs, every Gateway and route, and
`envoy-gateway-system` in place. Fix the cause and run the upgrade again: the takeover picks up where it stopped. Don't
go back: once the CRDs Job has run, re-enabling v0.1.0 is refused, as its Gateway API CRDs don't serve the versions the
objects are now stored at. The refusal changes nothing, so upgrading again still works.

## A Gateway, and routes to it

`envoy-gateway/v1alpha1/gateway` writes a Gateway that listens on HTTP port 80 by default. `envoy-gateway/v1alpha1/http-route`
routes paths from it to the component's Service:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: web
spec:
  components:
    - name: public
      type: envoy-gateway/v1alpha1/gateway
    - name: shop
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.9.2
        ports:
          - port: 9898
            expose: true
      traits:
        - type: envoy-gateway/v1alpha1/http-route
          properties:
            gateway: public
            rules:
              - path: /
                port: 9898
```

An HTTPS listener takes `protocol: HTTPS` and a `tlsSecret` holding the certificate. A listener lets routes in from the
Gateway's own namespace unless `allowedNamespaces: All`, for a Gateway shared between teams. The Gateway is healthy once
Envoy Gateway has programmed its proxies, and its status carries the address they listen on; a route is healthy once the
Gateway has accepted it and its Service exists.
