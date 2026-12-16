---
title: kubeflow-pipeline
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/kubeflow-pipeline/versions.json';

<AddonVersion data={versions} current="1.0.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![kubeflow-pipeline logo](./logo.svg)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

Run Kubeflow Pipelines on KubeVela.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.0.0

</dd>
<dt>Released</dt>
<dd>

2021-12-01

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

[kubevela/catalog: experimental/addons/kubeflow-pipeline](https://github.com/kubevela/catalog/tree/release/kubeflow-pipeline/1.0.0/experimental/addons/kubeflow-pipeline)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable kubeflow-pipeline
```


```shell
vela addon disable kubeflow-pipeline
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
    - name: kubeflow-pipeline
      type: addon
      properties:
        registry: experimental
        version: "1.0.0"
```

## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/kubeflow-pipeline/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=kubeflow-pipeline&template=addon-bug.yml&title=%5Bkubeflow-pipeline+1.0.0%5D+&version=1.0.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=kubeflow-pipeline&template=addon-enhancement.yml&title=%5Bkubeflow-pipeline+1.0.0%5D+&version=1.0.0)
