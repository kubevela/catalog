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

It also leaves some of what the chart makes through its Helm hooks, which no uninstall deletes: the Secrets certgen
made (`envoy`, `envoy-gateway`, `envoy-oidc-hmac` and `envoy-rate-limit`), the namespace, and a cluster-wide
MutatingWebhookConfiguration, `envoy-gateway-topology-injector.<namespace>` (Argo CD deletes that one with its
Application; the other installers leave it). certgen's own ServiceAccount, Role,
ClusterRole and bindings are hooks too, but go as soon as each install or upgrade has run certgen, so nothing of them
is left to clear. The webhook fails open, so it does no harm, but it points at a Service that's gone. Once nothing else
of yours is in the namespace, clear them on each cluster the addon ran on:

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

Already running envoy-gateway, from a `helm install`, your own Argo CD Application or a Flux HelmRelease? [Already
running envoy-gateway?](/addons/catalog/envoy-gateway/already-running) has what the addon does with it, what it refuses,
and how to hand it over.

## Agent Router

`aiGateway=true` installs [Agent Router](/addons/catalog/envoy-gateway/agent-router), formerly Envoy AI Gateway, beside
Envoy Gateway: one OpenAI-compatible endpoint for every model your apps use, hosted or self-hosted, with the providers'
credentials kept on the gateway, and the `agent-router` definitions to describe it.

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
