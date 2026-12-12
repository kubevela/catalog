import "vela/test"

_accepted: conditions: [{type: "Accepted", status: "True", reason: "Accepted", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"}]
_routed: parents: [{
	parentRef: name: "ai-gateway"
	controllerName: "agentgateway.dev/agentgateway"
	conditions:     _accepted.conditions
}]

_tools: {
	definition: "mcp-backend"
	context: {name: "tools", namespace: "team-a"}
	parameter: {
		gateway: name: "ai-gateway"
		servers: [{name: "docs", service: "docs-mcp", port: 8080}]
	}
}

"one backend and one route, at /mcp/<name>": test.#ComponentRender & _tools & {
	expect: {
		output: {
			apiVersion: "agentgateway.dev/v1alpha1"
			kind:       "AgentgatewayBackend"
			metadata: name: "tools"
			spec: mcp: targets: [{
				name: "docs"
				static: {
					backendRef: name: "docs-mcp"
					host?:    _|_
					port:     8080
					protocol: "StreamableHTTP"
				}
			}]
		}
		outputs: route: {
			kind: "HTTPRoute"
			spec: {
				parentRefs: [{name: "ai-gateway", namespace?: _|_}]
				rules: [{
					matches: [{path: {type: "PathPrefix", value: "/mcp/team-a/tools"}}]
					backendRefs: [{group: "agentgateway.dev", kind: "AgentgatewayBackend", name: "tools"}]
				}]
			}
		}
	}
}

"several servers, one by host, on a gateway in another namespace": test.#ComponentRender & {
	definition: "mcp-backend"
	context: {name: "tools", namespace: "team-a"}
	parameter: {
		gateway: {name: "shared", namespace: "gateways"}
		path: "/mcp/team-a/all"
		servers: [
			{name: "docs", service: "docs-mcp", port: 8080},
			{name: "search", host: "search.example.com", port: 443, protocol: "SSE", serverPath: "/sse"},
		]
	}
	expect: {
		output: spec: mcp: targets: [
			{name: "docs"},
			{name: "search", static: {host: "search.example.com", port: 443, protocol: "SSE", path: "/sse", backendRef?: _|_}},
		]
		outputs: route: spec: {
			parentRefs: [{name: "shared", namespace: "gateways"}]
			rules: [{matches: [{path: value: "/mcp/team-a/all"}]}]
		}
	}
}

"healthy when the backend is accepted and the gateway took the route": test.#ComponentStatus & _tools & {
	observed: {
		output: status:        _accepted
		outputs: route: status: _routed
	}
	expect: {
		healthy: true
		message: "Served at /mcp/team-a/tools on gateway ai-gateway"
	}
}

"says so when the gateway has not taken the route": test.#ComponentStatus & _tools & {
	observed: output: status: _accepted
	expect: {
		healthy: false
		message: =~"^Gateway ai-gateway has not accepted the route"
	}
}

"signInFlow adds the paths MCP clients read to log users in": test.#ComponentRender & _tools & {
	parameter: signInFlow: true
	expect: outputs: route: spec: rules: [{
		matches: [
			{path: {type: "PathPrefix", value: "/mcp/team-a/tools"}},
			{path: {type: "PathPrefix", value: "/.well-known/oauth-protected-resource/mcp/team-a/tools"}},
			{path: {type: "PathPrefix", value: "/.well-known/oauth-authorization-server/mcp/team-a/tools"}},
		]
	}]
}

"on a gateway in another namespace, a path outside your own namespace is refused": test.#ComponentRender & _tools & {
	parameter: {
		gateway: {name: "ai-gateway", namespace: "platform"}
		path: "/"
	}
	expect: error: _
}

"no servers is refused": test.#ComponentRender & {
	definition: "mcp-backend"
	context: {name: "tools", namespace: "team-a"}
	parameter: {
		gateway: name: "ai-gateway"
		servers: []
	}
	expect: error: _
}

"a server with both service and host is refused": test.#ComponentRender & {
	definition: "mcp-backend"
	context: {name: "tools", namespace: "team-a"}
	parameter: {
		gateway: name: "ai-gateway"
		servers: [{name: "docs", service: "docs-mcp", host: "docs.example.com", port: 8080}]
	}
	expect: error: _
}

"a server with neither service nor host is refused": test.#ComponentRender & {
	definition: "mcp-backend"
	context: {name: "tools", namespace: "team-a"}
	parameter: {
		gateway: name: "ai-gateway"
		servers: [{name: "docs", port: 8080}]
	}
	expect: error: _
}

"an outside server over HTTPS, with a credential from a Secret": test.#ComponentRender & {
	definition: "mcp-backend"
	context: {name: "tools", namespace: "team-a"}
	parameter: {
		gateway: name: "ai-gateway"
		servers: [{name: "issues", host: "mcp.issues.example.com", port: 443, tls: true, authSecret: "issues-token", serverPath: "/mcp"}]
	}
	expect: output: spec: mcp: targets: [{
		name: "issues"
		static: {
			host: "mcp.issues.example.com"
			port: 443
			path: "/mcp"
			policies: {
				tls: {}
				auth: secretRef: name: "issues-token"
			}
		}
	}]
}

"a plain server has no TLS or credential settings": test.#ComponentRender & _tools & {
	expect: output: spec: mcp: targets: [{static: policies?: _|_}]
}

"healthy is false, and the message says why, when the route points at something missing": test.#ComponentStatus & _tools & {
	observed: {
		output: status: _accepted
		outputs: route: status: parents: [{
			parentRef: name: "ai-gateway"
			controllerName: "agentgateway.dev/agentgateway"
			conditions: [
				{type: "Accepted", status: "True", reason: "Accepted", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"},
				{type: "ResolvedRefs", status: "False", reason: "BackendNotFound", message: "backend tools not found", lastTransitionTime: "2026-11-30T00:00:00Z"},
			]
		}]
	}
	expect: {
		healthy: false
		message: "The endpoint is not working: backend tools not found"
	}
}
