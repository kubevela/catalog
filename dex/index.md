---
title: dex
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/dex/versions.json';

<AddonVersion data={versions} current="2.30.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![dex logo](./logo.svg)

</div>

Enable dex for login.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

2.30.0

</dd>
<dt>Released</dt>
<dd>

2022-03-31

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.3.0-beta.1`

</dd>
<dt>Needs</dt>
<dd>

[velaux](/addons/catalog/velaux/)

</dd>
<dt>Tags</dt>
<dd>

auth, alpha

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/dex](https://github.com/kubevela/catalog/tree/release/dex/2.30.0/addons/dex)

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
        version: "2.30.0"
```

## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/dex/versions): 5 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=dex&template=addon-bug.yml&title=%5Bdex+2.30.0%5D+&version=2.30.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=dex&template=addon-enhancement.yml&title=%5Bdex+2.30.0%5D+&version=2.30.0)
