A Volcano CronJob runs a Volcano Job on a schedule, with the same tasks, plugins and policies as
`volcano/v1alpha1/job`. Each run is gang-scheduled in its queue. The component is healthy while a run is under way or
the last one succeeded, and not healthy when the last run didn't succeed; its status says when each last ran.

## Example

A nightly training run at two in the morning, Dublin time, skipped if the night before is still going.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: nightly-train
  namespace: research
spec:
  components:
    - name: nightly-train
      type: volcano/v1alpha1/cron-job
      properties:
        schedule: 0 2 * * *
        timeZone: Europe/Dublin
        concurrencyPolicy: Forbid
        queue: research
        plugins:
          pytorch: {}
        tasks:
          - name: master
            image: ghcr.io/example/trainer:2.3
            args: ["--epochs", "10"]
            gpu: 1
          - name: worker
            replicas: 3
            image: ghcr.io/example/trainer:2.3
            args: ["--epochs", "10"]
            gpu: 1
```
