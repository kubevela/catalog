import "vela/test"

_aiRoute: {
	definition: "../crates/agent-router/v1alpha1/definitions/ai-route"
	context: {name: "models", namespace: "ai"}
}

// _model is the rule matching one model by the header Agent Router sets from the request body's model.
_model: {
	#name: string
	matches: [{headers: [{type: "Exact", name: "x-ai-eg-model", value: #name}]}] @exact()
}

"one model to one backend, on a Gateway in the component's namespace": test.#ComponentRender & _aiRoute & {
	parameter: {gateway: "ai", models: [{name: "gpt-4o-mini", backends: [{name: "openai"}]}]}
	expect: output: {
		apiVersion: "aigateway.envoyproxy.io/v1beta1"
		kind:       "AIGatewayRoute"
		metadata: name: "models"
		spec: {
			parentRefs: [{name: "ai", kind: "Gateway", group: "gateway.networking.k8s.io", namespace?: _|_, sectionName?: _|_}] @exact()
			rules: [_model & {#name: "gpt-4o-mini", backendRefs: [{name: "openai", weight: 1, priority: 0, kind?: _|_, group?: _|_, modelNameOverride?: _|_}] @exact()}] @exact()
			llmRequestCosts?: _|_
			hostnames?:       _|_
		}
	}
}

"weights split a model's traffic, priorities order its fallback, and a backend may call the model by another name": test.#ComponentRender & _aiRoute & {
	parameter: {
		gateway:          "ai"
		gatewayNamespace: "gateways"
		listener:         "http"
		hostnames: ["ai.example.com"]
		models: [{
			name: "chat"
			backends: [
				{name: "openai", model: "gpt-4o-mini", weight: 3},
				{name: "azure", model: "gpt-4o-mini", weight: 1},
				{name: "local", model: "llama-3.1-8b", priority: 1},
			]
			timeout: "120s"
		}, {name: "claude-sonnet-4", backends: [{name: "anthropic"}]}]
	}
	expect: output: spec: {
		parentRefs: [{name: "ai", namespace: "gateways", sectionName: "http"}]
		hostnames: ["ai.example.com"]
		rules: [_model & {
			#name: "chat"
			backendRefs: [
				{name: "openai", modelNameOverride: "gpt-4o-mini", weight: 3, priority: 0},
				{name: "azure", modelNameOverride: "gpt-4o-mini", weight: 1, priority: 0},
				{name: "local", modelNameOverride: "llama-3.1-8b", weight: 1, priority: 1},
			] @exact()
			timeouts: request: "120s"
		}, _model & {#name: "claude-sonnet-4", backendRefs: [{name: "anthropic"}]}] @exact()
	}
}

"an InferencePool backend, such as one KServe's LLMInferenceService makes": test.#ComponentRender & _aiRoute & {
	parameter: {gateway: "ai", models: [{name: "llama", backends: [{name: "llama-pool", kind: "InferencePool"}]}]}
	expect: output: spec: rules: [{backendRefs: [{name: "llama-pool", group: "inference.networking.k8s.io", kind: "InferencePool", weight?: _|_, priority?: _|_}] @exact()}]
}

"tokenCosts record each request's token use, for quotas and reports": test.#ComponentRender & _aiRoute & {
	parameter: {
		gateway: "ai"
		models: [{name: "gpt-4o-mini", backends: [{name: "openai"}]}]
		tokenCosts: [
			{key: "llm_input_token", type: "InputToken"},
			{key: "llm_output_token", type: "OutputToken"},
			{key: "llm_total_token"},
			{key: "llm_weighted", type: "CEL", cel: "input_tokens + output_tokens * 4u"},
		]
	}
	expect: output: spec: {
		llmRequestCosts: [
			{metadataKey: "llm_input_token", type: "InputToken", cel?: _|_},
			{metadataKey: "llm_output_token", type: "OutputToken"},
			{metadataKey: "llm_total_token", type: "TotalToken"},
			{metadataKey: "llm_weighted", type: "CEL", cel: "input_tokens + output_tokens * 4u"},
		] @exact()
	}
}

"an empty tokenCosts records nothing": test.#ComponentRender & _aiRoute & {
	parameter: {gateway: "ai", models: [{name: "m", backends: [{name: "b"}]}], tokenCosts: []}
	expect: output: spec: llmRequestCosts?: _|_
}

"refuses a CEL cost without its expression": test.#ComponentRender & _aiRoute & {
	parameter: {gateway: "ai", models: [{name: "m", backends: [{name: "b"}]}], tokenCosts: [{key: "k", type: "CEL"}]}
	expect: error: =~"token cost k is CEL: give it cel"
}

"refuses an expression on a cost that isn't CEL": test.#ComponentRender & _aiRoute & {
	parameter: {gateway: "ai", models: [{name: "m", backends: [{name: "b"}]}], tokenCosts: [{key: "k", type: "InputToken", cel: "1"}]}
	expect: error: =~"token cost k is InputToken, which takes no cel"
}

"refuses an InferencePool beside other backends": test.#ComponentRender & _aiRoute & {
	parameter: {gateway: "ai", models: [{name: "llama", backends: [{name: "pool", kind: "InferencePool"}, {name: "openai"}]}]}
	expect: error: =~"model llama sends to InferencePool pool, which must be its only backend"
}

"refuses more than 15 models, the most one route holds": test.#ComponentRender & _aiRoute & {
	parameter: {gateway: "ai", models: [for i in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15] {name: "m\(i)", backends: [{name: "b"}]}]}
	expect: error: =~"16 models: a route holds 15 at most, so split them across routes"
}

"refuses a model with no backend": test.#ComponentRender & _aiRoute & {
	parameter: {gateway: "ai", models: [{name: "m", backends: []}]}
	expect: error: _
}

"healthy once Agent Router accepts the route, naming its models": test.#ComponentStatus & _aiRoute & {
	parameter: {gateway: "ai", models: [{name: "gpt-4o-mini", backends: [{name: "openai"}]}, {name: "llama", backends: [{name: "local"}]}]}
	observed: output: status: conditions: [{type: "Accepted", status: "True", reason: "ReconciliationSucceeded"}]
	expect: {healthy: true, message: "Accepted: 2 models on Gateway ai", details: {gateway: "ai", models: "gpt-4o-mini,llama"}}
}

"a route Agent Router refuses says why": test.#ComponentStatus & _aiRoute & {
	parameter: {gateway: "ai", models: [{name: "gpt-4o-mini", backends: [{name: "openai"}]}]}
	observed: output: status: conditions: [{type: "NotAccepted", status: "False", reason: "ReconciliationFailed", message: "AIServiceBackend ai/openai not found"}]
	expect: {healthy: false, message: "AIServiceBackend ai/openai not found"}
}

"waiting before Agent Router reports on the route": test.#ComponentStatus & _aiRoute & {
	parameter: {gateway: "ai", models: [{name: "gpt-4o-mini", backends: [{name: "openai"}]}]}
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for Agent Router"}
}
