---
title: vegeta
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/vegeta/versions.json';

<AddonVersion data={versions} current="12.8.5" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![vegeta logo](./logo.jpg)

</div>

Vegeta is a versatile HTTP load testing tool built out of a need to drill HTTP services with a constant request rate. It can be used both as a command line utility and a library.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

12.8.5

</dd>
<dt>Released</dt>
<dd>

2026-12-02

</dd>
<dt>KubeVela</dt>
<dd>

any

</dd>
<dt>Upstream</dt>
<dd>

[https://github.com/tsenart/vegeta](https://github.com/tsenart/vegeta)

</dd>
<dt>Tags</dt>
<dd>

extended_trait

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/vegeta](https://github.com/kubevela/catalog/tree/release/vegeta/12.8.5/addons/vegeta)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable vegeta
```


```shell
vela addon disable vegeta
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
    - name: vegeta
      type: addon
      properties:
        version: "12.8.5"
```

## Definitions

| Definition | Type | What it does |
| --- | --- | --- |
| [`vegeta`](./definitions/vegeta) | Trait |  |
## More

- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/vegeta/versions): 2 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=vegeta&template=addon-bug.yml&title=%5Bvegeta+12.8.5%5D+&version=12.8.5)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=vegeta&template=addon-enhancement.yml&title=%5Bvegeta+12.8.5%5D+&version=12.8.5)
