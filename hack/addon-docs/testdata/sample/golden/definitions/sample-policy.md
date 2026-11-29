---
title: sample-policy
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/sample/versions.json';

<AddonVersion data={versions} current="1.0.0" page="definitions/sample-policy" />

<!-- Generated from the definition. -->

Activates only the APIs you list.

**Installed with** <span className="badge badge--info">major=2</span>

The addon installs this definition only when it is enabled with these settings; otherwise it isn't on the cluster.

**Type:** component. **From:** the [sample](/addons/catalog/sample/) addon.

## Parameters

<div className="addon-param"><div className="addon-param-head"><code>activate</code> <span className="addon-param-type">&#91;&#93;string</span></div><div className="addon-param-desc">APIs to activate</div></div>
