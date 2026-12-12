---
title: Envoy Gateway
---

The envoy-gateway addon installs [Envoy Gateway](https://gateway.envoyproxy.io), which runs Envoy as an implementation
of the Kubernetes [Gateway API](https://gateway-api.sigs.k8s.io): a Gateway names the ports traffic comes in on, and
HTTPRoutes send it on to Services by host name and path. Platform teams use it to give a cluster its way in;
application teams attach their components to a Gateway with a trait.

The Gateway API's CRDs, and the definitions for Gateways and routes, come from the
[gateway-api addon](/addons/catalog/gateway-api/), which this one depends on: `gateway-api/v1alpha1/gateway`, with its
`gatewayClassName` set to the class this addon makes, and `gateway-api/v1alpha1/http-route` and its sibling routes.
They work the same with any implementation, so this addon ships only what is Envoy Gateway's own: with `aiGateway`, the
`agent-router` crate's definitions, each with its own reference page, linked from the
[addon's overview](/addons/catalog/envoy-gateway/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable envoy-gateway
```

This enables the gateway-api addon first, where it isn't enabled yet, for the Gateway API CRDs, then installs Envoy
Gateway `1.10.0`, from the project's `gateway-helm` chart in its OCI registry, `oci://docker.io/envoyproxy`, into
`envoy-gateway-system`, on every cluster, or the ones `clusters` names, and creates the `envoy-gateway` GatewayClass
(`gatewayClass` names it otherwise). An older gateway-api already enabled is refused. Check it is running:

```shell
vela status addon-envoy-gateway -n vela-system
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.34 or later.

### CRDs

Envoy Gateway needs its own CRDs, such as EnvoyProxy and SecurityPolicy, and the Gateway API's (Gateway, HTTPRoute and
the rest). Before the chart, on each cluster, a Job of the addon's applies Envoy Gateway's server-side from
`envoy-gateway-crds.yaml` in the release that `version` names, and every installer then installs the chart without
CRDs of its own.

The Gateway API's CRDs are the gateway-api addon's to install, standard channel by default; it leaves a cluster
provider's, such as k3s's, as they are. Its Application is enabled first but not waited on, so the Job then waits, up to
5 minutes, for Gateway API CRDs of 1.0 or later before the chart starts. Envoy Gateway serves the kinds the CRDs there
have, standard or experimental.

So the CRDs upgrade with the addon: a new `version` is a new Job, which applies that release's CRDs before the chart
moves on. The Job runs again only when `version` (or `crdsURL`) changes. While it fails, the addon shows it as not
healthy and retries; its log says why:

```shell
kubectl -n vela-system get jobs | grep envoy-gateway-crds
kubectl -n vela-system logs job/<that job>
```

The Job downloads from GitHub releases, so each cluster needs to reach `github.com` and its release storage. Where it
can't, put a mirror of the file behind `crdsURL`, laid out as `<crdsURL>/v<version>/envoy-gateway-crds.yaml`. The Job
runs `alpine/k8s` (kubectl, curl and yq), pinned by digest, as a non-root user with a ServiceAccount that may only
read and write CustomResourceDefinitions.

Disabling the addon never deletes the CRDs, whichever installer, so every Envoy Gateway resource stays in place. The
Gateway API's are gateway-api's, which leaves them too, so every Gateway and route stays, with no proxies until a
controller takes them again.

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

`gateway-api/v1alpha1/gateway` writes a Gateway, here run by this addon's `envoy-gateway` class, listening on HTTP port
80 by default. `gateway-api/v1alpha1/http-route` routes paths from it to the component's Service:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: web
spec:
  components:
    - name: public
      type: gateway-api/v1alpha1/gateway
      properties:
        gatewayClassName: envoy-gateway
    - name: shop
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.9.2
        ports:
          - port: 9898
            expose: true
      traits:
        - type: gateway-api/v1alpha1/http-route
          properties:
            gateway: public
            rules:
              - path: /
                port: 9898
```

The Gateway is healthy once Envoy Gateway has programmed its proxies, and its status carries the address they listen
on; a route is healthy once the Gateway has accepted it and its Service exists. HTTPS listeners, cert-manager
certificates, gRPC, TLS passthrough and TCP routes, and a Gateway shared between teams are on the
[gateway-api addon's page](/addons/catalog/gateway-api/).
