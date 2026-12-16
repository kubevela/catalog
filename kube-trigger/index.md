---
title: kube-trigger
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/kube-trigger/versions.json';

<AddonVersion data={versions} current="1.0.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![kube-trigger logo](./logo.svg)

</div>

Kube-trigger watches events and triggers actions.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.0.0

</dd>
<dt>Released</dt>
<dd>

2023-02-14

</dd>
<dt>KubeVela</dt>
<dd>

`>=1.6.0`

</dd>
<dt>Upstream</dt>
<dd>

[https://github.com/kubevela/kube-trigger](https://github.com/kubevela/kube-trigger)

</dd>
<dt>Tags</dt>
<dd>

Official, Continuous Delivery, Event Trigger

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/kube-trigger](https://github.com/kubevela/catalog/tree/release/kube-trigger/1.0.0/addons/kube-trigger)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable kube-trigger
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable kube-trigger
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
    - name: kube-trigger
      type: addon
      properties:
        version: "1.0.0"
        properties:
          image: "oamdev/kube-trigger-manager"
```

## Definitions

| Definition | Type | What it does |
| --- | --- | --- |
| [`trigger-service`](./definitions/trigger-service) | Component | Trigger service integrates kube-trigger, allowing you to configure event triggers. |
## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/kube-trigger/versions): 2 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=kube-trigger&template=addon-bug.yml&title=%5Bkube-trigger+1.0.0%5D+&version=1.0.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=kube-trigger&template=addon-enhancement.yml&title=%5Bkube-trigger+1.0.0%5D+&version=1.0.0)
