---
title: dex
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/dex/versions.json';

<AddonVersion data={versions} current="0.6.6" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

Enable dex for login.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

0.6.6

</dd>
<dt>Released</dt>
<dd>

2022-10-24

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.6.0-alpha.6`

</dd>
<dt>Needs</dt>
<dd>

[velaux](/addons/catalog/velaux/), [fluxcd](/addons/catalog/fluxcd/)

</dd>
<dt>Tags</dt>
<dd>

Official, OAuth

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/dex](https://github.com/kubevela/catalog/tree/release/dex/0.6.6/addons/dex)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable dex
```


```shell
vela addon disable dex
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
    - name: dex
      type: addon
      properties:
        version: "0.6.6"
```

## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/dex/versions): 5 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=dex&template=addon-bug.yml&title=%5Bdex+0.6.6%5D+&version=0.6.6)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=dex&template=addon-enhancement.yml&title=%5Bdex+0.6.6%5D+&version=0.6.6)
