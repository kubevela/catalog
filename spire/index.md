---
title: spire
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/spire/versions.json';

<AddonVersion data={versions} current="0.1.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![spire logo](./logo.svg)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

SPIFFE identities for workloads, issued by SPIRE, with traits that deliver them to KubeVela components.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

0.1.0

</dd>
<dt>Released</dt>
<dd>

2026-12-16

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.11.0`

</dd>
<dt>Kubernetes</dt>
<dd>

`>=1.22.0`

</dd>
<dt>Upstream</dt>
<dd>

[https://github.com/spiffe/spire](https://github.com/spiffe/spire)

</dd>
<dt>Tags</dt>
<dd>

SPIFFE, SPIRE, Workload Identity, mTLS, Zero Trust

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/spire](https://github.com/kubevela/catalog/tree/release/spire/0.1.0/experimental/addons/spire)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable spire
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable spire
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
    - name: spire
      type: addon
      properties:
        registry: experimental
        version: "0.1.0"
        properties:
          waitForReady: false
```

## Definitions

| Definition | Type | What it does |
| --- | --- | --- |
| [`spiffe-helper`](./definitions/spiffe-helper) | Trait | Write the component's X.509 SVID, private key and trust bundle to files and keep them renewed, for software that reads certificates from disk rather than speaking the SPIFFE Workload API. |
| [`spiffe-workload-api`](./definitions/spiffe-workload-api) | Trait | Mount the SPIFFE Workload API socket into the component's containers, for software that fetches its own SVIDs with a SPIFFE library, Envoy SDS or the spire-agent CLI. |
## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/spire/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=spire&template=addon-bug.yml&title=%5Bspire+0.1.0%5D+&version=0.1.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=spire&template=addon-enhancement.yml&title=%5Bspire+0.1.0%5D+&version=0.1.0)
