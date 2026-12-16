---
title: cronhpa
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/cronhpa/versions.json';

<AddonVersion data={versions} current="1.4.1" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![cronhpa logo](./logo.png)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

An cron hpa addon for KubeVela.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.4.1

</dd>
<dt>Released</dt>
<dd>

2023-01-01

</dd>
<dt>KubeVela</dt>
<dd>

any

</dd>
<dt>Tags</dt>
<dd>

Scaler, AutoScaler, Cron

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/cronhpa](https://github.com/kubevela/catalog/tree/release/cronhpa/1.4.1/experimental/addons/cronhpa)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable cronhpa
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable cronhpa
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
    - name: cronhpa
      type: addon
      properties:
        registry: experimental
        version: "1.4.1"
        properties:
          registry: "registry.aliyuncs.com"
```

## Definitions

| Definition | Type | What it does |
| --- | --- | --- |
| [`cronhpa`](./definitions/cronhpa) | Trait | kubernetes cron horizontal pod autoscaler trait |
## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/cronhpa/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=cronhpa&template=addon-bug.yml&title=%5Bcronhpa+1.4.1%5D+&version=1.4.1)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=cronhpa&template=addon-enhancement.yml&title=%5Bcronhpa+1.4.1%5D+&version=1.4.1)
