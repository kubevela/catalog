## Example

Needs the addon enabled with `llm=true`, and a Gateway API implementation with a Gateway running.

```yaml
    - name: qwen
      type: kserve/v1alpha1/llm-inference-service
      properties:
        model:
          uri: hf://Qwen/Qwen2.5-0.5B-Instruct
          name: qwen
        env:
          - name: HF_TOKEN
            secretRef: {name: hf-token, key: token}
      traits:
        - type: kserve/v1alpha1/accelerator
          properties: {count: 1}
```

The model is served at the `url` in its details with an OpenAI-compatible API: `POST <url>/v1/chat/completions`
with `"model": "qwen"`. Its message names the first part that isn't ready, such as `RouterReady: <reason>: <message>`, and
its details carry the URL and the presets KServe applied.
