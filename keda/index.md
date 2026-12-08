---
title: keda
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/keda/versions.json';

<AddonVersion data={versions} current="2.8.3" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![keda logo](./logo.svg)

</div>

An AutoScaler addon for KubeVela.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

2.8.3

</dd>
<dt>Released</dt>
<dd>

2023-06-13

</dd>
<dt>KubeVela</dt>
<dd>

any

</dd>
<dt>Needs</dt>
<dd>

[fluxcd](/addons/catalog/fluxcd/)

</dd>
<dt>Tags</dt>
<dd>

Scaler, AutoScaler

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/keda](https://github.com/kubevela/catalog/tree/release/keda/2.8.3/addons/keda)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable keda
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable keda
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
    - name: keda
      type: addon
      properties:
        version: "2.8.3"
        properties:
          upgradeCRD: false
```

## Definitions

| Definition | Type | What it does |
| --- | --- | --- |
| [`keda-auto-scaler`](./definitions/keda-scaler) | Trait | Configure auto scale rule for your workload. |
## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/keda/versions): 2 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=keda&template=addon-bug.yml&title=%5Bkeda+2.8.3%5D+&version=2.8.3)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=keda&template=addon-enhancement.yml&title=%5Bkeda+2.8.3%5D+&version=2.8.3)
