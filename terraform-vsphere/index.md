---
title: terraform-vsphere
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/terraform-vsphere/versions.json';

<AddonVersion data={versions} current="1.0.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![terraform-vsphere logo](./logo.jpg)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

Kubernetes Terraform Controller Provider for VMware vSphere.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.0.0

</dd>
<dt>Released</dt>
<dd>

2023-01-12

</dd>
<dt>KubeVela</dt>
<dd>

any

</dd>
<dt>Upstream</dt>
<dd>

[https://github.com/oam-dev/terraform-controller](https://github.com/oam-dev/terraform-controller)

</dd>
<dt>Needs</dt>
<dd>

[terraform](/addons/catalog/terraform/)

</dd>
<dt>Tags</dt>
<dd>

Terraform Provider, Cloud Resource

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/terraform-vsphere](https://github.com/kubevela/catalog/tree/release/terraform-vsphere/1.0.0/experimental/addons/terraform-vsphere)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable terraform-vsphere
```


```shell
vela addon disable terraform-vsphere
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
    - name: terraform-vsphere
      type: addon
      properties:
        registry: experimental
        version: "1.0.0"
```

## Definitions

| Definition | Type | What it does |
| --- | --- | --- |
| [`terraform-vsphere`](./definitions/vsphere-provider) | Component | Terraform Provider for VMware vSphere |
## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/terraform-vsphere/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=terraform-vsphere&template=addon-bug.yml&title=%5Bterraform-vsphere+1.0.0%5D+&version=1.0.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=terraform-vsphere&template=addon-enhancement.yml&title=%5Bterraform-vsphere+1.0.0%5D+&version=1.0.0)
