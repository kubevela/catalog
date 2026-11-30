## Keys by provider

Create the Secret in the Application's namespace, then name it in `apiKeySecret`. The chart's own names are shown for
the default model; a `kagent/v1alpha1/model` can use any.

| Provider | The Secret holds | Also give |
| --- | --- | --- |
| `OpenAI` | the API key, such as `OPENAI_API_KEY` | `openAI.baseUrl` for an OpenAI-compatible server |
| `Anthropic` | the API key, such as `ANTHROPIC_API_KEY` | |
| `AzureOpenAI` | the resource's API key | `azureOpenAI.endpoint`, `.apiVersion`, and the model's `.deployment` |
| `Gemini` | the API key, such as `GOOGLE_API_KEY` | |
| `Ollama` | nothing: no Secret | `ollama.host` |
| `GeminiVertexAI`, `AnthropicVertexAI` | nothing, with the agent pod's Google identity | `vertexAI.projectID` and `.location` |
| `Bedrock` | nothing with the agent pod's AWS identity, or AWS credentials, named without a key | `bedrock.region` |
| `SAPAICore` | `client_id` and `client_secret`, named without a key | `sapAICore.baseUrl` |
| `Foundry` | the API key | `foundry.deployment` |

For example, Anthropic:

```shell
kubectl -n team-a create secret generic anthropic --from-literal=ANTHROPIC_API_KEY="$ANTHROPIC_API_KEY"
```

```yaml
- name: claude
  type: kagent/v1alpha1/model
  properties:
    provider: Anthropic
    model: claude-sonnet-4-5
    apiKeySecret:
      name: anthropic
      key: ANTHROPIC_API_KEY
```

The agent pod's cloud identity comes from the
[`kagent/v1alpha1/agent-runtime`](/addons/catalog/kagent/definitions/kagent-v1alpha1-agent-runtime) trait on each agent using the model.

kagent 0.10 reads a model, and its Secret, from the agent's own namespace, so each namespace with agents has models of
its own.
