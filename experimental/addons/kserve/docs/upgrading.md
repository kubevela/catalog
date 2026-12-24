This is the addon's first version, so there is no earlier KServe addon to upgrade from. Later versions that pin a new KServe add a
check here, refusing a downgrade below the version you run.

## Moving from model-serving

The `model-serving` addon runs Seldon Core v1 with Ambassador. It doesn't install on any Kubernetes a KubeVela 1.12 hub
runs on, and Seldon's `SeldonDeployment` has no KServe equivalent to upgrade into, so there is no upgrade path: KServe
is a new addon, and the two can run side by side while you move, since their CRDs differ.

A `model-serving` component:

```yaml
    - name: iris
      type: model-serving
      properties:
        predictors:
          - name: default
            graph:
              name: classifier
              implementation: sklearn
              modelUri: s3://models/iris
```

becomes:

```yaml
    - name: iris
      type: kserve/v1alpha1/inference-service
      properties:
        modelFormat: sklearn
        storageUri: s3://models/iris
```

A Seldon inference graph of several steps has no one-component equivalent; KServe's InferenceGraph is planned for a
later version of the addon.
