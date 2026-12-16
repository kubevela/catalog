---
title: minio-operator
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/minio-operator/versions.json';

<AddonVersion data={versions} current="1.0.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

MinIO is a High Performance Object Storage released under GNU AGPLv3 or later. It is API compatible with Amazon S3 cloud storage service. Use MinIO to build high performance infrastructure for machine learning, analytics and application data workloads.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.0.0

</dd>
<dt>Released</dt>
<dd>

2023-05-19

</dd>
<dt>KubeVela</dt>
<dd>

any

</dd>
<dt>Upstream</dt>
<dd>

[https://min.io/](https://min.io/)

</dd>
<dt>Needs</dt>
<dd>

[fluxcd](/addons/catalog/fluxcd/)

</dd>
<dt>Tags</dt>
<dd>

minio-operator

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/minio-operator](https://github.com/kubevela/catalog/tree/release/minio-operator/1.0.0/experimental/addons/minio-operator)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable minio-operator
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable minio-operator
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
    - name: minio-operator
      type: addon
      properties:
        registry: experimental
        version: "1.0.0"
        properties:
          namespace: "minio-operator"
```

## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/minio-operator/versions): 2 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=minio-operator&template=addon-bug.yml&title=%5Bminio-operator+1.0.0%5D+&version=1.0.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=minio-operator&template=addon-enhancement.yml&title=%5Bminio-operator+1.0.0%5D+&version=1.0.0)
