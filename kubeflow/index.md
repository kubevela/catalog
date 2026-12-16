---
title: kubeflow
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/kubeflow/versions.json';

<AddonVersion data={versions} current="1.0.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![kubeflow logo](./logo.svg)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

Build Kubeflow Machine Learning Apps on KubeVela.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.0.0

</dd>
<dt>Released</dt>
<dd>

2021-12-07

</dd>
<dt>KubeVela</dt>
<dd>

any

</dd>
<dt>Upstream</dt>
<dd>

[https://www.kubeflow.org/](https://www.kubeflow.org/)

</dd>
<dt>Tags</dt>
<dd>

machine_learning, AI, kubeflow

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/kubeflow](https://github.com/kubevela/catalog/tree/release/kubeflow/1.0.0/experimental/addons/kubeflow)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable kubeflow
```


```shell
vela addon disable kubeflow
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
    - name: kubeflow
      type: addon
      properties:
        registry: experimental
        version: "1.0.0"
```

## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/kubeflow/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=kubeflow&template=addon-bug.yml&title=%5Bkubeflow+1.0.0%5D+&version=1.0.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=kubeflow&template=addon-enhancement.yml&title=%5Bkubeflow+1.0.0%5D+&version=1.0.0)
