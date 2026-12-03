import "vela/test"

_r: {
	definition: "model-router"
	context: name: "auto"
}

"tiers: the first rule that matches picks the model, the last one is the default": test.#ComponentRender & _r & {
	parameter: {
		gateway: name: "ai-gateway"
		tiers: [
			{when: "request.headers[\"x-tier\"] == \"premium\"", model: "large"},
			{model: "small"},
		]
	}
	expect: output: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayModel"
		metadata: name: "auto"
		spec: {
			parentRefs: [{group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}]
			provider?: _|_
			virtualModel: {
				conditional: targets: [
					{when: "request.headers[\"x-tier\"] == \"premium\"", modelRef: name: "large"},
					{modelRef: name: "small", when?: _|_},
				]
				failover?: _|_
				weighted?: _|_
				callout?:  _|_
			}
		}
	}
}

"failover: models in order of preference": test.#ComponentRender & _r & {
	parameter: {
		gateway: name: "ai-gateway"
		failover: [
			{model: "primary"},
			{model: "backup", priority: 1, as: "openai/gpt-5-mini"},
		]
	}
	expect: output: spec: virtualModel: {
		failover: targets: [
			{modelRef: name: "primary", priority: 0, model?: _|_},
			{modelRef: name: "backup", priority: 1, model: "openai/gpt-5-mini"},
		]
		conditional?: _|_
	}
}

"split: traffic shared by weight": test.#ComponentRender & _r & {
	parameter: {
		gateway: name: "ai-gateway"
		split: [
			{model: "a", weight: 90},
			{model: "b"},
		]
	}
	expect: output: spec: virtualModel: weighted: targets: [
		{modelRef: name: "a", weight: 90},
		{modelRef: name: "b", weight: 1},
	]
}

"decision service: a URL is asked which model to use, with defaults for the rest": test.#ComponentRender & _r & {
	parameter: {
		gateway: name: "ai-gateway"
		decisionService: {
			url: "http://router.ai.svc.cluster.local:8000/route"
			fallback: model: "small"
		}
	}
	expect: output: spec: virtualModel: callout: {
		url: "http://router.ai.svc.cluster.local:8000/route"
		backendRef?: _|_
		body:        "{\"messages\": llmRequest.messages}"
		transformation: model: "callout.body.model"
		fallback: modelRef: name: "small"
		cache?:   _|_
		headers?: _|_
	}
}

"decision service: every optional knob": test.#ComponentRender & _r & {
	parameter: {
		gateway: name: "ai-gateway"
		decisionService: {
			service: {name: "router", port: 8000}
			path: "/route"
			body: "request.body"
			set: {
				model:            "callout.body.model"
				reasoning_effort: "callout.body.effort"
			}
			headers: "x-tenant": "request.headers[\"x-tenant\"]"
			rememberFor: "10m"
			rememberBy: ["request.headers[\"x-session-id\"]"]
		}
	}
	expect: output: spec: virtualModel: callout: {
		backendRef: {name: "router", port: 8000}
		url?: _|_
		body: "request.body"
		transformation: {
			model:            "callout.body.model"
			reasoning_effort: "callout.body.effort"
		}
		headers: {
			"x-tenant": "request.headers[\"x-tenant\"]"
			":path":    "\"/route\""
		}
		cache: {
			key: ["request.headers[\"x-session-id\"]"]
			ttl: "10m"
		}
		fallback?: _|_
	}
}

"healthy once the gateway has accepted the router and found its models": test.#ComponentStatus & _r & {
	parameter: {
		gateway: name: "ai-gateway"
		tiers: [{model: "small"}]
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
		message: "Clients ask gateway ai-gateway for model auto; the gateway picks the real model"
	}
}

"not healthy, with the gateway's reason, when a model it names is missing": test.#ComponentStatus & _r & {
	parameter: {
		gateway: name: "ai-gateway"
		tiers: [{model: "nope"}]
	}
	observed: output: status: parents: [{
		parentRef: {group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}
		controllerName: "agentgateway.dev/agentgateway"
		conditions: [
			{type: "Accepted", status: "True", reason: "Accepted", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"},
			{type: "ResolvedRefs", status: "False", reason: "Invalid", message: "model target default/nope not found", lastTransitionTime: "2026-11-30T00:00:00Z"},
		]
	}]
	expect: {
		healthy: false
		message: "The router is not working: model target default/nope not found"
	}
}

"on a gateway in another namespace, the name clients ask for starts with your namespace": test.#ComponentRender & {
	definition: "model-router"
	context: {name: "auto", namespace: "team-a"}
	parameter: {
		gateway: {name: "ai-gateway", namespace: "platform"}
		tiers: [{model: "small"}]
	}
	expect: output: spec: match: model: "team-a/auto"
}

"on your own gateway the router keeps its plain name": test.#ComponentRender & _r & {
	parameter: {
		gateway: name: "ai-gateway"
		tiers: [{model: "small"}]
	}
	expect: output: spec: match?: _|_
}

"none of the four ways to pick is refused when the component renders": test.#ComponentRender & _r & {
	parameter: gateway: name: "ai-gateway"
	expect: error: _
}

"two ways to pick at once is refused when the component renders": test.#ComponentRender & _r & {
	parameter: {
		gateway: name: "ai-gateway"
		tiers: [{model: "small"}]
		split: [{model: "small"}]
	}
	expect: error: _
}

"a decision service with neither url nor service is refused": test.#ComponentRender & _r & {
	parameter: {
		gateway: name: "ai-gateway"
		decisionService: fallback: model: "small"
	}
	expect: error: _
}

"a decision service with both url and service is refused": test.#ComponentRender & _r & {
	parameter: {
		gateway: name: "ai-gateway"
		decisionService: {
			url: "http://router:8000/route"
			service: {name: "router", port: 8000}
		}
	}
	expect: error: _
}

"rememberFor without rememberBy is refused": test.#ComponentRender & _r & {
	parameter: {
		gateway: name: "ai-gateway"
		decisionService: {
			url:         "http://router:8000/route"
			rememberFor: "10m"
		}
	}
	expect: error: _
}

"a tier without when that is not the last one is refused": test.#ComponentRender & _r & {
	parameter: {
		gateway: name: "ai-gateway"
		tiers: [{model: "small"}, {when: "true", model: "large"}]
	}
	expect: error: _
}
