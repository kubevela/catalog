---
title: sample-xrd
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/sample/versions.json';

<AddonVersion data={versions} current="1.0.0" page="definitions/sample-xrd" />

<!-- Generated from the definition. -->

**Type:** component. **From:** the [sample](/addons/catalog/sample/) addon. The addon installs one of these, depending on how it is enabled.


Pick the variant that matches the `major` you enabled the addon with.


## Sample 1

**Installed for** <span className="badge badge--info">Sample 1</span>: the addon installs this definition only when `parameter.major == 1`; otherwise it isn't on the cluster.

Defines a composite API for major 1.

### Parameters

<div className="addon-param"><div className="addon-param-head"><code>group</code> <span className="addon-param-type">string</span> <span className="addon-param-req">required</span></div><div className="addon-param-desc">The API group</div></div>
<div className="addon-param"><div className="addon-param-head"><code>claimNames</code> <span className="addon-param-type">&#91;&#93;string</span></div><div className="addon-param-desc">Claim names (major 1 only)</div></div>

## Sample 2

**Installed for** <span className="badge badge--info">Sample 2</span>: the addon installs this definition only when `parameter.major == 2`; otherwise it isn't on the cluster.

Defines a composite API for major 2.

### Parameters

<div className="addon-param"><div className="addon-param-head"><code>group</code> <span className="addon-param-type">string</span> <span className="addon-param-req">required</span></div><div className="addon-param-desc">The API group</div></div>
<div className="addon-param"><div className="addon-param-head"><code>scope</code> <span className="addon-param-type">Namespaced or Cluster</span> <span className="addon-param-default">default <code>Namespaced</code></span></div><div className="addon-param-desc">Scope of the API (major 2)</div></div>
