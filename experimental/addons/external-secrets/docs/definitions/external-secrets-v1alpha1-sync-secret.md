External Secrets reads a store again only at an ExternalSecret's next refresh. After rotating a secret in the store,
this step has it read now, and waits until it has, so the steps after it see the new value: restarting what reads it,
for one. It syncs one ExternalSecret by `name`, or without one every ExternalSecret this Application made, or the ones
of them `selector` picks. Each has to be the Application's own: KubeVela refuses a step's change to an object another
Application deployed.

It asks External Secrets through the `force-sync` annotation, recording the step's run and what External Secrets had
synced before, so a retried step waits for the same sync and a rerun of the workflow asks again. While it waits, the
step's message carries External Secrets' own reason when the sync fails, such as a missing key. It fails at once on an
ExternalSecret External Secrets never syncs again: one that refreshes `CreatedOnce`, or `Periodic` with an interval
of 0.

## Example

After the `shop-db` ExternalSecret has synced the new password, the service restarts to read it.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: shop-db
      type: external-secrets/v1alpha1/external-secret
      properties:
        store:
          name: shop-secrets
        data:
          - key: password
            remoteKey: shop/db
            property: password
    - name: shop
      type: webservice
      properties:
        image: ghcr.io/example/shop:1.4.0
  workflow:
    steps:
      - name: secrets
        type: apply-component
        properties:
          component: shop-db
      - name: sync
        type: external-secrets/v1alpha1/sync-secret
        properties:
          name: shop-db
      - name: shop
        type: apply-component
        properties:
          component: shop
```
