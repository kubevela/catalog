---
title: sample/v1alpha1
sidebar_label: sample/v1alpha1
sidebar_position: 15
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/sample/versions.json';

<AddonVersion data={versions} current="1.0.0" page="api/sample-v1alpha1" />

<!-- Generated from the addon's crates/ and metadata.cue in kubevela/catalog. -->

The `v1alpha1` API line of the `sample` crate, from the sample addon. Applications name its definitions `sample/v1alpha1/<name>`.

**Stability:** alpha.

## Installed when

Whenever the addon is installed.

## Members

| Definition | Kind | Description |
| --- | --- | --- |
| [`sample/v1alpha1/worker`](../definitions/sample-v1alpha1-worker.md) | Component | Runs a sample worker as a Job. |

## Leaving this line

Within a line, a definition only gains optional parameters; anything that would break an Application comes in a new line. When an upgrade or a parameter change leaves this line out, its definitions stay installed, marked deprecated, while Applications use them. Move each Application to another line by changing its `type` and properties: see [Move to a new API line](/docs/next/platform-engineers/crate/crate-install#move-to-a-new-api-line).

