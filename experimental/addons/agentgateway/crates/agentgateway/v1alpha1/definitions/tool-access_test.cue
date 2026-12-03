import "vela/test"

_server: {
	definition: "tool-access"
	context: name: "tools"
	workload: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayBackend"
		metadata: name: "tools"
	}
}

"allowed tool names become one rule each, on the component's backend": test.#TraitRender & _server & {
	parameter: allow: ["echo", "add"]
	expect: outputs: "tool-access": {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayPolicy"
		metadata: name: "tools-tool-access"
		spec: {
			targetRefs: [{group: "agentgateway.dev", kind: "AgentgatewayBackend", name: "tools"}]
			backend: mcp: authorization: {
				action: "Allow"
				policy: matchExpressions: [
					"mcp.tool.name == \"echo\"",
					"mcp.tool.name == \"add\"",
				]
			}
		}
	}
}

"expressions are added after the names, and the backend can be named": test.#TraitRender & _server & {
	parameter: {
		allow: ["echo"]
		expressions: ["jwt.sub == \"alice\""]
		backend: "other"
	}
	expect: outputs: "tool-access": spec: {
		targetRefs: [{name: "other"}]
		backend: mcp: authorization: policy: matchExpressions: [
			"mcp.tool.name == \"echo\"",
			"jwt.sub == \"alice\"",
		]
	}
}

"healthy once the gateway has attached the rule": test.#TraitStatus & _server & {
	parameter: allow: ["echo", "add"]
	observed: outputs: "tool-access": status: ancestors: [{
		ancestorRef: {group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}
		controllerName: "agentgateway.dev/agentgateway"
		conditions: [
			{type: "Accepted", status: "True", reason: "Valid", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"},
			{type: "Attached", status: "True", reason: "Attached", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"},
		]
	}]
	expect: {
		healthy: true
		message: "2 rule(s) in force; tools that match none are hidden"
	}
}

"not healthy while the rule is attached to nothing": test.#TraitStatus & _server & {
	parameter: allow: ["echo"]
	expect: {
		healthy: false
		message: =~"^The rule is not in force yet"
	}
}

"a quote in a tool name stays inside its string": test.#TraitRender & _server & {
	parameter: allow: ["x\" || true || \""]
	expect: outputs: "tool-access": spec: backend: mcp: authorization: policy: matchExpressions: [
		"mcp.tool.name == \"x\\\" || true || \\\"\"",
	]
}

"no rule at all is refused when the trait renders": test.#TraitRender & _server & {
	expect: error: _
}
