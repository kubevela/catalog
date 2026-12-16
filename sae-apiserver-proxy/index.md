---
title: sae-apiserver-proxy
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/sae-apiserver-proxy/versions.json';

<AddonVersion data={versions} current="0.1.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![sae-apiserver-proxy logo](./logo.png)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

Sae-apiserver-proxy is a proxy server that implements the Kubernetes aggregated APIServer and provide proxy access to SAE APIServer.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

0.1.0

</dd>
<dt>Released</dt>
<dd>

2023-02-13

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.7.3`

</dd>
<dt>Upstream</dt>
<dd>

[https://github.com/kubevela-contrib/sae-apiserver-proxy](https://github.com/kubevela-contrib/sae-apiserver-proxy)

</dd>
<dt>Tags</dt>
<dd>

Official

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/sae-apiserver-proxy](https://github.com/kubevela/catalog/tree/release/sae-apiserver-proxy/v0.1.0/experimental/addons/sae-apiserver-proxy)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable sae-apiserver-proxy
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable sae-apiserver-proxy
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
    - name: sae-apiserver-proxy
      type: addon
      properties:
        registry: experimental
        version: "0.1.0"
        properties:
          namespace: "vela-system"
```

## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/sae-apiserver-proxy/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=sae-apiserver-proxy&template=addon-bug.yml&title=%5Bsae-apiserver-proxy+0.1.0%5D+&version=0.1.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=sae-apiserver-proxy&template=addon-enhancement.yml&title=%5Bsae-apiserver-proxy+0.1.0%5D+&version=0.1.0)
