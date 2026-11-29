---
title: sample-tag
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/sample/versions.json';

<AddonVersion data={versions} current="1.0.0" page="definitions/sample-tag" />

<!-- Generated from the definition. -->

**Type:** trait. **From:** the [sample](/addons/catalog/sample/) addon.

Adds a tag label to the component's workload.

:::warning Deprecated
This definition is deprecated, and may be removed in a later version of the addon.
:::

VelaUX doesn't offer this definition: use it from an Application's YAML or the CLI.

Also called `tag`.

[See an example](https://example.com/sample-tag.yaml).

## Parameters

<div className="addon-param"><div className="addon-param-head"><code>tag</code> <span className="addon-param-type">string</span> <span className="addon-param-req">required</span></div><div className="addon-param-desc">Tag to add</div></div>
