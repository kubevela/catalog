---
title: victoria-metric
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/victoria-metric/versions.json';

<AddonVersion data={versions} current="0.10.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

VictoriaMetrics addon for KubeVela.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

0.10.0

</dd>
<dt>Released</dt>
<dd>

2023-09-25

</dd>
<dt>KubeVela</dt>
<dd>

any

</dd>
<dt>Needs</dt>
<dd>

[o11y-definitions](/addons/catalog/o11y-definitions/)

</dd>
<dt>Tags</dt>
<dd>

Prometheus, Observability, VictoriaMetrics

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/victoria-metric](https://github.com/kubevela/catalog/tree/release/victoria-metric/0.10.0/addons/victoria-metric)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable victoria-metric
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable victoria-metric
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
    - name: victoria-metric
      type: addon
      properties:
        version: "0.10.0"
        properties:
          namespace: "vm-system"
```

## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/victoria-metric/versions): 2 releases of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=victoria-metric&template=addon-bug.yml&title=%5Bvictoria-metric+0.10.0%5D+&version=0.10.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=victoria-metric&template=addon-enhancement.yml&title=%5Bvictoria-metric+0.10.0%5D+&version=0.10.0)
