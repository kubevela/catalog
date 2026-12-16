---
title: terraform-provider-aws
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/terraform-provider-aws/versions.json';

<AddonVersion data={versions} current="1.0.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![terraform-provider-aws logo](./logo.jpg)

</div>

Kubernetes Terraform Controller for AWS.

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

[https://registry.terraform.io/providers/hashicorp/aws/latest](https://registry.terraform.io/providers/hashicorp/aws/latest)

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

[kubevela/catalog: addons/terraform-provider-aws](https://github.com/kubevela/catalog/tree/release/terraform-provider-aws/1.0.0/addons/terraform-provider-aws)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable terraform-provider-aws
```


```shell
vela addon disable terraform-provider-aws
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
    - name: terraform-provider-aws
      type: addon
      properties:
        version: "1.0.0"
```

## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/terraform-provider-aws/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=terraform-provider-aws&template=addon-bug.yml&title=%5Bterraform-provider-aws+1.0.0%5D+&version=1.0.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=terraform-provider-aws&template=addon-enhancement.yml&title=%5Bterraform-provider-aws+1.0.0%5D+&version=1.0.0)
