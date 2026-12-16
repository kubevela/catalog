---
title: istio-gateway
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/istio-gateway/versions.json';

<AddonVersion data={versions} current="1.0.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![istio-gateway logo](./logo.svg)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

Simplify observability, traffic management, security, and policy with the leading service mesh.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.0.0

</dd>
<dt>Released</dt>
<dd>

2022-09-03

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.5.0`

</dd>
<dt>Upstream</dt>
<dd>

[https://istio.io/](https://istio.io/)

</dd>
<dt>Needs</dt>
<dd>

[fluxcd](/addons/catalog/fluxcd/), [gateway-traits](/addons/catalog/gateway-traits/)

</dd>
<dt>Tags</dt>
<dd>

Official, Gateway

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/istio-gateway](https://github.com/kubevela/catalog/tree/release/istio-gateway/v1.0.0/experimental/addons/istio-gateway)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable istio-gateway
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable istio-gateway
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
    - name: istio-gateway
      type: addon
      properties:
        registry: experimental
        version: "1.0.0"
        properties:
          gatewayNamespace: "vela-system"
```

## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/istio-gateway/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=istio-gateway&template=addon-bug.yml&title=%5Bistio-gateway+1.0.0%5D+&version=1.0.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=istio-gateway&template=addon-enhancement.yml&title=%5Bistio-gateway+1.0.0%5D+&version=1.0.0)
