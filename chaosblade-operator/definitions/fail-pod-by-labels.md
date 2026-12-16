---
title: fail-pod-by-labels
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/chaosblade-operator/versions.json';

<AddonVersion data={versions} current="1.7.1" page="definitions/fail-pod-by-labels" />

<!-- Generated from the definition. -->

:::danger Doesn't load
KubeVela can't read this definition at addon version 1.7.1, so enabling the addon fails on it:

```
invalid definition spec: json: cannot unmarshal string into Go struct field TraitDefinitionSpec.definitionRef of type common.DefinitionReference
```
:::

