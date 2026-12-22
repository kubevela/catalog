import "vela/test"

_model: {
	definition: "../crates/kagent/v1alpha1/definitions/model"
	context: {name: "gpt", namespace: "team-a"}
}

_openAI: {provider: "OpenAI", model: "gpt-4.1-mini", apiKeySecret: {name: "openai", key: "OPENAI_API_KEY"}}

"an OpenAI model with its key from a Secret": test.#ComponentRender & _model & {
	parameter: _openAI
	expect: output: {
		apiVersion: "kagent.dev/v1alpha2"
		kind:       "ModelConfig"
		metadata: name: "gpt"
		spec: {
			provider:           "OpenAI"
			model:              "gpt-4.1-mini"
			apiKeySecret:       "openai"
			apiKeySecretKey:    "OPENAI_API_KEY"
			apiKeyPassthrough?: _|_
			openAI?:            _|_
		}
	}
}

"OpenAI settings map onto the CR, numbers written as the CR's strings where it takes them": test.#ComponentRender & _model & {
	parameter: _openAI & {openAI: {baseUrl: "https://llm.example.com/v1", organization: "shop", temperature: 0.2, maxTokens: 2048, reasoningEffort: "low"}}
	expect: output: spec: openAI: {baseUrl: "https://llm.example.com/v1", organization: "shop", temperature: "0.2", maxTokens: 2048, reasoningEffort: "low"}
}

"an Anthropic model": test.#ComponentRender & _model & {
	parameter: {provider: "Anthropic", model: "claude-sonnet-4-5", apiKeySecret: {name: "anthropic", key: "ANTHROPIC_API_KEY"}, anthropic: {maxTokens: 4096, temperature: "0.5"}}
	expect: output: spec: {provider: "Anthropic", anthropic: {maxTokens: 4096, temperature: "0.5"}}
}

"an Azure OpenAI model names its endpoint and deployment": test.#ComponentRender & _model & {
	parameter: {
		provider: "AzureOpenAI"
		model:    "gpt-4.1-mini"
		apiKeySecret: {name: "azure", key: "AZURE_KEY"}
		azureOpenAI: {endpoint: "https://shop.openai.azure.com", deployment: "gpt-4-1-mini", apiVersion: "2024-10-21"}
	}
	expect: output: spec: azureOpenAI: {azureEndpoint: "https://shop.openai.azure.com", azureDeployment: "gpt-4-1-mini", apiVersion: "2024-10-21", azureAdToken?: _|_}
}

"an Ollama model needs no key": test.#ComponentRender & _model & {
	parameter: {provider: "Ollama", model: "llama3.2", ollama: {host: "http://ollama.ollama:11434", options: num_ctx: "32768"}}
	expect: output: spec: {provider: "Ollama", apiKeySecret?: _|_, ollama: {host: "http://ollama.ollama:11434", options: num_ctx: "32768"}}
}

"a Gemini model on Vertex AI": test.#ComponentRender & _model & {
	parameter: {provider: "GeminiVertexAI", model: "gemini-2.5-flash", vertexAI: {projectID: "shop-ai", location: "europe-west1"}}
	expect: output: spec: {geminiVertexAI: {projectID: "shop-ai", location: "europe-west1"}, anthropicVertexAI?: _|_}
}

"an Anthropic model on Vertex AI": test.#ComponentRender & _model & {
	parameter: {provider: "AnthropicVertexAI", model: "claude-sonnet-4-5", vertexAI: {projectID: "shop-ai", location: "us-east5"}}
	expect: output: spec: {anthropicVertexAI: {projectID: "shop-ai", location: "us-east5"}, geminiVertexAI?: _|_}
}

"a Bedrock model takes its credentials from the pod's identity": test.#ComponentRender & _model & {
	parameter: {provider: "Bedrock", model: "anthropic.claude-sonnet-4-5", bedrock: region: "eu-west-1"}
	expect: output: spec: {bedrock: region: "eu-west-1", apiKeySecret?: _|_}
}

"a Bedrock model may name a Secret of AWS credentials without a key": test.#ComponentRender & _model & {
	parameter: {provider: "Bedrock", model: "anthropic.claude-sonnet-4-5", bedrock: region: "eu-west-1", apiKeySecret: name: "aws"}
	expect: output: spec: {apiKeySecret: "aws", apiKeySecretKey?: _|_}
}

"an SAP AI Core model": test.#ComponentRender & _model & {
	parameter: {provider: "SAPAICore", model: "gpt-4o", apiKeySecret: name: "sap", sapAICore: {baseUrl: "https://api.ai.example.com", resourceGroup: "shop"}}
	expect: output: spec: sapAICore: {baseUrl: "https://api.ai.example.com", resourceGroup: "shop"}
}

"a Foundry model": test.#ComponentRender & _model & {
	parameter: {provider: "Foundry", model: "gpt-4.1", apiKeySecret: {name: "foundry", key: "KEY"}, foundry: {deployment: "gpt-4-1", endpoint: "https://shop.services.ai.azure.com"}}
	expect: output: spec: foundry: {deployment: "gpt-4-1", endpoint: "https://shop.services.ai.azure.com"}
}

"apiKeyPassthrough forwards the caller's token as the key": test.#ComponentRender & _model & {
	parameter: {provider: "OpenAI", model: "gpt-4.1-mini", apiKeyPassthrough: true}
	expect: output: spec: {apiKeyPassthrough: true, apiKeySecret?: _|_}
}

