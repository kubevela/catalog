---
title: sample/v1alpha1/worker
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/sample/versions.json';

<AddonVersion data={versions} current="1.0.0" page="definitions/sample-v1alpha1-worker" />

<!-- Generated from the definition. -->

**Type:** component. **From:** the [sample](/addons/catalog/sample/) addon.

Runs a sample worker as a Job.

**Use it as** `sample/v1alpha1/worker`: a member of the [`sample/v1alpha1`](../api/sample-v1alpha1.md) API line of the `sample` crate. Write the full type in an Application; KubeVela refuses a bare `worker`, and the installed name `sample-v1alpha1-worker`. See [Type rules](/docs/next/platform-engineers/crate/crate-install#type-rules).

```yaml
components:
  - name: worker
    type: sample/v1alpha1/worker
```

## Parameters

<div className="addon-param"><div className="addon-param-head"><code>image</code> <span className="addon-param-type">string</span> <span className="addon-param-req">required</span></div><div className="addon-param-desc">Image to run</div></div>

## Retries

The worker sets no `backoffLimit`, so a failed Job is retried as Kubernetes does by default, up to six times.

