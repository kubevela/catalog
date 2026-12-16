---
title: mysql-operator
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/mysql-operator/versions.json';

<AddonVersion data={versions} current="0.6.2" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![mysql-operator logo](./logo.jpg)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

A Kubernetes operator for Mysql Cluster.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

0.6.2

</dd>
<dt>Released</dt>
<dd>

2022-05-27

</dd>
<dt>KubeVela</dt>
<dd>

any

</dd>
<dt>Upstream</dt>
<dd>

[https://github.com/bitpoke/mysql-operator](https://github.com/bitpoke/mysql-operator)

</dd>
<dt>Tags</dt>
<dd>

bitpoke/mysql-operator, v0.6.2

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/mysql-operator](https://github.com/kubevela/catalog/tree/release/mysql-operator/v0.6.2/experimental/addons/mysql-operator)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable mysql-operator
```


```shell
vela addon disable mysql-operator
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
    - name: mysql-operator
      type: addon
      properties:
        registry: experimental
        version: "0.6.2"
```

## Definitions

| Definition | Type | What it does |
| --- | --- | --- |
| [`mysql-cluster`](./definitions/mysql-cluster) | Component |  |
## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/mysql-operator/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=mysql-operator&template=addon-bug.yml&title=%5Bmysql-operator+0.6.2%5D+&version=0.6.2)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=mysql-operator&template=addon-enhancement.yml&title=%5Bmysql-operator+0.6.2%5D+&version=0.6.2)
