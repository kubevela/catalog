---
title: redis-exporter
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/redis-exporter/versions.json';

<AddonVersion data={versions} current="0.0.1" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![redis-exporter logo](./logo.svg)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

Prometheus Redis metrics exporter.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

0.0.1

</dd>
<dt>Released</dt>
<dd>

2023-03-20

</dd>
<dt>KubeVela</dt>
<dd>

any

</dd>
<dt>Upstream</dt>
<dd>

[https://github.com/oliver006/redis_exporter](https://github.com/oliver006/redis_exporter)

</dd>
<dt>Tags</dt>
<dd>

Observability

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/redis-exporter](https://github.com/kubevela/catalog/tree/release/redis-exporter/0.0.1/experimental/addons/redis-exporter)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable redis-exporter
```


```shell
vela addon disable redis-exporter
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
    - name: redis-exporter
      type: addon
      properties:
        registry: experimental
        version: "0.0.1"
```

## Definitions

| Definition | Type | What it does |
| --- | --- | --- |
| [`redis-exporter-server`](./definitions/redis-exporter-component) | Component |  |
| [`redis-exporter`](./definitions/redis-exporter-trait) | Trait |  |
## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/redis-exporter/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=redis-exporter&template=addon-bug.yml&title=%5Bredis-exporter+0.0.1%5D+&version=0.0.1)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=redis-exporter&template=addon-enhancement.yml&title=%5Bredis-exporter+0.0.1%5D+&version=0.0.1)
