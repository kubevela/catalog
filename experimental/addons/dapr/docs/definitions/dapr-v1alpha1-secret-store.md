A Dapr secret store Component: where apps read secrets through their sidecars, and where other Components'
references look when they name it in `secretStore`. `type` picks the store, without the `secretstores.` prefix, and
`metadata` takes its fields, typed from components-contrib's schema for every stable and beta store. The store's own
credentials, such as Vault's token, take only a reference to a Kubernetes Secret.

Every namespace has Dapr's built-in `kubernetes` store without a Component; write one only to scope it or set its
fields.

## Example

A Vault store, its token from a Secret, and a state store whose password lives in Vault.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-secrets
  namespace: shop
spec:
  components:
    - name: vault
      type: dapr/v1alpha1/secret-store
      properties:
        type: hashicorp.vault
        metadata:
          vaultAddr: https://vault.example.com:8200
          vaultToken:
            name: vault-token
            key: token
    - name: orders-state
      type: dapr/v1alpha1/state-store
      properties:
        type: redis
        metadata:
          redisHost: redis-master.shop.svc:6379
        secretRefs:
          redisPassword:
            name: shop-redis
            key: password
        secretStore: vault
```

With `secretStore: vault`, the reference's `name` is the Vault secret and `key` the key in it.
