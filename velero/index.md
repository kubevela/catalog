---
title: velero
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/velero/versions.json';

<AddonVersion data={versions} current="0.0.1" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![velero logo](./logo.svg)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

Velero is an open source tool to safely backup and restore, perform disaster recovery, and migrate Kubernetes cluster resources and persistent volumes.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

0.0.1

</dd>
<dt>Released</dt>
<dd>

2023-03-29

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.5.0`

</dd>
<dt>Needs</dt>
<dd>

[fluxcd](/addons/catalog/fluxcd/)

</dd>
<dt>Tags</dt>
<dd>

Backup, Disaster Recovery

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/velero](https://github.com/kubevela/catalog/tree/release/velero/0.0.1/experimental/addons/velero)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable velero
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable velero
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
    - name: velero
      type: addon
      properties:
        registry: experimental
        version: "0.0.1"
        properties:
          chartUrl: "https://vmware-tanzu.github.io/helm-charts"
```

## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/velero/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=velero&template=addon-bug.yml&title=%5Bvelero+0.0.1%5D+&version=0.0.1)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=velero&template=addon-enhancement.yml&title=%5Bvelero+0.0.1%5D+&version=0.0.1)
