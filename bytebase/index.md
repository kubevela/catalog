---
title: bytebase
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/bytebase/versions.json';

<AddonVersion data={versions} current="1.0.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![bytebase logo](./logo.png)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

This addon adds bytebase to the kubevela to be used across the applications installed in kubevela.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.0.0

</dd>
<dt>Released</dt>
<dd>

2023-04-25

</dd>
<dt>KubeVela</dt>
<dd>

any

</dd>
<dt>Upstream</dt>
<dd>

[https://www.bytebase.com/](https://www.bytebase.com/)

</dd>
<dt>Tags</dt>
<dd>

bytebase

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/bytebase](https://github.com/kubevela/catalog/tree/release/bytebase/1.0.0/experimental/addons/bytebase)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable bytebase
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable bytebase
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
    - name: bytebase
      type: addon
      properties:
        registry: experimental
        version: "1.0.0"
        properties:
          namespace: "bytebase"
```

## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/bytebase/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=bytebase&template=addon-bug.yml&title=%5Bbytebase+1.0.0%5D+&version=1.0.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=bytebase&template=addon-enhancement.yml&title=%5Bbytebase+1.0.0%5D+&version=1.0.0)
