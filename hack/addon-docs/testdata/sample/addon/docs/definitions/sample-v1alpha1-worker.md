## Retries

The worker sets no `backoffLimit`, so a failed Job is retried as Kubernetes does by default, up to six times.
