---
title: sample
sidebar_label: Overview
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/sample/versions.json';

<AddonVersion data={versions} current="1.0.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

A test addon for the docs generator, covering what its pages show.

The sample addon runs one small app, so its pages show every part of an addon.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.0.0

</dd>
<dt>Released</dt>
<dd>

2026-11-27

</dd>
<dt>KubeVela</dt>
<dd>

`>=v1.11.0`

</dd>
<dt>Kubernetes</dt>
<dd>

`>=1.30.0`

</dd>
<dt>Upstream</dt>
<dd>

[https://example.com](https://example.com)

</dd>
<dt>Needs</dt>
<dd>

[fluxcd](/addons/catalog/fluxcd/)

</dd>
<dt>Tags</dt>
<dd>

Testing

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: addons/sample](https://github.com/kubevela/catalog/tree/release/sample/1.0.0/addons/sample)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable sample
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable sample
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
    - name: sample
      type: addon
      properties:
        version: "1.0.0"
        properties:
          major: 2
```

## Definitions

| Definition | Type | What it does | Installed with |
| --- | --- | --- | --- |
| [`sample-app`](./definitions/sample-app) | Component | Runs the sample app as a Deployment. | Always |
| [`sample-tag`](./definitions/sample-tag) | Trait | Adds a tag label to the component's workload. <span className="badge badge--warning">Deprecated</span> <span className="badge badge--secondary">Hidden in VelaUX</span> | Always |
| [`sample/v1alpha1/worker`](./definitions/sample-v1alpha1-worker) | Component | Runs a sample worker as a Job. | Always |
| [`sample-policy`](./definitions/sample-policy) | Component | Activates only the APIs you list. | <span className="badge badge--info">Sample 2</span> |
| [`sample-xrd`](./definitions/sample-xrd) | Component | Defines a composite API for major 2. | <span className="badge badge--info">Sample 1</span> <span className="badge badge--info">Sample 2</span> |

## API lines

Applications name a crate-backed definition with its API line, `<crate>/<line>/<name>`, so a new line never changes the Applications using another. Each line is a page of its own.

| Line | Stability | Installed | Members |
| --- | --- | --- | --- |
| [`sample/v1alpha1`](./api/sample-v1alpha1.md) | alpha | always | 1 |
## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon.
- [Versions](/addons/catalog/sample/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=sample&template=addon-bug.yml&title=%5Bsample+1.0.0%5D+&version=1.0.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=sample&template=addon-enhancement.yml&title=%5Bsample+1.0.0%5D+&version=1.0.0)
