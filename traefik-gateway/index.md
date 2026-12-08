---
title: traefik-gateway
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/traefik-gateway/versions.json';

<AddonVersion data={versions} current="2.8.0-1" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![traefik-gateway logo](./logo.png)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

The Cloud Native Application Proxy, Simplify networking complexity while designing, deploying, and operating applications.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

2.8.0-1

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

[https://traefik.io/traefik](https://traefik.io/traefik)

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

[kubevela/catalog: experimental/addons/traefik-gateway](https://github.com/kubevela/catalog/tree/release/traefik-gateway/v2.8.0-1/experimental/addons/traefik-gateway)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable traefik-gateway
```


```shell
vela addon disable traefik-gateway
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
    - name: traefik-gateway
      type: addon
      properties:
        registry: experimental
        version: "2.8.0-1"
```

## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/traefik-gateway/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=traefik-gateway&template=addon-bug.yml&title=%5Btraefik-gateway+2.8.0-1%5D+&version=2.8.0-1)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=traefik-gateway&template=addon-enhancement.yml&title=%5Btraefik-gateway+2.8.0-1%5D+&version=2.8.0-1)
