---
title: gateway-traits
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/gateway-traits/versions.json';

<AddonVersion data={versions} current="0.0.1" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![gateway-traits logo](./logo.png)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

Traits(HttpRoute, HttpsRoute, tcpRoute) for gateway.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

0.0.1

</dd>
<dt>Released</dt>
<dd>

2022-09-03

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.2.4`

</dd>
<dt>Tags</dt>
<dd>

Gateway, Trait

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/gateway-traits](https://github.com/kubevela/catalog/tree/release/gateway-traits/v0.0.1/experimental/addons/gateway-traits)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable gateway-traits
```


```shell
vela addon disable gateway-traits
```

### As a component (KubeVela Next)

Install it from an Application with the [`addon` component](/docs/next/end-user/components/references#addon), so the addon is declared, versioned and reviewed with the rest of your platform; deleting the Application uninstalls it. Needs the `EnableAddonComponent` feature gate (alpha, off by default): install or upgrade vela-core with `--set featureGates.enableAddonComponent=true`.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: platform
  namespace: vela-system
spec:
  components:
    - name: gateway-traits
      type: addon
      properties:
        registry: experimental
        version: "0.0.1"
```

## Definitions

| Definition | Type | What it does |
| --- | --- | --- |
| [`config-tls-certificate`](./definitions/config-tls-certificate) | Component | This component definition is designed to manage the TLS certificate <span className="badge badge--secondary">Hidden in VelaUX</span> |
| [`http-route`](./definitions/http-route) | Trait | defines HTTP rules for mapping requests from a Gateway to Application. |
| [`https-route`](./definitions/https-route) | Trait | defines HTTP rules for mapping requests from a Gateway to Application. |
| [`tcp-route`](./definitions/tcp-route) | Trait | defines TCP rules for mapping requests from a Gateway to Application. |
## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/gateway-traits/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=gateway-traits&template=addon-bug.yml&title=%5Bgateway-traits+0.0.1%5D+&version=0.0.1)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=gateway-traits&template=addon-enhancement.yml&title=%5Bgateway-traits+0.0.1%5D+&version=0.0.1)
