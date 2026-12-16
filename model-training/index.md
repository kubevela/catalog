---
title: model-training
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/model-training/versions.json';

<AddonVersion data={versions} current="1.0.1" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![model-training logo](./logo.svg)

</div>

Enable training for models.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.0.1

</dd>
<dt>Released</dt>
<dd>

2022-10-17

</dd>
<dt>KubeVela</dt>
<dd>

any

</dd>
<dt>Needs</dt>
<dd>

[fluxcd](/addons/catalog/fluxcd/)

</dd>
<dt>Tags</dt>
<dd>

ai, training, alpha

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/model-training](https://github.com/kubevela/catalog/tree/release/model-training/1.0.1/addons/model-training)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable model-training
```


```shell
vela addon disable model-training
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
    - name: model-training
      type: addon
      properties:
        version: "1.0.1"
```

## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/model-training/versions): 2 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=model-training&template=addon-bug.yml&title=%5Bmodel-training+1.0.1%5D+&version=1.0.1)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=model-training&template=addon-enhancement.yml&title=%5Bmodel-training+1.0.1%5D+&version=1.0.1)
