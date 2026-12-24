## Example

A runtime for every namespace, from an approved image, preferred over KServe's own for scikit-learn 1:

```yaml
    - name: approved-sklearn
      type: kserve/v1alpha1/serving-runtime
      properties:
        scope: cluster
        image: registry.example.com/kserve/sklearnserver:v0.21.0
        formats: [{name: sklearn, version: "1", priority: 2}]
        protocols: [v1, v2]
        args: ["--model_name={{.Name}}", "--model_dir=/mnt/models", "--http_port=8080"]
```

A model takes it by format, or names it with `runtime: approved-sklearn`. KServe writes no status on a runtime, so the
component has no health: its message says what it serves.
