---
title: vela-prism
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/vela-prism/versions.json';

<AddonVersion data={versions} current="1.6.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![vela-prism logo](./logo.svg)

</div>

Prism provides API Extensions to the core KubeVela. It works as a Kubernetes Aggregated API Server.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.6.0

</dd>
<dt>Released</dt>
<dd>

2023-06-13

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.5.0`

</dd>
<dt>Upstream</dt>
<dd>

[https://github.com/kubevela/prism](https://github.com/kubevela/prism)

</dd>
<dt>Tags</dt>
<dd>

Official

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/vela-prism](https://github.com/kubevela/catalog/tree/release/vela-prism/v1.6.0/addons/vela-prism)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable vela-prism
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable vela-prism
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
    - name: vela-prism
      type: addon
      properties:
        version: "1.6.0"
        properties:
          namespace: "vela-system"
```

## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/vela-prism/versions): 3 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=vela-prism&template=addon-bug.yml&title=%5Bvela-prism+1.6.0%5D+&version=1.6.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=vela-prism&template=addon-enhancement.yml&title=%5Bvela-prism+1.6.0%5D+&version=1.6.0)
