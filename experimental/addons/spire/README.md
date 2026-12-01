# spire

## Why SPIRE

Services prove who they are to each other with secrets: API keys, passwords, long-lived certificates. Someone has
to create each one, deliver it, rotate it, and find every copy when it leaks.

[SPIFFE](https://spiffe.io) replaces those with an identity the platform issues. Each workload gets a name, a URI
such as `spiffe://prod.acme.io/ns/shop/app/payments/component/ledger`, in a short-lived X.509 certificate or JWT
called an SVID. [SPIRE](https://github.com/spiffe/spire) is the implementation: an agent on every node works out
which pod is asking, by what Kubernetes says about it rather than by anything the pod presents, and hands it the
SVIDs it is entitled to. They last hours and are renewed automatically, so there is nothing to distribute and
little to steal.

Where it helps:

- **Service-to-service authentication.** Two services verify each other with mutual TLS, with no shared secret
  and no certificates to manage.
- **Getting rid of static cloud and Vault credentials.** A workload presents a JWT-SVID to AWS, GCP, Azure or
  Vault, which verify it through OIDC and hand back short-lived credentials.
- **Identity across clusters and organisations.** Federation lets workloads in separate trust domains verify
  each other without sharing a certificate authority.
- **Authorisation by identity.** A stable, verifiable name for each workload is something policy can be written
  against, where IP addresses and network location are not.

This addon installs SPIRE and adds KubeVela definitions so that an application asks for an identity with a trait,
without anyone writing SPIRE resources by hand.

## What you get

| | |
| --- | --- |
| SPIRE | server, agent, SPIFFE CSI driver and controller manager, on each cluster |
| `spiffe-helper` trait | the certificate, key and trust bundle as files, kept renewed, for software that knows nothing about SPIFFE |
| `spiffe-workload-api` trait | the Workload API socket, for software that speaks SPIFFE itself |
| `spiffe-id` trait | a SPIFFE ID of the component's own, with DNS names, lifetimes and federation |
| `spire-federation` component | trust in another trust domain |
| Optional | the OIDC discovery provider; Tornjak, a web UI, behind your identity provider |

## Prerequisites

- **KubeVela 1.11 or later.**
- **Nodes that allow privileged host access.** The SPIRE agent and the CSI driver run on every node and mount
  host paths. The addon creates its namespace with the `privileged` Pod Security level. If your cluster restricts
  that with an admission policy, exempt the namespace.
- **A default StorageClass.** The server keeps its data on a 1Gi volume. Set another class through `values`
  (`values.global.spire.persistence.storageClass`).
- **Access to the images**, or a mirror of them: the SPIRE images on `ghcr.io`, and, for the features that use
  them, `ghcr.io/spiffe/spiffe-helper` and `quay.io/oauth2-proxy/oauth2-proxy`. See
  [Using a private registry](#using-a-private-registry).
- **A trust domain name.** It is the host part of every SPIFFE ID and is awkward to change later. A DNS name you
  control is the usual choice; it does not have to resolve.

Only for some features:

- Tornjak behind a sign-in: Kubernetes 1.22 or later, an ingress controller, an OIDC application at your identity provider, and a network
  plugin that enforces NetworkPolicies.
- Federation: a bundle endpoint the other side can reach, and theirs reachable from your SPIRE server.

## Install

The addon is in the experimental registry. Add it once:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental
```

Then enable the addon:

```shell
vela addon enable experimental/spire trustDomain=prod.acme.io clusterName=prod-eu
```

Check it:

```shell
vela addon status spire
kubectl -n spire-system get pods     # spire-server-0, and a spire-agent and spiffe-csi-driver pod per node
```

| Parameter | Default | |
| --- | --- | --- |
| `trustDomain` | `example.org` | The host part of every SPIFFE ID. |
| `clusterName` | `example-cluster` | Name of this cluster as SPIRE knows it. |
| `namespace` | `spire-system` | Namespace SPIRE is installed in. |
| `createNamespace` | `true` | Create that namespace. Turn it off when the namespace is provisioned another way. |
| `clusters` | all | Clusters to install on. |
| `defaultIdentity` | `true` | Give pods without an identity of their own `spiffe://<trustDomain>/ns/<namespace>/sa/<serviceAccount>`. |
| `oidcDiscoveryProvider` | `false` | Install the OIDC discovery provider. |
| `jwtIssuer` | `https://oidc-discovery.<trustDomain>` | Issuer URL in JWT-SVIDs. |
| `tornjak.enabled`, `tornjak.auth` | off | Tornjak, and its sign-in. See [Tornjak](#a-web-ui-tornjak). |
| `values` | | Extra values for the [spire chart](https://github.com/spiffe/helm-charts-hardened/tree/main/charts/spire). |

`values` is merged with what the other parameters produce. A value there replaces one from a parameter left at
its default, and enabling fails if it contradicts a parameter you set:

```shell
vela addon enable experimental/spire trustDomain=prod.acme.io values.spire-server.replicaCount=3
```

### What gets installed

In `namespace`, on each cluster, from the [SPIFFE Helm charts](https://github.com/spiffe/helm-charts-hardened):

- `spire-crds` 0.6.1: the `ClusterSPIFFEID`, `ClusterFederatedTrustDomain` and `ClusterStaticEntry` CRDs
- `spire` 0.31.1 (SPIRE 1.16.0): the server with its controller manager, and the agent and CSI driver on every node

On the control plane: the four definitions.

The charts are installed by KubeVela's built-in `helmchart` component, so the addon depends on no other addon.

### Into an existing namespace

If something else provisions your namespaces, create the namespace there, make sure it allows privileged pods,
and tell the addon to leave it alone:

```shell
vela addon enable experimental/spire trustDomain=prod.acme.io namespace=identity createNamespace=false
```

### Using a private registry

```shell
vela addon enable experimental/spire trustDomain=prod.acme.io values.global.spire.image.registry=registry.acme.io
```

That covers the SPIRE images. The two other images are parameters where they are used: `image` on the
`spiffe-helper` trait, and `tornjak.auth.image` for the sign-in proxy.

## Golden paths

A component needs `spiffe-helper` or `spiffe-workload-api` to receive an identity, depending on how its software
consumes it. `spiffe-id` is optional on top: without it the component gets the cluster-wide default ID.

### Mutual TLS between two components, without changing them

Use this when the software reads a certificate and key from files, which is most of it: nginx, Envoy with file
certificates, Postgres, curl, anything with `--cert` and `--key` options.

`spiffe-helper` writes three files to `/var/run/secrets/spiffe` before the container starts, and rewrites them
when SPIRE renews the SVID:

| File | |
| --- | --- |
| `tls.crt` | the component's certificate |
| `tls.key` | its private key |
| `ca.crt` | the CA certificates to verify peers with |

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: payments
spec:
  components:
    - name: ledger
      type: webservice
      properties:
        image: nginx:1.27-alpine
        # nginx reads certificates when it starts or reloads, so reload it now and then.
        cmd: ["sh", "-c", "(while sleep 600; do nginx -s reload; done) & exec nginx -g 'daemon off;'"]
        ports:
          - port: 8443
            expose: true
      traits:
        - type: spiffe-id
          properties:
            # The names clients reach it by, so that they can verify its certificate.
            dnsNames:
              - ledger
              - ledger.{{ .PodMeta.Namespace }}.svc.cluster.local
        - type: spiffe-helper
        - type: storage
          properties:
            configMap:
              - name: ledger-nginx
                mountPath: /etc/nginx/conf.d
                data:
                  default.conf: |
                    server {
                      listen 8443 ssl;
                      ssl_certificate         /var/run/secrets/spiffe/tls.crt;
                      ssl_certificate_key     /var/run/secrets/spiffe/tls.key;
                      ssl_client_certificate  /var/run/secrets/spiffe/ca.crt;
                      ssl_verify_client       on;
                      location / { return 200 "ledger: balance 42\n"; }
                    }
    - name: teller
      type: worker
      properties:
        image: curlimages/curl:8.10.1
        cmd:
          - sh
          - -c
          - |
            cd /var/run/secrets/spiffe
            while true; do
              curl -sS --cert tls.crt --key tls.key --cacert ca.crt https://ledger:8443/
              sleep 5
            done
      traits:
        - type: spiffe-id
        - type: spiffe-helper
```

```shell
$ vela up -f mtls.yaml
$ vela logs payments --component teller
ledger: balance 42
```

`ledger` refuses a client that presents no certificate from the trust domain, and `teller` refuses a server whose
certificate does not match the name it called.

Things to know:

- **The files change.** SVIDs last hours. Software that reads its certificate only at startup has to reload
  periodically, as nginx does above.
- **Any user in the container can read the key** (`keyFileMode: "0644"`), so that images running as a non-root
  user work as they are. The volume is in memory and mounted only in the containers named in `containers`. Set
  `keyFileMode: "0600"` when the component runs as the same user as the helper.
- **This authenticates the trust domain, not a particular peer.** nginx above accepts any workload with an SVID.
  To accept only `teller`, the server has to check the client's SPIFFE ID, which is in the certificate's URI
  name. Envoy and the SPIFFE libraries do that; plain nginx cannot.
- Pick which containers get the files with `containers`, and where with `mountPath`.
- **Not for Jobs.** The helper keeps running to renew the files, so a Job's pod would never complete. A Job that
  needs an identity can use `spiffe-workload-api` and fetch it itself.

### A component that speaks SPIFFE itself

Use this when the software fetches its own SVIDs: a SPIFFE library
([go-spiffe](https://github.com/spiffe/go-spiffe), java-spiffe, py-spiffe), Envoy's SDS, or the `spire-agent`
CLI. They get rotation and peer ID checks for free, and need only the socket.

`spiffe-workload-api` mounts it at `/spiffe-workload-api/spire-agent.sock` and sets `SPIFFE_ENDPOINT_SOCKET`:

```yaml
- name: whoami
  type: worker
  properties:
    image: ghcr.io/spiffe/spire-agent:1.16.0
    cmd: ["/opt/spire/bin/spire-agent", "api", "watch", "-socketPath", "/spiffe-workload-api/spire-agent.sock"]
  traits:
    - type: spiffe-workload-api
    - type: spiffe-id
      properties:
        spiffeIDTemplate: spiffe://{{ .TrustDomain }}/demo/whoami
        ttl: 10m
```

```shell
$ vela logs whoami
SPIFFE ID:		spiffe://prod.acme.io/demo/whoami
SVID Valid Until:	...
```

### Deciding what identity a component gets

`spiffe-id` creates a `ClusterSPIFFEID` for the component's pods.

| Property | |
| --- | --- |
| `spiffeIDTemplate` | The ID. Defaults to `spiffe://<trustDomain>/ns/<namespace>/app/<application>/component/<component>`. A Go template: `.TrustDomain`, `.ClusterName`, `.PodMeta`, `.PodSpec`, `.NodeMeta`. |
| `dnsNames` | DNS names in the certificate, also templates. A server needs the names its clients call it by. |
| `autoPopulateDNSNames` | Add the names of the Services that select the pod. |
| `ttl`, `jwtTTL` | Longest lifetime of the X.509 and JWT SVIDs. |
| `federatesWith` | Trust domains whose bundles the component also receives. |
| `workloadSelectors` | Extra SPIRE selectors, such as `k8s:container-name:app`, to give the identity to some of the pod's containers only. |
| `namespaces` | Namespaces the pods run in, when a topology policy deploys the component somewhere other than the application's namespace. |

It finds the pods by the `app.oam.dev/name` and `app.oam.dev/component` labels, which KubeVela's built-in
component types put on them.

`vela status <app>` shows how many pods the identity selected, and reports the trait unhealthy when SPIRE
rejects an entry.

### Authenticating to a cloud provider or Vault

Use this to replace static cloud credentials. The workload gets a JWT-SVID for an audience; the cloud verifies it
against SPIRE's OIDC discovery document and returns short-lived credentials.

1. Install with the discovery provider, and an issuer URL the cloud can reach over HTTPS:

   ```shell
   vela addon enable experimental/spire trustDomain=prod.acme.io \
     oidcDiscoveryProvider=true jwtIssuer=https://oidc.prod.acme.io
   ```

   Exposing the provider at that URL, with a certificate the cloud trusts, is up to you: an Ingress or Gateway
   through `values.spiffe-oidc-discovery-provider`.
2. Register the issuer with the cloud as an OIDC identity provider, and write the trust policy against the
   token's subject, which is the SPIFFE ID.
3. Have the helper write the token:

   ```yaml
   traits:
     - type: spiffe-id
     - type: spiffe-helper
       properties:
         jwtSVIDs:
           - audience: sts.amazonaws.com
             fileName: aws.jwt
   ```

   The component then finds it at `/var/run/secrets/spiffe/aws.jwt`. For AWS, point
   `AWS_WEB_IDENTITY_TOKEN_FILE` at it and set `AWS_ROLE_ARN`.

### Trusting another trust domain

Use this when workloads in two trust domains, such as two organisations or two clusters with separate SPIRE
servers, have to verify each other.

A `spire-federation` component tells the SPIRE server where the other domain publishes its bundle. A component
that lists the domain in `federatesWith` receives that bundle, and `includeFederatedDomains` adds it to `ca.crt`:

```yaml
components:
  - name: partner
    type: spire-federation
    properties:
      trustDomain: partner.example
      bundleEndpointURL: https://spire.partner.example/bundle
      profile: https_web        # or https_spiffe, with endpointSPIFFEID and trustDomainBundle
  - name: gateway
    type: webservice
    dependsOn: [partner]
    properties:
      image: nginx:1.27-alpine
    traits:
      - type: spiffe-id
        properties:
          federatesWith: [partner.example]
      - type: spiffe-helper
        properties:
          includeFederatedDomains: true
```

The other side has to do the same towards you, and your bundle endpoint has to be reachable from there:
`values.spire-server.federation`.

If SPIRE cannot fetch the other domain's bundle, the component gets **no identity at all**, and with
`spiffe-helper` its pod waits in the init container. `vela status` shows it as an entry failure on `spiffe-id`.

### More than one cluster

The addon installs a separate SPIRE server on each cluster. They share the trust domain name but not their keys,
so by default a workload on one cluster does not trust a workload on another. To change that, either give the
servers a common upstream authority, so that they are one trust domain in fact (`values.spire-server.upstreamAuthority`),
or give each cluster its own trust domain and federate them as above.

Enable the addon per cluster with its own `clusterName`, using `clusters` to pick the cluster.

### Workloads that are not KubeVela applications

What the addon installs is an ordinary SPIRE, so any pod on the cluster can use it: a Deployment applied with
`kubectl`, a Helm chart, an operator's pods. Only the traits need KubeVela; without them you write the few lines
they would have rendered.

With `defaultIdentity` on, every pod is already entitled to
`spiffe://<trustDomain>/ns/<namespace>/sa/<serviceAccount>`. To receive it, the pod mounts the Workload API
socket, which is all the `spiffe-workload-api` trait does:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: api
  namespace: shop
spec:
  selector:
    matchLabels:
      app: api
  template:
    metadata:
      labels:
        app: api
    spec:
      containers:
        - name: api
          image: registry.acme.io/shop/api:1.0
          env:
            - name: SPIFFE_ENDPOINT_SOCKET
              value: unix:///spiffe-workload-api/spire-agent.sock
          volumeMounts:
            - name: spiffe-workload-api
              mountPath: /spiffe-workload-api
              readOnly: true
      volumes:
        - name: spiffe-workload-api
          csi:
            driver: csi.spiffe.io
            readOnly: true
```

For an identity of its own, create the `ClusterSPIFFEID` that the `spiffe-id` trait would have. **It has to
carry the class `vela-spire`**: the controller manager this addon installs ignores a resource without it, and
nothing reports that it was ignored.

```yaml
apiVersion: spire.spiffe.io/v1alpha1
kind: ClusterSPIFFEID
metadata:
  name: shop-api
spec:
  className: vela-spire
  spiffeIDTemplate: spiffe://{{ .TrustDomain }}/shop/api
  podSelector:
    matchLabels:
      app: api
  namespaceSelector:
    matchLabels:
      kubernetes.io/metadata.name: shop
```

The same goes for a `ClusterFederatedTrustDomain` written by hand.

Software that needs certificate files rather than the socket needs the [spiffe-helper](https://github.com/spiffe/spiffe-helper)
init container, sidecar and configuration added to the pod. That is the part the `spiffe-helper` trait saves the
most work on; `vela dry-run` on an application that uses it shows exactly what to add.

### A web UI: Tornjak

[Tornjak](https://github.com/spiffe/tornjak) shows a SPIRE server's agents and identities, and can create
registration entries. `tornjak.enabled=true` adds its backend to the SPIRE server pod and its frontend as a
Deployment, on each cluster; each shows that cluster's server only.

The backend can mint identities and has no access control of its own. The chart's Keycloak settings
(`spire-server.tornjak.config.userManagement`) do not add any: with chart 0.31.1 the backend still answers
requests that carry no token. So the addon puts the sign-in in front of Tornjak instead.

#### Behind your identity provider (Okta, Keycloak, Entra ID, Dex, any OIDC provider)

An [oauth2-proxy](https://oauth2-proxy.github.io/oauth2-proxy/) serves the frontend and the backend on one
hostname to signed-in users only, and a NetworkPolicy lets nothing but the proxy reach the backend.

1. Register a web application with the provider. Its sign-in redirect URI is `https://<host>/oauth2/callback`.
   With Okta that is an OIDC "Web Application" integration; the issuer is `https://<org>.okta.com`, or
   `https://<org>.okta.com/oauth2/default` with the default authorization server.
2. Put its client secret, and a random cookie secret, in a Secret in SPIRE's namespace. If the namespace does
   not exist yet, enable the addon once without Tornjak first.

   ```shell
   kubectl -n spire-system create secret generic tornjak-oidc \
     --from-literal=client-secret=<client secret> \
     --from-literal=cookie-secret=$(openssl rand -hex 16)
   ```
3. Enable:

   ```shell
   vela addon enable experimental/spire trustDomain=prod.acme.io \
     tornjak.enabled=true \
     tornjak.auth.issuerURL=https://acme.okta.com/oauth2/default \
     tornjak.auth.clientID=0oa1b2c3d4 \
     tornjak.auth.secretName=tornjak-oidc \
     tornjak.auth.host=tornjak.acme.io \
     tornjak.auth.ingressClassName=nginx
   ```
4. Point DNS for the host at your ingress controller and open `https://tornjak.acme.io`.

| `tornjak.auth` parameter | Default | |
| --- | --- | --- |
| `issuerURL`, `clientID`, `secretName`, `host` | required | As above. |
| `ingressClassName` | the cluster's default | Class of the Ingress created for `host`. |
| `tlsSecretName` | | TLS Secret for `host`. Without it the ingress controller serves its default certificate. |
| `emailDomains` | `["*"]` | Email domains allowed to sign in. |
| `allowedGroups` | | Groups allowed to sign in. The ID token needs a `groups` claim: with Okta, add a groups claim to the application and `groups` to `scope`. |
| `scope` | `openid email profile` | Scopes requested at sign-in. |
| `extraArgs` | | Extra oauth2-proxy flags. |
| `image` | `quay.io/oauth2-proxy/oauth2-proxy:v7.15.6` | The proxy image. |

Everyone who may sign in gets all of Tornjak, including creating entries: the proxy decides who gets in, not what
they may do. Keep that set small with `allowedGroups` and `emailDomains`.

The NetworkPolicy protects the backend only if the cluster's network plugin enforces NetworkPolicies. Check that
it does: from any other pod, `curl -m 5 http://spire-tornjak-backend.spire-system:10000/` should time out.

NetworkPolicies add up: if another policy selects the SPIRE server pods and allows ports 10000 or 10443, that
traffic is allowed as well. Do not add one that does.

The policy recognises the proxy by a pod label, so a pod in SPIRE's namespace carrying that label would be let
through too. Allow only platform administrators to create pods in that namespace, which its privileged Pod
Security level calls for anyway.

#### Without a sign-in

Without `tornjak.auth`, nothing is exposed outside the cluster and nothing protects the backend inside it:
**every pod in the cluster can reach it.** That is only reasonable on a test cluster. Forward both parts and open
http://localhost:3000:

```shell
kubectl -n spire-system port-forward svc/spire-tornjak-backend 10000:10000 &
kubectl -n spire-system port-forward svc/spire-tornjak-frontend 3000:3000
```

## Operating it

- **See what was issued:** `kubectl get clusterspiffeids` lists identities with the pods each selected.
- **A pod is stuck in `Init` with `spiffe-helper-init`:** SPIRE has no identity for it. Check
  `vela status <app>`, then `kubectl logs -n spire-system spire-server-0 -c spire-controller-manager`.
- **Upgrade or change parameters:** `vela addon upgrade experimental/spire <parameters>`.
- **Disable:** `vela addon disable spire`. It is refused while applications use the definitions. Workloads stop
  receiving identities, and the namespace is kept. The CRDs go too, and with them every `ClusterSPIFFEID`.

## Limits

- `ClusterSPIFFEID` and `ClusterFederatedTrustDomain` are cluster-scoped. Whoever may create Applications with
  these definitions can mint identities in the trust domain, so restrict that as you would the CRDs themselves.
- The definitions use the controller manager class `vela-spire`, which this addon sets. To use them with a SPIRE
  installed another way, pass its class as `className`.
- The server runs as one replica with an embedded database. For high availability, give it an external
  database and more replicas through `values`.

Complete examples are in [examples/spire](https://github.com/kubevela/catalog/tree/master/examples/spire).
