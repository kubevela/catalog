## Example

One endpoint on the Gateway `ai` for the model `chat`: three in four requests to OpenAI, one to Azure OpenAI, and the
Llama model in the cluster when neither has a healthy endpoint. Each request's total tokens are recorded under
`llm_total_token`.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: chat
  namespace: ai
spec:
  components:
    - name: chat
      type: agent-router/v1alpha1/ai-route
      properties:
        gateway: ai
        models:
          - name: chat
            backends:
              - name: openai
                model: gpt-4o-mini
                weight: 3
              - name: azure
                model: gpt-4o-mini
                weight: 1
              - name: local
                model: llama-3.1-8b
                priority: 1
        tokenCosts:
          - key: llm_total_token
            type: TotalToken
```

Apps call it as they would OpenAI, with the model's name:

```shell
curl http://<gateway address>/v1/chat/completions -H 'Content-Type: application/json' \
  -d '{"model": "chat", "messages": [{"role": "user", "content": "Hello"}]}'
```
