import "vela/test"

_gw: {
	definition: "api-keys"
	context: name: "ai-gateway"
	workload: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "Gateway"
		metadata: name: "ai-gateway"
	}
}

"keys from one Secret are required on the whole gateway": test.#TraitRender & _gw & {
	parameter: secret: "agent-keys"
	expect: outputs: "api-keys": {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayPolicy"
		metadata: name: "ai-gateway-api-keys"
		spec: {
			targetRefs: [{group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}]
			traffic: apiKeyAuthentication: {
				mode: "Strict"
				secretRef: name: "agent-keys"
				secretSelector?: _|_
				location?: _|_
			}
		}
	}
}

"keys from every Secret with a label, read from a named header, on one route": test.#TraitRender & _gw & {
	parameter: {
		secretLabels: "agentgateway/keys": "team-a"
		header: "x-api-key"
		mode:   "Optional"
		route:  "openai"
	}
	expect: outputs: "api-keys": spec: {
		targetRefs: [{group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "openai"}]
		traffic: apiKeyAuthentication: {
			mode: "Optional"
			secretSelector: matchLabels: "agentgateway/keys": "team-a"
			secretRef?: _|_
			location: header: name: "x-api-key"
		}
	}
}

"healthy once the gateway has attached the policy": test.#TraitStatus & _gw & {
	parameter: secret: "agent-keys"
	observed: outputs: "api-keys": status: ancestors: [{
		ancestorRef: {group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}
		controllerName: "agentgateway.dev/agentgateway"
		conditions: [{type: "Attached", status: "True", reason: "Attached", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"}]
	}]
	expect: {
		healthy: true
		message: "Callers must present an API key"
	}
}

"not healthy while the policy is attached to nothing": test.#TraitStatus & _gw & {
	parameter: secret: "agent-keys"
	expect: {
		healthy: false
		message: =~"^API keys are not checked yet"
	}
}

"on a gateway the key check cannot be replaced by an endpoint's own": test.#TraitRender & _gw & {
	parameter: secret: "agent-keys"
	expect: outputs: "api-keys": spec: strategy: inheritance: "Override"
}

"enforce: false leaves it as a default": test.#TraitRender & _gw & {
	parameter: {secret: "agent-keys", enforce: false}
	expect: outputs: "api-keys": spec: strategy?: _|_
}

"no source of keys is refused when the trait renders": test.#TraitRender & _gw & {
	expect: error: _
}

"both sources of keys is refused when the trait renders": test.#TraitRender & _gw & {
	parameter: {
		secret: "agent-keys"
		secretLabels: team: "a"
	}
	expect: error: _
}

"on a component that is not a gateway it covers that component's own endpoint": test.#TraitRender & {
	definition: "api-keys"
	context: name: "openai"
	workload: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayBackend"
		metadata: name: "openai"
	}
	parameter: {secret: "agent-keys"}
	expect: outputs: "api-keys": spec: {
		targetRefs: [{group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "openai"}]
		strategy?: _|_
	}
}

"gateway names another gateway to cover": test.#TraitRender & {
	definition: "api-keys"
	context: name: "openai"
	workload: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayBackend"
		metadata: name: "openai"
	}
	parameter: {secret: "agent-keys", gateway: "ai-gateway"}
	expect: outputs: "api-keys": spec: {
		targetRefs: [{kind: "Gateway", name: "ai-gateway"}]
		strategy: inheritance: "Override"
	}
}

"gateway and route together are refused": test.#TraitRender & _gw & {
	parameter: {secret: "agent-keys", gateway: "ai-gateway", route: "tools"}
	expect: error: _
}

"listener covers one listener of the gateway, such as the one for callers with tokens": test.#TraitRender & _gw & {
	parameter: {secret: "agent-keys", listener: "http"}
	expect: outputs: "api-keys": spec: targetRefs: [{group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway", sectionName: "http"}]
}

"without listener the whole gateway is covered": test.#TraitRender & _gw & {
	parameter: {secret: "agent-keys"}
	expect: outputs: "api-keys": spec: targetRefs: [{sectionName?: _|_}]
}

"listener with route is refused": test.#TraitRender & _gw & {
	parameter: {secret: "agent-keys", listener: "http", route: "tools"}
	expect: error: _
}
