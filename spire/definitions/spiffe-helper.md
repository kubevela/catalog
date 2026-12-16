---
title: spiffe-helper
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/spire/versions.json';

<AddonVersion data={versions} current="0.1.0" page="definitions/spiffe-helper" />

<!-- Generated from the definition. -->

**Type:** trait. **From:** the [spire](/addons/catalog/spire/) addon.

Write the component's X.509 SVID, private key and trust bundle to files and keep them renewed, for software that reads certificates from disk rather than speaking the SPIFFE Workload API.

[See an example](https://raw.githubusercontent.com/kubevela/catalog/master/examples/spire/mtls.yaml).

## Parameters

<div className="addon-param"><div className="addon-param-head"><code>mountPath</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>/var/run/secrets/spiffe</code></span></div><div className="addon-param-desc">Directory the files are mounted in, read-only, in the component's containers.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>containers</code> <span className="addon-param-type">&#91;&#93;string</span> <span className="addon-param-default">default <code>the component's first container</code></span></div><div className="addon-param-desc">Names of the containers that get the files. Each has to be a container of the component.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>certFileName</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>tls.crt</code></span></div><div className="addon-param-desc">File name of the X.509 SVID: the certificate and its intermediates, PEM.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>keyFileName</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>tls.key</code></span></div><div className="addon-param-desc">File name of the SVID's private key, PEM.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>bundleFileName</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>ca.crt</code></span></div><div className="addon-param-desc">File name of the trust bundle: the CA certificates that verify peers, PEM.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>includeFederatedDomains</code> <span className="addon-param-type">bool</span> <span className="addon-param-default">default <code>false</code></span></div><div className="addon-param-desc">Put the bundles of federated trust domains in the trust bundle file too. Pair it with federatesWith on the spiffe-id trait.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>jwtBundleFileName</code> <span className="addon-param-type">string</span></div><div className="addon-param-desc">File name to write the JWT bundle (JWKS) to. Not written by default.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>certFileMode</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>0644</code></span></div><div className="addon-param-desc">Mode of the certificate, bundle and JWT bundle files, octal.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>keyFileMode</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>0644</code></span></div><div className="addon-param-desc">Mode of the private key file and of JWT SVID files, octal. The default lets a container running as any user read it; the volume is in memory and only the containers named above mount it. Tighten it when the helper and the component run as the same user.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>runAsUser</code> <span className="addon-param-type">int</span> <span className="addon-param-default">default <code>65532</code></span></div><div className="addon-param-desc">User and group the helper containers run as. Any user but root; the files it writes are readable by others through certFileMode and keyFileMode.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>image</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>ghcr.io/spiffe/spiffe-helper:0.12.4</code></span></div><div className="addon-param-desc">The spiffe-helper image.</div></div>

<details>
<summary><code>jwtSVIDs[]</code> (2) JWT SVIDs to write as well, one file per audience.</summary>

<div className="addon-param"><div className="addon-param-head"><code>audience</code> <span className="addon-param-type">string</span> <span className="addon-param-req">required</span></div><div className="addon-param-desc">Audience the token is for.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>fileName</code> <span className="addon-param-type">string</span> <span className="addon-param-req">required</span></div><div className="addon-param-desc">File name of the token.</div></div>

</details>


<details>
<summary><code>resources</code> (2) Resource requests and limits of the helper containers.</summary>

<div className="addon-param"><div className="addon-param-head"><code>requests</code> <span className="addon-param-type">map&#91;string&#93;string</span></div><div className="addon-param-desc"></div></div>
<div className="addon-param"><div className="addon-param-head"><code>limits</code> <span className="addon-param-type">map&#91;string&#93;string</span></div><div className="addon-param-desc"></div></div>

</details>

