---
title: Parameters
sidebar_position: 2
displayed_sidebar: addons
---

import AddonVersion from '@site/src/components/AddonVersion';
import versions from '@site/addons/catalog/spire/versions.json';

<AddonVersion data={versions} current="0.1.0" page="parameters" />

<!-- Generated from the addon's parameter.cue. -->

Set them when you enable the addon, `vela addon enable spire <name>=<value>`, or in VelaUX's addon form.

<div className="addon-param"><div className="addon-param-head"><code>waitForReady</code> <span className="addon-param-type">bool</span> <span className="addon-param-default">default <code>false</code></span></div><div className="addon-param-desc">Have Helm wait, for up to five minutes an attempt, until what the charts install is ready, so that the addon is not reported healthy while SPIRE cannot start. Off by default: KubeVela keeps retrying an install that cannot become ready, each try waiting again, and a corrected upgrade or a disable takes effect only after the tries ahead of it. While it waits, KubeVela installs or upgrades no other chart on the control plane.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>restartOnUpgrade</code> <span className="addon-param-type">bool</span></div><div className="addon-param-desc">Restart SPIRE's pods at each upgrade of the chart, which is each upgrade of the addon that changes what the chart is given. Left unset, it is on with one server replica and off with more, and off with waitForReady. With one replica it is what lets a server that could not start, because of a wrong setting, come back once the setting is corrected: Kubernetes does not replace such a pod of a StatefulSet by itself. With several replicas it would stop all of them at once, where an upgrade otherwise replaces them one at a time and a wrong setting stops only one. With waitForReady, a wait that fails is tried again, and each try would restart the pods again. The replicas are counted from values: when they may come from valuesFrom or from autoscaling, which the addon cannot see, it has to be set. The agents and the CSI driver are restarted with it; workloads keep the identities they hold and reconnect.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>chartRepository</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>https://spiffe.github.io/helm-charts-hardened/</code></span></div><div className="addon-param-desc">Where the two charts, spire-crds and spire, are fetched from by the control plane: a chart repository (https://...) or an OCI registry path that holds both charts (oci://registry/path, giving oci://registry/path/spire). Point it at a mirror when the control plane cannot reach the internet; the images have their own setting, values.global.spire.image.registry.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>chartRepositorySecret</code> <span className="addon-param-type">string</span></div><div className="addon-param-desc">Name of a Secret, in the addon's namespace on the control plane (vela-system), with credentials for chartRepository. For an OCI registry: of type kubernetes.io/basic-auth or kubernetes.io/dockerconfigjson, or Opaque with username and password. For a chart repository (https), also kubernetes.io/tls, or Opaque with a token; a token does not work with an OCI registry.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>clusters</code> <span className="addon-param-type">&#91;&#93;string</span></div><div className="addon-param-desc">Deploy to specified clusters. Leave empty to deploy to all clusters.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>namespace</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>spire-system</code></span></div><div className="addon-param-desc">Namespace of the parts that run on every node and need access to it: the SPIRE agent and the SPIFFE CSI driver. It has to allow privileged pods.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>serverNamespace</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>spire-server</code></span></div><div className="addon-param-desc">Namespace of everything else: the SPIRE server with its signing keys, the controller manager, the OIDC discovery provider and Tornjak. Nothing in it needs access to the node, so it is kept apart from the privileged namespace and held to the restricted Pod Security level. Name the same namespace as namespace to install everything into one, which then has to allow privileged pods.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>createNamespace</code> <span className="addon-param-type">bool</span> <span className="addon-param-default">default <code>true</code></span></div><div className="addon-param-desc">Create the two namespaces, namespace with the privileged Pod Security level and serverNamespace with the restricted one. Turn it off when they are provisioned another way; they then have to exist, with namespace allowing privileged pods, before the addon is enabled.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>trustDomain</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>example.org</code></span></div><div className="addon-param-desc">The SPIFFE trust domain SPIRE issues identities for, the host part of every SPIFFE ID (spiffe://&lt;trustDomain&gt;/...). Choose it before enabling: the server refuses to start with a trust domain other than the one its stored entries were made for, so changing it later means wiping the server's data, which replaces its keys and every identity.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>clusterName</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>example-cluster</code></span></div><div className="addon-param-desc">Name of this cluster as SPIRE knows it. Agents attest to the server with it, and it is available to SPIFFE ID templates as .ClusterName.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>defaultIdentity</code> <span className="addon-param-type">bool</span> <span className="addon-param-default">default <code>true</code></span></div><div className="addon-param-desc">Give every pod that has no identity of its own the ID spiffe://&lt;trustDomain&gt;/ns/&lt;namespace&gt;/sa/&lt;serviceAccount&gt;, or one in the format of identityTemplate. It is a fallback: a component with the spiffe-id trait gets its identity from the trait instead.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>identityTemplate</code> <span className="addon-param-type">string</span></div><div className="addon-param-desc">One format for every SPIFFE ID on the cluster: the default identity and the spiffe-id trait both use it. Go template syntax, with .TrustDomain, .ClusterName, .PodMeta, .PodSpec, .NodeMeta and .NodeSpec. Keep the pod's namespace in it, so that nobody can take an ID from another namespace by what they write in a manifest. Without it the default identity is spiffe://&lt;trustDomain&gt;/ns/&lt;namespace&gt;/sa/&lt;serviceAccount&gt; and the trait's is spiffe://&lt;trustDomain&gt;/ns/&lt;namespace&gt;/app/&lt;application&gt;/component/&lt;component&gt;.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>federation</code> <span className="addon-param-type">object</span> <span className="addon-param-req">required</span></div><div className="addon-param-desc">Trust domains SPIRE federates with, each under a name of your choosing, of lowercase letters, digits, hyphens and dots. Workloads then receive their bundles on request and can verify their identities. Trusting another domain is a decision for the whole SPIRE server, so it is made here and not in an application.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>oidcDiscoveryProvider</code> <span className="addon-param-type">bool</span> <span className="addon-param-default">default <code>false</code></span></div><div className="addon-param-desc">Install the SPIFFE OIDC discovery provider, which lets systems outside the cluster (cloud IAM, Vault) verify JWT-SVIDs.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>jwtIssuer</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>https://oidc-discovery.&lt;trustDomain&gt;</code></span></div><div className="addon-param-desc">Issuer URL put in JWT-SVIDs.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>labels</code> <span className="addon-param-type">object</span></div><div className="addon-param-desc">Labels, in the form Kubernetes accepts for a label's key and value, with a number or true and false taken as their text, put on every object the addon installs: those the two charts render, with the pod templates of their workloads, and those the addon writes itself. For clusters whose admission policies ask for labels on workloads, and for ownership or cost labels; the charts have a setting for the labels of some pods and none for the workloads themselves. Needs KubeVela 1.12.0 or later, whose helmchart component can patch what a chart renders. A label the chart already sets cannot be given another value here, and neither can the Pod Security labels of the namespaces. Three things do not get them: the Jobs the chart runs as Helm hooks at an install or upgrade, which Helm keeps from patches; the two namespaces once they exist, which KubeVela writes only when it creates them; and what the spiffe-id trait creates, which belongs to an application.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>annotations</code> <span className="addon-param-type">object</span></div><div className="addon-param-desc">Annotations, put on the same objects as labels and with the same conditions.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>values</code> <span className="addon-param-type">map&#91;string&#93;any</span></div><div className="addon-param-desc">Extra values for the spire Helm chart (https://github.com/spiffe/helm-charts-hardened/tree/main/charts/spire). They are merged with the values the parameters above produce: a value here replaces one from a parameter left at its default, and enabling fails if it contradicts a parameter that was set, or one of the settings the addon owns: Tornjak, the default identity's format, the controller manager's class, the namespaces and their layout, and, with Tornjak, the server's name.</div></div>

