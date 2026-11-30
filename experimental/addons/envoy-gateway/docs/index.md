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
the rest, from the experimental channel). How they arrive depends on the installer:

| `installWith` | CRDs |
| --- | --- |
| `vela`, the default | Created from the chart's `crds/` on the first install, skipping any already in the cluster, as k3s's Gateway API CRDs are. An upgrade leaves them as they are |
| `flux` | Created, and replaced on each upgrade, from the chart's `crds/`, so Flux replaces a cluster's own Gateway API CRDs |
| `argo` | Applied server-side from the separate `gateway-crds-helm` chart, ahead of Envoy Gateway, and kept in step with it |

With the `vela` installer, an Envoy Gateway upgrade that brings new CRDs needs them applied first, as
[Envoy Gateway's upgrade guide](https://gateway.envoyproxy.io/docs/install/install-helm/)
describes, or the addon installed with Flux or Argo CD instead. The `gateway-crds-helm` chart can't be installed as a
Helm release, which the `vela` installer and Flux both make: the release passes the 1 MiB Secret Helm stores it in.

Disabling the addon never deletes the CRDs, whichever installer, so every Gateway and route stays in place, with no
proxies until a controller takes them again.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon; `installWith=argo` writes an
Argo CD Application for the CRDs chart and one for Envoy Gateway, and needs the argocd addon. The addon enables either
dependency when it is missing. With either, `version` may be a range within one major, such as `^1.10.0`, which upgrades
Envoy Gateway whenever a newer chart in it is published:

```shell
vela addon enable envoy-gateway installWith=flux 'version=^1.10.0'
```

The `vela` installer pulls an OCI chart by its exact version, so it refuses a range.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/envoy-gateway/parameters) page. A
parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no
parameter, the hidden `values` parameter passes chart values as they are, keyed by chart: `envoy-gateway`, and with
`installWith=argo` also `envoy-gateway-crds`. They override what the parameters set. Nothing checks them, so use it at your own risk.

`replicas` scales the controller, of which one leads at a time; `highAvailability` adds a PodDisruptionBudget over it,
and needs `replicas` of 2 or more. Each Gateway's Envoy proxies are a Deployment of their own, which Envoy Gateway
creates in the addon's namespace.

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
