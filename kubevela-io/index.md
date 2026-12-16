---
title: kubevela-io
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/kubevela-io/versions.json';

<AddonVersion data={versions} current="1.3.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![kubevela-io logo](./logo.svg)

</div>

Kubevela.io as an addon for users' convenience.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.3.0

</dd>
<dt>Released</dt>
<dd>

2022-04-26

</dd>
<dt>KubeVela</dt>
<dd>

any

</dd>
<dt>Tags</dt>
<dd>

Official

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/kubevela-io](https://github.com/kubevela/catalog/tree/release/kubevela-io/1.3.0/addons/kubevela-io)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable kubevela-io
```


```shell
vela addon disable kubevela-io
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
    - name: kubevela-io
      type: addon
      properties:
        version: "1.3.0"
```

## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/kubevela-io/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=kubevela-io&template=addon-bug.yml&title=%5Bkubevela-io+1.3.0%5D+&version=1.3.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=kubevela-io&template=addon-enhancement.yml&title=%5Bkubevela-io+1.3.0%5D+&version=1.3.0)
