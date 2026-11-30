import "vela/test"

_ep: {
	definition: "caller-access"
	context: name: "tools"
	workload: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayBackend"
		metadata: name: "tools"
	}
}

"groups from the token become one rule each, on the component's route": test.#TraitRender & _ep & {
	parameter: groups: ["payments", "platform"]
	expect: outputs: "caller-access": {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayPolicy"
		metadata: name: "tools-caller-access"
		spec: {
			targetRefs: [{group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "tools"}]
			traffic: authorization: {
				action: "Allow"
				policy: matchExpressions: [
					"\"payments\" in jwt.groups",
					"\"platform\" in jwt.groups",
				]
			}
		}
	}
}

"every optional knob: another claim, subjects, API key groups, expressions, a named route": test.#TraitRender & _ep & {
	parameter: {
		groups: ["payments"]
		groupsClaim: "roles"
		subjects: ["agent-7"]
		keyGroups: ["sales"]
		expressions: ["request.headers[\"x-team\"] == \"a\""]
		route: "other"
	}
	expect: outputs: "caller-access": spec: {
		targetRefs: [{name: "other"}]
		traffic: authorization: policy: matchExpressions: [
			"\"payments\" in jwt.roles",
			"jwt.sub == \"agent-7\"",
			"apiKey.group == \"sales\"",
			"request.headers[\"x-team\"] == \"a\"",
		]
	}
}

"healthy once the gateway has attached the rule": test.#TraitStatus & _ep & {
	parameter: groups: ["payments", "platform"]
	observed: outputs: "caller-access": status: ancestors: [{
		ancestorRef: {group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}
		controllerName: "agentgateway.dev/agentgateway"
		conditions: [{type: "Attached", status: "True", reason: "Attached", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"}]
	}]
	expect: {
		healthy: true
		message: "2 rule(s) in force; callers that match none are refused"
	}
}

"not healthy while the rule is attached to nothing": test.#TraitStatus & _ep & {
	parameter: groups: ["payments"]
	expect: {
		healthy: false
		message: =~"^The rule is not in force yet"
	}
}

"gateway protects everything on a gateway, models included, instead of one route": test.#TraitRender & _ep & {
	parameter: {
		groups: ["payments"]
		gateway: "ai-gateway"
	}
	expect: outputs: "caller-access": spec: targetRefs: [{group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}]
}
