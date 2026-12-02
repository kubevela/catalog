---
title: terraform-provider-alibaba
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/terraform-provider-alibaba/versions.json';

<AddonVersion data={versions} current="1.0.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![terraform-provider-alibaba logo](./logo.png)

</div>

Kubernetes Terraform Controller for Alibaba Cloud.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.0.0

</dd>
<dt>Released</dt>
<dd>

2021-11-07

</dd>
<dt>KubeVela</dt>
<dd>

any

</dd>
<dt>Upstream</dt>
<dd>

[https://registry.terraform.io/providers/aliyun/alicloud/latest](https://registry.terraform.io/providers/aliyun/alicloud/latest)

</dd>
<dt>Needs</dt>
<dd>

[terraform](/addons/catalog/terraform/)

</dd>
<dt>Tags</dt>
<dd>

terraform provider

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/terraform-provider-alibaba](https://github.com/kubevela/catalog/tree/release/terraform-provider-alibaba/1.0.0/addons/terraform-provider-alibaba)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable terraform-provider-alibaba
```


```shell
vela addon disable terraform-provider-alibaba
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
    - name: terraform-provider-alibaba
      type: addon
      properties:
        version: "1.0.0"
```

## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/terraform-provider-alibaba/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=terraform-provider-alibaba&template=addon-bug.yml&title=%5Bterraform-provider-alibaba+1.0.0%5D+&version=1.0.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=terraform-provider-alibaba&template=addon-enhancement.yml&title=%5Bterraform-provider-alibaba+1.0.0%5D+&version=1.0.0)
