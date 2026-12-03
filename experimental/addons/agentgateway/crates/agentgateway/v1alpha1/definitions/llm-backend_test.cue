import "vela/test"

"a provider with its key, at /llm/<name>": test.#ComponentRender & {
	definition: "llm-backend"
	context: {name: "openai", namespace: "team-a"}
	parameter: {
		gateway: name: "ai-gateway"
		provider:     "openai"
		model:        "gpt-4o-mini"
		apiKeySecret: "openai-key"
	}
	expect: {
		output: {
			kind: "AgentgatewayBackend"
			spec: {
				ai: provider: {
					openai: model: "gpt-4o-mini"
					host?: _|_
					port?: _|_
					path?: _|_
				}
				policies: auth: secretRef: name: "openai-key"
			}
		}
		outputs: route: spec: {
			parentRefs: [{name: "ai-gateway"}]
			rules: [{
				matches: [{path: {type: "PathPrefix", value: "/llm/team-a/openai"}}]
				backendRefs: [{group: "agentgateway.dev", kind: "AgentgatewayBackend", name: "openai"}]
			}]
		}
	}
}

"a self-hosted server that speaks the provider's API needs no key": test.#ComponentRender & {
	definition: "llm-backend"
	parameter: {
		gateway: name: "ai-gateway"
		provider: "openai"
		host:     "vllm.models.svc.cluster.local"
		port:     8000
		path:     "/local"
	}
	expect: {
		output: spec: {
			ai: provider: {
				openai: model?: _|_
				host: "vllm.models.svc.cluster.local"
				port: 8000
				path: "/v1/chat/completions"
			}
			policies?: _|_
		}
		outputs: route: spec: rules: [{matches: [{path: value: "/local"}]}]
	}
}

"healthy when the backend is accepted and the gateway took the route": test.#ComponentStatus & {
	definition: "llm-backend"
	context: {name: "claude", namespace: "team-a"}
	parameter: {gateway: name: "ai-gateway", provider: "anthropic"}
	observed: {
		output: status: conditions: [{type: "Accepted", status: "True", reason: "Accepted", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"}]
		outputs: route: status: parents: [{
			parentRef: name: "ai-gateway"
			controllerName: "agentgateway.dev/agentgateway"
			conditions: [{type: "Accepted", status: "True", reason: "Accepted", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"}]
		}]
	}
	expect: {
		healthy: true
		message: "anthropic served at /llm/team-a/claude on gateway ai-gateway"
	}
}

"on a gateway in another namespace, a path outside your own namespace is refused": test.#ComponentRender & {
	definition: "llm-backend"
	context: {name: "openai", namespace: "team-a"}
	parameter: {
		gateway: {name: "ai-gateway", namespace: "platform"}
		provider: "openai"
		path:     "/llm/team-b/openai"
	}
	expect: error: _
}
