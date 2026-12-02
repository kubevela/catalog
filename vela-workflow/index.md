---
title: vela-workflow
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/vela-workflow/versions.json';

<AddonVersion data={versions} current="1.6.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![vela-workflow logo](./logo.svg)

</div>

Vela-workflow provides the capability to run a standalone workflow.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.6.0

</dd>
<dt>Released</dt>
<dd>

2022-10-20

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.6.0-alpha.4`

</dd>
<dt>Upstream</dt>
<dd>

[https://github.com/kubevela/workflow](https://github.com/kubevela/workflow)

</dd>
<dt>Needs</dt>
<dd>

[fluxcd](/addons/catalog/fluxcd/)

</dd>
<dt>Tags</dt>
<dd>

Official

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/vela-workflow](https://github.com/kubevela/catalog/tree/release/vela-workflow/v1.6.0/addons/vela-workflow)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable vela-workflow
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable vela-workflow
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
    - name: vela-workflow
      type: addon
      properties:
        version: "1.6.0"
```

## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/vela-workflow/versions): 25 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=vela-workflow&template=addon-bug.yml&title=%5Bvela-workflow+1.6.0%5D+&version=1.6.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=vela-workflow&template=addon-enhancement.yml&title=%5Bvela-workflow+1.6.0%5D+&version=1.6.0)
