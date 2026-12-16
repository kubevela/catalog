---
title: Parameters
sidebar_position: 2
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/vela-workflow/versions.json';

<AddonVersion data={versions} current="0.8.0" page="parameters" />

<!-- Generated from the addon's parameter.cue. -->

Set them when you enable the addon, `vela addon enable vela-workflow <name>=<value>`, or in VelaUX's addon form.

<div className="addon-param"><div className="addon-param-head"><code>image</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>oamdev/vela-workflow</code></span></div><div className="addon-param-desc"></div></div>
<div className="addon-param"><div className="addon-param-head"><code>version</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>0.8.0</code></span></div><div className="addon-param-desc"></div></div>
<div className="addon-param"><div className="addon-param-head"><code>imagePullPolicy</code> <span className="addon-param-type">IfNotPresent or Never or Always</span> <span className="addon-param-default">default <code>IfNotPresent</code></span></div><div className="addon-param-desc"></div></div>
<div className="addon-param"><div className="addon-param-head"><code>concurrentReconciles</code> <span className="addon-param-type">int</span> <span className="addon-param-default">default <code>4</code></span></div><div className="addon-param-desc"></div></div>
<div className="addon-param"><div className="addon-param-head"><code>kubeQPS</code> <span className="addon-param-type">int</span> <span className="addon-param-default">default <code>50</code></span></div><div className="addon-param-desc"></div></div>
<div className="addon-param"><div className="addon-param-head"><code>kubeBurst</code> <span className="addon-param-type">int</span> <span className="addon-param-default">default <code>100</code></span></div><div className="addon-param-desc"></div></div>
<div className="addon-param"><div className="addon-param-head"><code>maxWorkflowWaitBackoffTime</code> <span className="addon-param-type">int</span> <span className="addon-param-default">default <code>60</code></span></div><div className="addon-param-desc"></div></div>
<div className="addon-param"><div className="addon-param-head"><code>maxWorkflowFailedBackoffTime</code> <span className="addon-param-type">int</span> <span className="addon-param-default">default <code>300</code></span></div><div className="addon-param-desc"></div></div>
<div className="addon-param"><div className="addon-param-head"><code>maxWorkflowStepErrorRetryTimes</code> <span className="addon-param-type">int</span> <span className="addon-param-default">default <code>10</code></span></div><div className="addon-param-desc"></div></div>
<div className="addon-param"><div className="addon-param-head"><code>enableCueExpVariable</code> <span className="addon-param-type">bool</span> <span className="addon-param-default">default <code>true</code></span></div><div className="addon-param-desc">Inject the CUE_EXPERIMENT env var (evalv3=0,keepvalidators=0) into the controller to disable experimental CUE features during the v0.14.x migration window</div></div>
<div className="addon-param"><div className="addon-param-head"><code>forEachMaxItems</code> <span className="addon-param-type">int</span> <span className="addon-param-default">default <code>50</code></span></div><div className="addon-param-desc">The max number of items a forEach step may iterate, greater than 0</div></div>
<div className="addon-param"><div className="addon-param-head"><code>enableCelExpressions</code> <span className="addon-param-type">bool</span> <span className="addon-param-default">default <code>false</code></span></div><div className="addon-param-desc">Let a WorkflowRun annotated workflowrun.oam.dev/cel-expressions: "true" use $( ) expressions in step properties, forEach items and if conditions</div></div>
<div className="addon-param"><div className="addon-param-head"><code>httpMaxTimeout</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>60s</code></span></div><div className="addon-param-desc">The longest timeout a workflow HTTP request may set, as a Go duration with a unit greater than 0 (for example 60s)</div></div>
<div className="addon-param"><div className="addon-param-head"><code>httpMaxResponseBytes</code> <span className="addon-param-type">int</span> <span className="addon-param-default">default <code>1048576</code></span></div><div className="addon-param-desc">The largest response body a workflow HTTP request may read, in bytes, greater than 0</div></div>

<details>
<summary><code>resources</code> (4)</summary>


<details>
<summary><code>requests</code> (2)</summary>

<div className="addon-param"><div className="addon-param-head"><code>cpu</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>50m</code></span></div><div className="addon-param-desc"></div></div>
<div className="addon-param"><div className="addon-param-head"><code>memory</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>20Mi</code></span></div><div className="addon-param-desc"></div></div>

</details>


<details>
<summary><code>limits</code> (2)</summary>

<div className="addon-param"><div className="addon-param-head"><code>cpu</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>500m</code></span></div><div className="addon-param-desc"></div></div>
<div className="addon-param"><div className="addon-param-head"><code>memory</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>1Gi</code></span></div><div className="addon-param-desc"></div></div>

</details>


</details>

