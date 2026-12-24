Reads secrets from a store straight into a workload: the trait makes an ExternalSecret beside it, named
`<component>-secret-env`, and points the workload's containers at the Secret it keeps. With `mount: env` (the default)
each key becomes an environment variable; with `mount: volume` each becomes a file under `path`. `containers` limits
it to the containers named.

It works on Deployments, StatefulSets, DaemonSets, Jobs and CronJobs. Pods start only once the Secret exists, so a
first deploy waits for External Secrets to sync. An environment variable doesn't change in a running pod: a rotated
secret reaches it on the next rollout, while a mounted file follows within a minute or so.

## Example

`DB_USER` and `DB_PASSWORD` come from the `shop/db` secret in the store.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: shop
      type: webservice
      properties:
        image: ghcr.io/example/shop:1.4.0
      traits:
        - type: external-secrets/v1alpha1/secret-env
          properties:
            store:
              name: shop-secrets
            data:
              - key: DB_USER
                remoteKey: shop/db
                property: username
              - key: DB_PASSWORD
                remoteKey: shop/db
                property: password
```