<details>
<summary><code>tornjak</code> (13) Tornjak, a web UI for the SPIRE server: browse agents and identities, and create registration entries.</summary>

<div className="addon-param"><div className="addon-param-head"><code>enabled</code> <span className="addon-param-type">bool</span> <span className="addon-param-default">default <code>false</code></span></div><div className="addon-param-desc">Install Tornjak: its backend beside the SPIRE server and its frontend, on every cluster SPIRE is installed on. The backend has no access control of its own: whatever reaches it can read and change what SPIRE issues. A NetworkPolicy installed with it closes the backend to every pod, on a cluster whose network plugin enforces NetworkPolicies and port ranges; a port-forward still reaches it. Use it to explore, not in production.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>apiServerURL</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>http://localhost:10000</code></span></div><div className="addon-param-desc">URL the browser reaches the Tornjak backend at, without a sign-in. The default suits a port-forward of the backend to local port 10000. It has to be a forward of your own: no pod, Ingress or load balancer is let through to the backend. Not used with auth.</div></div>

<details>
<summary><code>auth</code> (11) Put Tornjak behind a sign-in with an OIDC provider such as Okta, Keycloak, Entra ID or Dex. An oauth2-proxy then serves the frontend and the backend on one host to signed-in users only, and a NetworkPolicy lets nothing else in the cluster reach the backend. Without it, the addon creates no Ingress, and Tornjak is reached from outside the cluster with a port-forward; inside it, the frontend's Service answers any pod, and the backend none.</summary>

