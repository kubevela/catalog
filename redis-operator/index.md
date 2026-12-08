---
title: redis-operator
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/redis-operator/versions.json';

<AddonVersion data={versions} current="0.0.1" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![redis-operator logo](./logo.jpg)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

Redis Operator creates/configures/manages high availability redis with sentinel automatic failover atop Kubernetes.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

0.0.1

</dd>
<dt>Released</dt>
<dd>

2022-08-09

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.5.0`

</dd>
<dt>Kubernetes</dt>
<dd>

`>=1.19`

</dd>
<dt>Upstream</dt>
<dd>

[https://github.com/spotahome/redis-operator](https://github.com/spotahome/redis-operator)

</dd>
<dt>Tags</dt>
<dd>

redis

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/redis-operator](https://github.com/kubevela/catalog/tree/release/redis-operator/0.0.1/experimental/addons/redis-operator)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable redis-operator
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable redis-operator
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
    - name: redis-operator
      type: addon
      properties:
        registry: experimental
        version: "0.0.1"
        properties:
          image: "quay.io/spotahome/redis-operator:v1.1.0"
```

## Definitions

| Definition | Type | What it does |
| --- | --- | --- |
| [`redis-failover`](./definitions/redis-failover) | Component | RedisFailover represents a Redis failover |
## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/redis-operator/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=redis-operator&template=addon-bug.yml&title=%5Bredis-operator+0.0.1%5D+&version=0.0.1)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=redis-operator&template=addon-enhancement.yml&title=%5Bredis-operator+0.0.1%5D+&version=0.0.1)
