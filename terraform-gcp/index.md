---
title: terraform-gcp
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/terraform-gcp/versions.json';

<AddonVersion data={versions} current="1.0.3" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![terraform-gcp logo](./logo.png)

</div>

Kubernetes Terraform Controller Provider for Google Cloud Platform.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.0.3

</dd>
<dt>Released</dt>
<dd>

2023-02-14

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.6.0-alpha.6`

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

[kubevela/catalog: addons/terraform-gcp](https://github.com/kubevela/catalog/tree/release/terraform-gcp/1.0.3/addons/terraform-gcp)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable terraform-gcp
```


```shell
vela addon disable terraform-gcp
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
    - name: terraform-gcp
      type: addon
      properties:
        version: "1.0.3"
```

## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/terraform-gcp/versions): 4 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=terraform-gcp&template=addon-bug.yml&title=%5Bterraform-gcp+1.0.3%5D+&version=1.0.3)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=terraform-gcp&template=addon-enhancement.yml&title=%5Bterraform-gcp+1.0.3%5D+&version=1.0.3)
