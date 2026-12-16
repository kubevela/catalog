---
title: terraform-tencent
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/terraform-tencent/versions.json';

<AddonVersion data={versions} current="1.0.4" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![terraform-tencent logo](./logo.png)

</div>

Kubernetes Terraform Controller Provider for Tencent Cloud.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.0.4

</dd>
<dt>Released</dt>
<dd>

2023-07-14

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.6.0-alpha.6`

</dd>
<dt>Upstream</dt>
<dd>

[https://registry.terraform.io/providers/tencentcloudstack/tencentcloud/latest](https://registry.terraform.io/providers/tencentcloudstack/tencentcloud/latest)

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

[kubevela/catalog: addons/terraform-tencent](https://github.com/kubevela/catalog/tree/release/terraform-tencent/1.0.4/addons/terraform-tencent)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable terraform-tencent
```


```shell
vela addon disable terraform-tencent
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
    - name: terraform-tencent
      type: addon
      properties:
        version: "1.0.4"
```

## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/terraform-tencent/versions): 5 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=terraform-tencent&template=addon-bug.yml&title=%5Bterraform-tencent+1.0.4%5D+&version=1.0.4)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=terraform-tencent&template=addon-enhancement.yml&title=%5Bterraform-tencent+1.0.4%5D+&version=1.0.4)
