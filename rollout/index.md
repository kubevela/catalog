---
title: rollout
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/rollout/versions.json';

<AddonVersion data={versions} current="1.3.3" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![rollout logo](./logo.svg)

</div>

Provides basic batch publishing capability.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.3.3

</dd>
<dt>Released</dt>
<dd>

2023-06-13

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.3.0-alpha.1`

</dd>
<dt>Upstream</dt>
<dd>

[https://kubevela.io/docs/end-user/traits/rollout](https://kubevela.io/docs/end-user/traits/rollout)

</dd>
<dt>Needs</dt>
<dd>

[fluxcd](/addons/catalog/fluxcd/)

</dd>
<dt>Tags</dt>
<dd>

extended_workload, rollout, GA

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/rollout](https://github.com/kubevela/catalog/tree/release/rollout/1.3.3/addons/rollout)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable rollout
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable rollout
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
    - name: rollout
      type: addon
      properties:
        version: "1.3.3"
        properties:
          upgradeCRD: false
```

## Definitions

| Definition | Type | What it does |
| --- | --- | --- |
| [`rollout`](./definitions/rollout) | Trait | Rollout the component. |
## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/rollout/versions): 6 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=rollout&template=addon-bug.yml&title=%5Brollout+1.3.3%5D+&version=1.3.3)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=rollout&template=addon-enhancement.yml&title=%5Brollout+1.3.3%5D+&version=1.3.3)
