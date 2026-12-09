## Example

One NVIDIA GPU, on the nodes of a tainted GPU pool:

```yaml
      traits:
        - type: kserve/v1alpha1/accelerator
          properties:
            count: 1
            nodeSelector: {node.kubernetes.io/instance-type: g5.xlarge}
            tolerations:
              - {key: nvidia.com/gpu, operator: Exists, effect: NoSchedule}
```

On an InferenceService the devices go on the model's container; on an LLMInferenceService, on its `main` container.
The device plugin for the resource (NVIDIA's, AMD's, Intel's) must be running on those nodes.
