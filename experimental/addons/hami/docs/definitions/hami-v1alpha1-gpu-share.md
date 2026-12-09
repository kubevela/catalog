---
placement: after
---

## A training job on two whole cards, and serving beside it

A job that wants two cards to itself asks for all of each card's memory and compute, so nothing else shares them; a
serving component next to it takes a slice, on A100s only, packed onto as few cards as it fits.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: research
  namespace: ml
spec:
  components:
    - name: train
      type: task
      properties:
        image: ghcr.io/example/trainer:1.4
      traits:
        - type: hami/v1alpha1/gpu-share
          properties:
            gpus: 2
            memoryPercent: 100
            cores: 100
    - name: serve
      type: webservice
      properties:
        image: ghcr.io/example/serve:1.4
      traits:
        - type: hami/v1alpha1/gpu-share
          properties:
            memory: 4096
            cores: 20
            gpuTypes: [A100]
            gpuPolicy: binpack
```
