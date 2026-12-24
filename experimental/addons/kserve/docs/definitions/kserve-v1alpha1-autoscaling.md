## Example

```yaml
      traits:
        - type: kserve/v1alpha1/autoscaling
          properties: {minReplicas: 1, maxReplicas: 3, metric: cpu, target: 70}
```

The bounds replace the component's `replicas`. In Standard mode KServe scales with a HorizontalPodAutoscaler on `cpu`
or `memory`, never below one replica; in Knative mode on `concurrency` or `rps`, and to zero with `minReplicas: 0`.
