---
title: ocm-hub-control-plane
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/ocm-hub-control-plane/versions.json';

<AddonVersion data={versions} current="0.6.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![ocm-hub-control-plane logo](./logo.svg)

</div>

Ocm-hub-control-plane can install OCM hub control plane to the central cluster.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

0.6.0

</dd>
<dt>Released</dt>
<dd>

2022-03-07

</dd>
<dt>KubeVela</dt>
<dd>

any

</dd>
<dt>Upstream</dt>
<dd>

[https://github.com/open-cluster-management-io/OCM](https://github.com/open-cluster-management-io/OCM)

</dd>
<dt>Tags</dt>
<dd>

multicluster

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/ocm-hub-control-plane](https://github.com/kubevela/catalog/tree/release/ocm-hub-control-plane/0.6.0/addons/ocm-hub-control-plane)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable ocm-hub-control-plane
```


```shell
vela addon disable ocm-hub-control-plane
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
    - name: ocm-hub-control-plane
      type: addon
      properties:
        version: "0.6.0"
```

## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/ocm-hub-control-plane/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=ocm-hub-control-plane&template=addon-bug.yml&title=%5Bocm-hub-control-plane+0.6.0%5D+&version=0.6.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=ocm-hub-control-plane&template=addon-enhancement.yml&title=%5Bocm-hub-control-plane+0.6.0%5D+&version=0.6.0)
