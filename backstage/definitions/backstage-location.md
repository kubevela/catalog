---
title: backstage-location
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/backstage/versions.json';

<AddonVersion data={versions} current="1.2.0" page="definitions/backstage-location" />

<!-- Generated from the definition. -->

**Type:** trait. **From:** the [backstage](/addons/catalog/backstage/) addon.

Mark backstage location entity to help better integration.

[See an example](https://raw.githubusercontent.com/kubevela/catalog/master/examples/backstage/app-location.yaml).

## Parameters

<div className="addon-param"><div className="addon-param-head"><code>type</code> <span className="addon-param-type">string</span></div><div className="addon-param-desc">Specify the type of this backstage location</div></div>
<div className="addon-param"><div className="addon-param-head"><code>system</code> <span className="addon-param-type">string</span></div><div className="addon-param-desc">Specify the system of this backstage location</div></div>
<div className="addon-param"><div className="addon-param-head"><code>targets</code> <span className="addon-param-type">&#91;&#93;string</span></div><div className="addon-param-desc">Specify the targets of this backstage location</div></div>
