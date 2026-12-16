---
title: harbor
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/harbor/versions.json';

<AddonVersion data={versions} current="0.0.2" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![harbor logo](./logo.svg)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

Provides image registry powered by harbor.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

0.0.2

</dd>
<dt>Released</dt>
<dd>

2023-06-27

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.6.0`

</dd>
<dt>Upstream</dt>
<dd>

[https://goharbor.io/](https://goharbor.io/)

</dd>
<dt>Tags</dt>
<dd>

harbor, image registry

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/harbor](https://github.com/kubevela/catalog/tree/release/harbor/0.0.2/experimental/addons/harbor)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable harbor
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable harbor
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
    - name: harbor
      type: addon
      properties:
        registry: experimental
        version: "0.0.2"
```

## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/harbor/versions): 2 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=harbor&template=addon-bug.yml&title=%5Bharbor+0.0.2%5D+&version=0.0.2)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=harbor&template=addon-enhancement.yml&title=%5Bharbor+0.0.2%5D+&version=0.0.2)
