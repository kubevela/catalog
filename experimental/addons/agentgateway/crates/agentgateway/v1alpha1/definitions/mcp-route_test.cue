import "vela/test"

_server: {
	definition: "mcp-route"
	context: {name: "docs-mcp", namespace: "team-a"}
	workload: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: "docs-mcp"
		spec: template: spec: containers: [{name: "docs-mcp", image: "docs-mcp:1.0"}]
	}
	parameter: {
		gateway: name: "ai-gateway"
		port: 8080
	}
}

"a backend for the component's own Service, and a route": test.#TraitRender & _server & {
	expect: outputs: {
		backend: {
			kind: "AgentgatewayBackend"
			metadata: name: "docs-mcp"
			spec: mcp: targets: [{
				name: "docs-mcp"
				static: {backendRef: name: "docs-mcp", port: 8080, protocol: "StreamableHTTP", path?: _|_}
			}]
		}
		route: {
			kind: "HTTPRoute"
			spec: {
				parentRefs: [{name: "ai-gateway"}]
				rules: [{
					matches: [{path: value: "/mcp/team-a/docs-mcp"}]
					backendRefs: [{kind: "AgentgatewayBackend", name: "docs-mcp"}]
				}]
			}
		}
	}
}

"another Service name, protocol and paths": test.#TraitRender & _server & {
	parameter: {service: "docs", protocol: "SSE", serverPath: "/sse", path: "/docs"}
	expect: outputs: {
		backend: spec: mcp: targets: [{static: {backendRef: name: "docs", protocol: "SSE", path: "/sse"}}]
		route: spec: rules: [{matches: [{path: value: "/docs"}]}]
	}
}

"healthy when the backend is accepted and the gateway took the route": test.#TraitStatus & _server & {
	observed: outputs: {
		backend: status: conditions: [{type: "Accepted", status: "True", reason: "Accepted", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"}]
		route: status: parents: [{
			parentRef: name: "ai-gateway"
			controllerName: "agentgateway.dev/agentgateway"
			conditions: [{type: "Accepted", status: "True", reason: "Accepted", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"}]
		}]
	}
	expect: {
		healthy: true
		message: "Served at /mcp/team-a/docs-mcp on gateway ai-gateway"
	}
}

"not healthy until then": test.#TraitStatus & _server & {
	expect: healthy: false
}

"signInFlow adds the paths MCP clients read to log users in": test.#TraitRender & _server & {
	parameter: signInFlow: true
	expect: outputs: route: spec: rules: [{
		matches: [
			{path: {type: "PathPrefix", value: "/mcp/team-a/docs-mcp"}},
			{path: {type: "PathPrefix", value: "/.well-known/oauth-protected-resource/mcp/team-a/docs-mcp"}},
			{path: {type: "PathPrefix", value: "/.well-known/oauth-authorization-server/mcp/team-a/docs-mcp"}},
		]
	}]
}

"on a gateway in another namespace, a path outside your own namespace is refused": test.#TraitRender & _server & {
	parameter: {
		gateway: {name: "ai-gateway", namespace: "platform"}
		path: "/mcp/team-b/tools"
	}
	expect: error: _
}

"on a gateway in another namespace, a path under your own namespace is fine": test.#TraitRender & _server & {
	parameter: {
		gateway: {name: "ai-gateway", namespace: "platform"}
		path: "/mcp/team-a/search"
	}
	expect: outputs: route: spec: rules: [{matches: [{path: value: "/mcp/team-a/search"}]}]
}

"on your own gateway any path is allowed": test.#TraitRender & _server & {
	parameter: path: "/docs"
	expect: outputs: route: spec: rules: [{matches: [{path: value: "/docs"}]}]
}

"on a gateway or an endpoint component it is refused: it goes on the component that runs your server": test.#TraitRender & {
	definition: "mcp-route"
	context: {name: "openai", namespace: "team-a"}
	workload: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayBackend"
		metadata: name: "openai"
	}
	parameter: {
		gateway: name: "ai-gateway"
		port: 8080
	}
	expect: error: _
}
