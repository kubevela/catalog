import "vela/test"

_m: {
	definition: "model"
	context: name: "fast"
}

"a model on a gateway, named after the component": test.#ComponentRender & _m & {
	parameter: {
		gateway: name: "ai-gateway"
		provider: "OpenAI"
	}
	expect: output: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayModel"
		metadata: name: "fast"
		spec: {
			parentRefs: [{group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway", namespace?: _|_}]
			provider: "OpenAI"
			match?: _|_
			baseURL?: _|_
			visibility?: _|_
			policies?: _|_
		}
	}
}

"every optional knob: request name, upstream model, own server, key, hidden, who may use it": test.#ComponentRender & {
	definition: "model"
	context: {name: "fast", namespace: "team-a"}
	parameter: {
		gateway: {name: "ai-gateway", namespace: "platform"}
		provider:      "OpenAI"
		requestName:   "team-a/small/*"
		upstreamModel: "gpt-4o-mini"
		baseURL:       "http://vllm.models.svc.cluster.local:8000/v1"
		apiKeySecret:  "openai-key"
		internal:      true
		allowIf: ["\"ml\" in jwt.groups"]
	}
	expect: output: spec: {
		parentRefs: [{name: "ai-gateway", namespace: "platform"}]
		provider: "OpenAI"
		match: model: "team-a/small/*"
		baseURL:    "http://vllm.models.svc.cluster.local:8000/v1"
		visibility: "Internal"
		policies: {
			auth: secretRef: name: "openai-key"
			transformations: [{field: "model", expression: "\"gpt-4o-mini\""}]
			authorization: policy: matchExpressions: ["\"ml\" in jwt.groups"]
		}
	}
}

"healthy once the gateway has accepted the model": test.#ComponentStatus & _m & {
	parameter: {
		gateway: name: "ai-gateway"
		provider: "OpenAI"
	}
	observed: output: status: parents: [{
		parentRef: {group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}
		controllerName: "agentgateway.dev/agentgateway"
		conditions: [
			{type: "Accepted", status: "True", reason: "Accepted", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"},
			{type: "ResolvedRefs", status: "True", reason: "ResolvedRefs", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"},
		]
	}]
	expect: {
		healthy: true
		message: "Clients ask gateway ai-gateway for model fast"
	}
}

"not healthy until a gateway accepts the model": test.#ComponentStatus & _m & {
	parameter: {
		gateway: name: "ai-gateway"
		provider: "OpenAI"
	}
	expect: {
		healthy: false
		message: =~"^Gateway ai-gateway has not accepted the model"
	}
}

"a hidden model says that only a router can choose it": test.#ComponentStatus & _m & {
	parameter: {
		gateway: name: "ai-gateway"
		provider: "OpenAI"
		internal: true
	}
	observed: output: status: parents: [{
		parentRef: {group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}
		controllerName: "agentgateway.dev/agentgateway"
		conditions: [
			{type: "Accepted", status: "True", reason: "Accepted", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"},
		]
	}]
	expect: {
		healthy: true
		message: "Hidden from clients; a model-router on gateway ai-gateway can choose it"
	}
}

"the message shows the name clients ask for when it differs from the component's": test.#ComponentStatus & _m & {
	parameter: {
		gateway: name: "ai-gateway"
		provider:    "OpenAI"
		requestName: "oss/*"
	}
	observed: output: status: parents: [{
		parentRef: {group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}
		controllerName: "agentgateway.dev/agentgateway"
		conditions: [
			{type: "Accepted", status: "True", reason: "Accepted", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"},
		]
	}]
	expect: {
		healthy: true
		message: "Clients ask gateway ai-gateway for model oss/*"
	}
}

"a quote in the upstream model name stays inside its string": test.#ComponentRender & _m & {
	parameter: {
		gateway: name: "ai-gateway"
		provider:      "OpenAI"
		upstreamModel: "a\"b"
	}
	expect: output: spec: policies: transformations: [{field: "model", expression: "\"a\\\"b\""}]
}

"on a gateway in another namespace, the name clients ask for starts with your namespace": test.#ComponentRender & {
	definition: "model"
	context: {name: "fast", namespace: "team-a"}
	parameter: {
		gateway: {name: "ai-gateway", namespace: "platform"}
		provider: "OpenAI"
	}
	expect: output: spec: match: model: "team-a/fast"
}

"on a gateway in another namespace, a name outside your namespace is refused": test.#ComponentRender & {
	definition: "model"
	context: {name: "fast", namespace: "team-a"}
	parameter: {
		gateway: {name: "ai-gateway", namespace: "platform"}
		provider:    "OpenAI"
		requestName: "gpt-*"
	}
	expect: error: _
}

"on a gateway in another namespace, a name inside your namespace is fine": test.#ComponentRender & {
	definition: "model"
	context: {name: "fast", namespace: "team-a"}
	parameter: {
		gateway: {name: "ai-gateway", namespace: "platform"}
		provider:    "OpenAI"
		requestName: "team-a/oss/*"
	}
	expect: output: spec: match: model: "team-a/oss/*"
}

"Ollama without baseURL is refused": test.#ComponentRender & _m & {
	parameter: {
		gateway: name: "ai-gateway"
		provider: "Ollama"
	}
	expect: error: _
}
