---
title: cert-manager
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/cert-manager/versions.json';

<AddonVersion data={versions} current="2.2.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![cert-manager logo](./logo.svg)

</div>

Automatically provision and manage TLS certificates in Kubernetes.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

2.2.0

</dd>
<dt>Released</dt>
<dd>

2023-06-30

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.7.0-alpha.1`

</dd>
<dt>Upstream</dt>
<dd>

[https://github.com/cert-manager/cert-manager](https://github.com/cert-manager/cert-manager)

</dd>
<dt>Needs</dt>
<dd>

[fluxcd](/addons/catalog/fluxcd/)

</dd>
<dt>Tags</dt>
<dd>

Let's Encrypt, TLS, Certificate, ACME

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/cert-manager](https://github.com/kubevela/catalog/tree/release/cert-manager/2.2.0/addons/cert-manager)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable cert-manager
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable cert-manager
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
    - name: cert-manager
      type: addon
      properties:
        version: "2.2.0"
        properties:
          installCRDs: true
```

## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/cert-manager/versions): 6 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=cert-manager&template=addon-bug.yml&title=%5Bcert-manager+2.2.0%5D+&version=2.2.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=cert-manager&template=addon-enhancement.yml&title=%5Bcert-manager+2.2.0%5D+&version=2.2.0)
