---
title: mongodb-operator
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/mongodb-operator/versions.json';

<AddonVersion data={versions} current="0.3.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![mongodb-operator logo](./logo.jpg)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

MongoDB Operator is an operator created in Golang to create, update, and manage MongoDB standalone, replicated, and arbiter replicated setup on Kubernetes and Openshift clusters. This operator is capable of doing the setup for MongoDB with all the required best practices.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

0.3.0

</dd>
<dt>Released</dt>
<dd>

2022-10-09

</dd>
<dt>KubeVela</dt>
<dd>

`>=1.5.0`

</dd>
<dt>Upstream</dt>
<dd>

[https://github.com/OT-CONTAINER-KIT/mongodb-operator](https://github.com/OT-CONTAINER-KIT/mongodb-operator)

</dd>
<dt>Needs</dt>
<dd>

[fluxcd](/addons/catalog/fluxcd/)

</dd>
<dt>Tags</dt>
<dd>

NoSQL

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/mongodb-operator](https://github.com/kubevela/catalog/tree/release/mongodb-operator/v0.3.0/experimental/addons/mongodb-operator)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable mongodb-operator
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable mongodb-operator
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
    - name: mongodb-operator
      type: addon
      properties:
        registry: experimental
        version: "0.3.0"
        properties:
          namespace: "mongodb-operator"
```

## Definitions

| Definition | Type | What it does |
| --- | --- | --- |
| [`mongodb-cluster`](./definitions/mongodb-cluster) | Component | mongodb cluster component |
| [`mongodb-standalone`](./definitions/mongodb-standalone) | Component | mongodb standalone component |
## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/mongodb-operator/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=mongodb-operator&template=addon-bug.yml&title=%5Bmongodb-operator+0.3.0%5D+&version=0.3.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=mongodb-operator&template=addon-enhancement.yml&title=%5Bmongodb-operator+0.3.0%5D+&version=0.3.0)
