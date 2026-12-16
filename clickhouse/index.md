---
title: clickhouse
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/clickhouse/versions.json';

<AddonVersion data={versions} current="1.0.2" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![clickhouse logo](./logo.jpg)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

Provides ClickHouse instance by clickhouse-operator.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.0.2

</dd>
<dt>Released</dt>
<dd>

2023-06-27

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.6.0-alpha.1`

</dd>
<dt>Upstream</dt>
<dd>

[https://clickhouse.com/](https://clickhouse.com/)

</dd>
<dt>Tags</dt>
<dd>

ClickHouse

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/clickhouse](https://github.com/kubevela/catalog/tree/release/clickhouse/1.0.2/experimental/addons/clickhouse)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable clickhouse
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable clickhouse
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
    - name: clickhouse
      type: addon
      properties:
        registry: experimental
        version: "1.0.2"
        properties:
          grafanaDashbord: false
```

## Definitions

| Definition | Type | What it does |
| --- | --- | --- |
| [`clickhouse`](./definitions/clickhouse) | Component | Clickhouse Component provision a clickhouse cluster. |
## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/clickhouse/versions): 3 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=clickhouse&template=addon-bug.yml&title=%5Bclickhouse+1.0.2%5D+&version=1.0.2)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=clickhouse&template=addon-enhancement.yml&title=%5Bclickhouse+1.0.2%5D+&version=1.0.2)
