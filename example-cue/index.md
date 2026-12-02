---
title: example-cue
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/example-cue/versions.json';

<AddonVersion data={versions} current="1.1.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![example-cue logo](./logo.svg)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

Gateway for serving ingress traffic.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.1.0

</dd>
<dt>Released</dt>
<dd>

2022-08-30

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

only_example

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/example-cue](https://github.com/kubevela/catalog/tree/release/example-cue/1.1.0/experimental/addons/example-cue)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable example-cue
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable example-cue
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
    - name: example-cue
      type: addon
      properties:
        registry: experimental
        version: "1.1.0"
```

## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/example-cue/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=example-cue&template=addon-bug.yml&title=%5Bexample-cue+1.1.0%5D+&version=1.1.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=example-cue&template=addon-enhancement.yml&title=%5Bexample-cue+1.1.0%5D+&version=1.1.0)
