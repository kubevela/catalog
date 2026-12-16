---
title: spiffe-workload-api
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/spire/versions.json';

<AddonVersion data={versions} current="0.1.0" page="definitions/spiffe-workload-api" />

<!-- Generated from the definition. -->

**Type:** trait. **From:** the [spire](/addons/catalog/spire/) addon.

Mount the SPIFFE Workload API socket into the component's containers, for software that fetches its own SVIDs with a SPIFFE library, Envoy SDS or the spire-agent CLI.

[See an example](https://raw.githubusercontent.com/kubevela/catalog/master/examples/spire/workload-api.yaml).

## Parameters

<div className="addon-param"><div className="addon-param-head"><code>mountPath</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>/spiffe-workload-api</code></span></div><div className="addon-param-desc">Directory the socket is mounted in. The socket is the file spire-agent.sock in it.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>containers</code> <span className="addon-param-type">&#91;&#93;string</span> <span className="addon-param-default">default <code>the component's first container</code></span></div><div className="addon-param-desc">Names of the containers that get the socket. Each has to be a container of the component.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>env</code> <span className="addon-param-type">bool</span> <span className="addon-param-default">default <code>true</code></span></div><div className="addon-param-desc">Set SPIFFE_ENDPOINT_SOCKET in those containers, which the SPIFFE libraries read to find the socket.</div></div>
