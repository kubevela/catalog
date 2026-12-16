---
title: vela-core-shard-manager
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/vela-core-shard-manager/versions.json';

<AddonVersion data={versions} current="0.1.2" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![vela-core-shard-manager logo](./logo.svg)

</div>

The manager for vela-core.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

0.1.2

</dd>
<dt>Released</dt>
<dd>

2025-03-13

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.8.0-alpha.2`

</dd>
<dt>Upstream</dt>
<dd>

[https://github.com/kubevela/kubevela](https://github.com/kubevela/kubevela)

</dd>
<dt>Tags</dt>
<dd>

Official

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/vela-core-shard-manager](https://github.com/kubevela/catalog/tree/release/vela-core-shard-manager/v0.1.2/addons/vela-core-shard-manager)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable vela-core-shard-manager
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable vela-core-shard-manager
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
    - name: vela-core-shard-manager
      type: addon
      properties:
        version: "0.1.2"
        properties:
          deploymentName: "kubevela-vela-core"
```

## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/vela-core-shard-manager/versions): 3 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=vela-core-shard-manager&template=addon-bug.yml&title=%5Bvela-core-shard-manager+0.1.2%5D+&version=0.1.2)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=vela-core-shard-manager&template=addon-enhancement.yml&title=%5Bvela-core-shard-manager+0.1.2%5D+&version=0.1.2)
