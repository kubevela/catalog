A store says where secrets come from and how External Secrets signs in there. Every ExternalSecret, `secret-env`
trait and PushSecret names one. `scope: namespace` (the default) makes a SecretStore, which only the namespace's own
ExternalSecrets can use; `scope: cluster` makes a ClusterSecretStore, which every namespace can, or the ones
`allowedNamespaces` lets.

`provider` takes one backend, under its name as in External Secrets' own `spec.provider`, with that provider's
settings: `provider: aws: {...}`. VelaUX offers the common ones first (`aws`, `azurekv`, `gcpsm`, `vault`,
`openBao`, `kubernetes`, `onepasswordSDK`) and every other provider External Secrets supports under More. A store
takes exactly one.

Where the provider signs in with a key or token rather than a workload identity, keep it in an
`external-secrets-credentials` Config and name it in `credentials`, with its type. The store then points the
provider's secret references at that Config's keys, so no credential is ever written into the Application. A
provider's own `secretRef` fields still work, naming any Secret you keep yourself; the store refuses a credential
typed in as a value.

The store's status shows whether External Secrets could reach the provider with what it was given, and its message
says why not.

## Examples

### A namespace's store, reading another namespace on the same cluster

Shop's ExternalSecrets read Secrets in `platform-secrets` through the `eso-reader` ServiceAccount, which needs a Role
there letting it get Secrets. The cluster's own CA comes from the `kube-root-ca.crt` ConfigMap every namespace has.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-secrets
  namespace: shop
spec:
  components:
    - name: shop-secrets
      type: external-secrets/v1alpha1/store
      properties:
        provider:
          kubernetes:
            remoteNamespace: platform-secrets
            server:
              caProvider:
                type: ConfigMap
                name: kube-root-ca.crt
                key: ca.crt
            auth:
              serviceAccount:
                name: eso-reader
```

### A cluster store on AWS Secrets Manager, signing in with a Config

Every namespace labelled `team: shop` can read from AWS Secrets Manager in `eu-west-1`, with the access key held in the
`aws-eso` Config in `vela-system`, made from the `external-secrets-credentials` template with type `aws-access-key`.
Where the cluster has IRSA, the addon's `podIdentity` does without the Config.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: platform-secrets
  namespace: vela-system
spec:
  components:
    - name: aws
      type: external-secrets/v1alpha1/store
      properties:
        scope: cluster
        provider:
          aws:
            service: SecretsManager
            region: eu-west-1
        credentials:
          name: aws-eso
          type: aws-access-key
        allowedNamespaces:
          selector:
            team: shop
```