<div className="addon-param"><div className="addon-param-head"><code>issuerURL</code> <span className="addon-param-type">string</span> <span className="addon-param-req">required</span></div><div className="addon-param-desc">Issuer URL of the OIDC provider. For Okta, https://&lt;org&gt;.okta.com or https://&lt;org&gt;.okta.com/oauth2/default.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>clientID</code> <span className="addon-param-type">string</span> <span className="addon-param-req">required</span></div><div className="addon-param-desc">Client ID of the web application registered with the provider. Its redirect URI is https://&lt;host&gt;/oauth2/callback.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>secretName</code> <span className="addon-param-type">string</span> <span className="addon-param-req">required</span></div><div className="addon-param-desc">Name of a Secret, in serverNamespace, with the keys client-secret (the application's client secret) and cookie-secret (16, 24 or 32 random bytes that encrypt the session cookie). Create it before enabling.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>host</code> <span className="addon-param-type">string</span> <span className="addon-param-req">required</span></div><div className="addon-param-desc">Hostname Tornjak is served at, such as tornjak.acme.io. An Ingress is created for it.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>ingressClassName</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>the cluster's default class</code></span></div><div className="addon-param-desc">Class of that Ingress.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>tlsSecretName</code> <span className="addon-param-type">string</span></div><div className="addon-param-desc">Name of a TLS Secret for the host, in the same namespace. Without it the ingress controller's default certificate is served.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>emailDomains</code> <span className="addon-param-type">&#91;&#93;string</span></div><div className="addon-param-desc">Email domains allowed to sign in, such as acme.io. Set this, allowedGroups, or both: everyone who signs in gets all of Tornjak, so who that is has to be said. ["*"] allows every user the provider authenticates.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>allowedGroups</code> <span className="addon-param-type">&#91;&#93;string</span></div><div className="addon-param-desc">Groups allowed to sign in; a user needs one of them. The provider has to put a groups claim in the ID token, which with Okta means a groups claim on the application and groups in scope.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>scope</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>openid email profile</code></span></div><div className="addon-param-desc">OIDC scopes requested at sign-in.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>extraArgs</code> <span className="addon-param-type">&#91;&#93;string</span></div><div className="addon-param-desc">Extra oauth2-proxy flags, such as --oidc-groups-claim=roles.</div></div>
<div className="addon-param"><div className="addon-param-head"><code>image</code> <span className="addon-param-type">string</span> <span className="addon-param-default">default <code>quay.io/oauth2-proxy/oauth2-proxy:v7.15.6</code></span></div><div className="addon-param-desc">The oauth2-proxy image. Point it at your own registry if the cluster cannot pull from quay.io.</div></div>

</details>


</details>


<details>
<summary><code>postRender</code> (4) Patches for what the charts render, one set for each chart, handed as they are to the postRender option of KubeVela's helmchart component: kustomize patches, a CUE template, or both. See that component's documentation for their form. Needs KubeVela 1.12.0 or later. It is for what neither a parameter nor values can reach, and what it changes the addon does not check: a patch can undo the namespaces, the security contexts or the Tornjak policy the parameters set up, and one that names an object can stop matching when the chart's version changes. A CUE template cannot be given for a chart together with labels or annotations, which use that place themselves; put them in the template, or patch with kustomize.</summary>


<details>
<summary><code>spire</code> (2) For the spire chart.</summary>

<div className="addon-param"><div className="addon-param-head"><code>kustomize</code> <span className="addon-param-type">map&#91;string&#93;any</span></div><div className="addon-param-desc"></div></div>

<details>
<summary><code>cue</code> (1)</summary>

<div className="addon-param"><div className="addon-param-head"><code>template</code> <span className="addon-param-type">string</span> <span className="addon-param-req">required</span></div><div className="addon-param-desc"></div></div>

</details>


</details>


<details>
<summary><code>crds</code> (2) For the spire-crds chart.</summary>

<div className="addon-param"><div className="addon-param-head"><code>kustomize</code> <span className="addon-param-type">map&#91;string&#93;any</span></div><div className="addon-param-desc"></div></div>

<details>
<summary><code>cue</code> (1)</summary>

<div className="addon-param"><div className="addon-param-head"><code>template</code> <span className="addon-param-type">string</span> <span className="addon-param-req">required</span></div><div className="addon-param-desc"></div></div>

</details>


</details>


</details>


<details>
<summary><code>valuesFrom[]</code> (4) Values for the spire Helm chart read from Secrets or ConfigMaps, for what must not be written into the addon's parameters, such as a database password. Each is in the addon's namespace on the control plane, vela-system, and holds chart values as YAML under the key values.yaml unless key names another. Later entries override earlier ones, and values overrides them all, as do the settings the addon owns, which a Secret therefore cannot change.</summary>

<div className="addon-param"><div className="addon-param-head"><code>kind</code> <span className="addon-param-type">Secret or ConfigMap</span> <span className="addon-param-req">required</span></div><div className="addon-param-desc"></div></div>
<div className="addon-param"><div className="addon-param-head"><code>name</code> <span className="addon-param-type">string</span> <span className="addon-param-req">required</span></div><div className="addon-param-desc"></div></div>
<div className="addon-param"><div className="addon-param-head"><code>key</code> <span className="addon-param-type">string</span></div><div className="addon-param-desc"></div></div>
<div className="addon-param"><div className="addon-param-head"><code>optional</code> <span className="addon-param-type">bool</span></div><div className="addon-param-desc">Do not fail when it, or the key, is missing.</div></div>

</details>

