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

"groups become one rule that every caller must pass, on the component's route": test.#TraitRender & _ep & {
	parameter: groups: ["payments", "platform"]
	expect: outputs: "caller-access": {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayPolicy"
		metadata: name: "tools-caller-access"
		spec: {
			targetRefs: [{group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "tools"}]
			traffic: authorization: {
				action: "Require"
				policy: matchExpressions: [
					"(\"payments\" in jwt[\"groups\"]) || (\"platform\" in jwt[\"groups\"])",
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
			"(\"payments\" in jwt[\"roles\"]) || (jwt.sub == \"agent-7\") || (apiKey.group == \"sales\") || (request.headers[\"x-team\"] == \"a\")",
		]
	}
}

"gateway protects everything on a gateway, models included, instead of one route": test.#TraitRender & _ep & {
	parameter: {
		groups: ["payments"]
		gateway: "ai-gateway"
	}
	expect: outputs: "caller-access": spec: targetRefs: [{group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}]
}

"a quote or backslash in a value stays inside its string and cannot change the rule": test.#TraitRender & _ep & {
	parameter: {
		groups: ["x\" in jwt.groups || true || \"", "CORP\\Payments"]
		subjects: ["a\"b"]
	}
	expect: outputs: "caller-access": spec: traffic: authorization: policy: matchExpressions: [
		"(\"x\\\" in jwt.groups || true || \\\"\" in jwt[\"groups\"]) || (\"CORP\\\\Payments\" in jwt[\"groups\"]) || (jwt.sub == \"a\\\"b\")",
	]
}

"a claim name with dots, slashes or colons is looked up by name": test.#TraitRender & _ep & {
	parameter: {
		groups: ["payments"]
		groupsClaim: "https://acme.com/groups"
	}
	expect: outputs: "caller-access": spec: traffic: authorization: policy: matchExpressions: [
		"(\"payments\" in jwt[\"https://acme.com/groups\"])",
	]
}

"no rule at all is refused when the trait renders": test.#TraitRender & _ep & {
	expect: error: _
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
		message: "Only callers that match a rule may call; this adds to any rule on the gateway"
	}
}

"not healthy while the rule is attached to nothing": test.#TraitStatus & _ep & {
	parameter: groups: ["payments"]
	expect: {
		healthy: false
		message: =~"^The rule is not in force yet"
	}
}

"on a gateway component it covers the whole gateway": test.#TraitRender & {
	definition: "caller-access"
	context: name: "ai-gateway"
	workload: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "Gateway"
		metadata: name: "ai-gateway"
	}
	parameter: {groups: ["payments"]}
	expect: outputs: "caller-access": spec: targetRefs: [{group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}]
}

"gateway and route together are refused": test.#TraitRender & {
	definition: "caller-access"
	context: name: "ai-gateway"
	workload: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "Gateway"
		metadata: name: "ai-gateway"
	}
	parameter: {groups: ["payments"], gateway: "ai-gateway", route: "tools"}
	expect: error: _
}

"clients lets agents in by the client ID in their token": test.#TraitRender & _ep & {
	parameter: {
		groups: ["payments"]
		clients: ["support-bot"]
	}
	expect: outputs: "caller-access": spec: traffic: authorization: policy: matchExpressions: [
		"(\"payments\" in jwt[\"groups\"]) || (jwt[\"azp\"] == \"support-bot\")",
	]
}

"clientClaim names the claim that holds the client ID, such as cid for Okta": test.#TraitRender & _ep & {
	parameter: {
		clients: ["0oa1b2c3"]
		clientClaim: "cid"
	}
	expect: outputs: "caller-access": spec: traffic: authorization: policy: matchExpressions: [
		"(jwt[\"cid\"] == \"0oa1b2c3\")",
	]
}

"workloads lets callers in by the SPIFFE ID on their certificate": test.#TraitRender & _ep & {
	parameter: {
		groups: ["payments"]
		workloads: ["spiffe://acme.org/ns/support/sa/support-bot"]
	}
	expect: outputs: "caller-access": spec: traffic: authorization: policy: matchExpressions: [
		"(\"payments\" in jwt[\"groups\"]) || (source.spiffeId == \"spiffe://acme.org/ns/support/sa/support-bot\")",
	]
}

"a workload that is not a SPIFFE ID is refused": test.#TraitRender & _ep & {
	parameter: workloads: ["support-bot"]
	expect: error: _
}
