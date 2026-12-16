---
title: postgrest
sidebar_label: Overview
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/postgrest/versions.json';

<AddonVersion data={versions} current="1.0.0" page="" />

<!-- Generated from the addon's files in kubevela/catalog. Edit them there, not here. -->

<div className="addon-logo">

![postgrest logo](./logo.jpg)

</div>

:::caution Experimental
This addon is in the catalog's experimental registry: enable it with `vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/` first.
:::

PostgREST is a standalone web server that turns your PostgreSQL database directly into a RESTful API. The structural constraints and permissions in the database determine the API endpoints and operations.

<dl className="addon-facts">
<dt>Addon version</dt>
<dd>

1.0.0

</dd>
<dt>Released</dt>
<dd>

2023-06-30

</dd>
<dt>KubeVela</dt>
<dd>

any

</dd>
<dt>Upstream</dt>
<dd>

[https://postgrest.org/en/stable/](https://postgrest.org/en/stable/)

</dd>
<dt>Tags</dt>
<dd>

postgrest

</dd>
<dt>Source</dt>
<dd>

[kubevela/catalog: experimental/addons/postgrest](https://github.com/kubevela/catalog/tree/release/postgrest/1.0.0/experimental/addons/postgrest)

</dd>
</dl>

## Install

### With the CLI

```shell
vela addon enable postgrest
```

Set [parameters](./parameters) as `key=value` on the same command.

```shell
vela addon disable postgrest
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
    - name: postgrest
      type: addon
      properties:
        registry: experimental
        version: "1.0.0"
        properties:
          namespace: "prod"
```

## More

- [Parameters](./parameters): everything `vela addon enable` takes.
- [Guide](./guide): how to use the addon, from its README.
- [Versions](/addons/catalog/postgrest/versions): 1 release of the addon and what each needs.
## Feedback

Found something wrong, or missing something you need? Tell us in kubevela/catalog:

- [Report an issue](https://github.com/kubevela/catalog/issues/new?addon=postgrest&template=addon-bug.yml&title=%5Bpostgrest+1.0.0%5D+&version=1.0.0)
- [Request an enhancement](https://github.com/kubevela/catalog/issues/new?addon=postgrest&template=addon-enhancement.yml&title=%5Bpostgrest+1.0.0%5D+&version=1.0.0)
