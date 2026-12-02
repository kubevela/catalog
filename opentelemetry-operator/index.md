---
title: opentelemetry-operator
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/opentelemetry-operator/versions.json';

<AddonVersion data={versions} current="1.0.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![opentelemetry-operator logo](./logo.svg)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

This addon adds opentelemetry-operator to the kubevela to be used across the application installed in kubevela.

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

[https://opentelemetry.io/](https://opentelemetry.io/)

</dd>
<dt>Needs</dt>
<dd>

[fluxcd](/addons/catalog/fluxcd/)

</dd>
<dt>Tags</dt>
<dd>

opentelemetry-operator

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/opentelemetry-operator](https://github.com/kubevela/catalog/tree/release/opentelemetry-operator/1.0.0/experimental/addons/opentelemetry-operator)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable opentelemetry-operator
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable opentelemetry-operator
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
    - name: opentelemetry-operator
      type: addon
      properties:
        registry: experimental
        version: "1.0.0"
        properties:
          namespace: "opentelemetry-operator"
```

## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/opentelemetry-operator/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=opentelemetry-operator&template=addon-bug.yml&title=%5Bopentelemetry-operator+1.0.0%5D+&version=1.0.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=opentelemetry-operator&template=addon-enhancement.yml&title=%5Bopentelemetry-operator+1.0.0%5D+&version=1.0.0)
