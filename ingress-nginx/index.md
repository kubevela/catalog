---
title: ingress-nginx
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/ingress-nginx/versions.json';

<AddonVersion data={versions} current="1.1.2" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![ingress-nginx logo](./logo.png)

</div>

Gateway for serving ingress traffic.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.1.2

</dd>
<dt>Released</dt>
<dd>

2023-06-13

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

network, gateway

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/ingress-nginx](https://github.com/kubevela/catalog/tree/release/ingress-nginx/1.1.2/addons/ingress-nginx)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable ingress-nginx
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable ingress-nginx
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
    - name: ingress-nginx
      type: addon
      properties:
        version: "1.1.2"
        properties:
          upgradeCRD: false
```

## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/ingress-nginx/versions): 4 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=ingress-nginx&template=addon-bug.yml&title=%5Bingress-nginx+1.1.2%5D+&version=1.1.2)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=ingress-nginx&template=addon-enhancement.yml&title=%5Bingress-nginx+1.1.2%5D+&version=1.1.2)
