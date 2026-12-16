import "vela/test"

_llm: {
	definition: "usage-limit"
	context: name: "openai"
	workload: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayBackend"
		metadata: name: "openai"
	}
}

"a token cap per minute on the component's route": test.#TraitRender & _llm & {
	parameter: tokens: 100000
	expect: outputs: "usage-limit": {
		kind: "AgentgatewayPolicy"
		metadata: name: "openai-usage-limit"
		spec: {
			targetRefs: [{group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "openai"}]
			traffic: rateLimit: local: [{tokens: 100000, unit: "Minutes", key?: _|_, requests?: _|_}]
		}
	}
}

"tokens and requests are two limits, each per caller": test.#TraitRender & _llm & {
	parameter: {
		tokens:    5000
		requests:  60
		burst:     10
		per:       "Hours"
		perCaller: "jwt.sub"
		route:     "other"
	}
	expect: outputs: "usage-limit": spec: {
		targetRefs: [{name: "other"}]
		traffic: rateLimit: local: [
			{tokens: 5000, unit: "Hours", key: "jwt.sub"},
			{requests: 60, burst: 10, unit: "Hours", key: "jwt.sub"},
		]
	}
}

"healthy once the gateway has attached the limit": test.#TraitStatus & _llm & {
	parameter: tokens: 100000
	observed: outputs: "usage-limit": status: ancestors: [{
		ancestorRef: {group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}
		controllerName: "agentgateway.dev/agentgateway"
		conditions: [{type: "Attached", status: "True", reason: "Attached", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"}]
	}]
	expect: {
		healthy: true
		message: "1 limit(s) in force"
	}
}

"gateway limits everything on a gateway, models included, instead of one route": test.#TraitRender & _llm & {
	parameter: {
		tokens:  1000
		gateway: "ai-gateway"
	}
	expect: outputs: "usage-limit": spec: targetRefs: [{group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}]
}

"a gateway-wide limit cannot be replaced by an endpoint's own": test.#TraitRender & _llm & {
	parameter: {tokens: 1000, gateway: "ai-gateway"}
	expect: outputs: "usage-limit": spec: strategy: inheritance: "Override"
}

"enforce: false makes the gateway-wide limit a default that endpoints may replace": test.#TraitRender & _llm & {
	parameter: {tokens: 1000, gateway: "ai-gateway", enforce: false}
	expect: outputs: "usage-limit": spec: strategy?: _|_
}

"a limit on one route has no strategy": test.#TraitRender & _llm & {
	parameter: tokens: 1000
	expect: outputs: "usage-limit": spec: strategy?: _|_
}

"neither tokens nor requests is refused when the trait renders": test.#TraitRender & _llm & {
	expect: error: _
}

"on a gateway component it covers the whole gateway": test.#TraitRender & {
	definition: "usage-limit"
	context: name: "ai-gateway"
	workload: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "Gateway"
		metadata: name: "ai-gateway"
	}
	parameter: {tokens: 1000}
	expect: outputs: "usage-limit": spec: targetRefs: [{group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}]
}

"gateway and route together are refused": test.#TraitRender & {
	definition: "usage-limit"
	context: name: "ai-gateway"
	workload: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "Gateway"
		metadata: name: "ai-gateway"
	}
	parameter: {tokens: 1000, gateway: "ai-gateway", route: "tools"}
	expect: error: _
}

"on a gateway component the limit is enforced without naming the gateway": test.#TraitRender & {
	definition: "usage-limit"
	context: name: "ai-gateway"
	workload: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "Gateway"
		metadata: name: "ai-gateway"
	}
	parameter: tokens: 1000
	expect: outputs: "usage-limit": spec: strategy: inheritance: "Override"
}

"burst without requests is refused": test.#TraitRender & _llm & {
	parameter: {tokens: 1000, burst: 5}
	expect: error: _
}