"tls verification can be turned off for a self-signed endpoint": test.#ComponentRender & _model & {
	parameter: _openAI & {tls: disableVerify: true}
	expect: output: spec: tls: disableVerify: true
}

"refuses an OpenAI model without a key": test.#ComponentRender & _model & {
	parameter: {provider: "OpenAI", model: "gpt-4.1-mini"}
	expect: error: =~"provider OpenAI needs apiKeySecret, the Secret holding its API key, or apiKeyPassthrough"
}

"refuses an Anthropic model without a key": test.#ComponentRender & _model & {
	parameter: {provider: "Anthropic", model: "claude-sonnet-4-5"}
	expect: error: =~"provider Anthropic needs apiKeySecret"
}

"refuses a key Secret without its key": test.#ComponentRender & _model & {
	parameter: {provider: "Gemini", model: "gemini-2.5-flash", apiKeySecret: name: "gemini"}
	expect: error: =~"apiKeySecret needs a key: the key in Secret gemini holding the API key"
}

"refuses a key Secret beside apiKeyPassthrough": test.#ComponentRender & _model & {
	parameter: _openAI & {apiKeyPassthrough: true}
	expect: error: =~"apiKeyPassthrough and apiKeySecret are two ways to give the key: choose one"
}

"refuses apiKeyPassthrough on Gemini": test.#ComponentRender & _model & {
	parameter: {provider: "Gemini", model: "gemini-2.5-flash", apiKeyPassthrough: true}
	expect: error: =~"provider Gemini takes no apiKeyPassthrough"
}

"refuses a provider block that does not match the provider": test.#ComponentRender & _model & {
	parameter: _openAI & {anthropic: maxTokens: 10}
	expect: error: =~"anthropic applies to provider Anthropic, and this model's provider is OpenAI"
}

"refuses Vertex AI settings off Vertex AI": test.#ComponentRender & _model & {
	parameter: _openAI & {vertexAI: {projectID: "p", location: "l"}}
	expect: error: =~"vertexAI applies to providers GeminiVertexAI and AnthropicVertexAI, and this model's provider is OpenAI"
}

"refuses Azure OpenAI without its endpoint": test.#ComponentRender & _model & {
	parameter: {provider: "AzureOpenAI", model: "gpt-4.1-mini", apiKeySecret: {name: "azure", key: "K"}}
	expect: error: =~"provider AzureOpenAI needs azureOpenAI"
}

"refuses Bedrock without its region": test.#ComponentRender & _model & {
	parameter: {provider: "Bedrock", model: "anthropic.claude-sonnet-4-5"}
	expect: error: =~"provider Bedrock needs bedrock"
}

"refuses Vertex AI without its project": test.#ComponentRender & _model & {
	parameter: {provider: "GeminiVertexAI", model: "gemini-2.5-flash"}
	expect: error: =~"provider GeminiVertexAI needs vertexAI"
}

"refuses a provider kagent 0.10 has not": test.#ComponentRender & _model & {
	parameter: {provider: "Mistral", model: "mistral-large"}
	expect: error: =~"provider"
}

"accepted, naming the provider and model": test.#ComponentStatus & _model & {
	parameter: _openAI
	observed: output: status: conditions: [{type: "Accepted", status: "True", reason: "ModelConfigReconciled"}]
	expect: {healthy: true, message: "Accepted: OpenAI gpt-4.1-mini"}
}

"not accepted gives kagent's reason, such as a missing Secret": test.#ComponentStatus & _model & {
	parameter: _openAI
	observed: output: status: conditions: [{type: "Accepted", status: "False", reason: "ModelConfigReconcileFailed", message: "1 error occurred:\n\t* failed to get secret openai: Secret \"openai\" not found\n\n"}]
	expect: {healthy: false, message: "failed to get secret openai: Secret \"openai\" not found"}
}

"several errors read as one line": test.#ComponentStatus & _model & {
	parameter: _openAI
	observed: output: status: conditions: [{type: "Accepted", status: "False", reason: "ModelConfigReconcileFailed", message: "2 errors occurred:\n\t* first\n\t* second\n\n"}]
	expect: {healthy: false, message: "first; second"}
}

"not accepted with no message gives the reason": test.#ComponentStatus & _model & {
	parameter: _openAI
	observed: output: status: conditions: [{type: "Accepted", status: "False", reason: "ModelConfigReconcileFailed"}]
	expect: {healthy: false, message: "ModelConfigReconcileFailed"}
}

"waits for kagent before it has looked": test.#ComponentStatus & _model & {
	parameter: _openAI
	expect: {healthy: false, message: "Waiting for kagent"}
}

"details name the provider, model and Secret": test.#ComponentStatus & _model & {
	parameter: _openAI
	observed: output: status: conditions: [{type: "Accepted", status: "True"}]
	expect: details: {provider: "OpenAI", model: "gpt-4.1-mini", secret: "openai/OPENAI_API_KEY"}
}

"details name no Secret when there is none": test.#ComponentStatus & _model & {
	parameter: {provider: "Ollama", model: "llama3.2"}
	observed: output: status: conditions: [{type: "Accepted", status: "True"}]
	expect: details: {provider: "Ollama", secret?: _|_}
}
