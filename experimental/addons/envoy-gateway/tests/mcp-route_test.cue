import "vela/test"

_mcpRoute: {
	definition: "../crates/agent-router/v1alpha1/definitions/mcp-route"
	context: {name: "tools", namespace: "ai"}
}

"one MCP server behind the Gateway's /mcp": test.#ComponentRender & _mcpRoute & {
	parameter: {gateway: "ai", servers: [{name: "github-mcp", port: 8080}]}
	expect: output: {
		apiVersion: "aigateway.envoyproxy.io/v1beta1"
		kind:       "MCPRoute"
		metadata: name: "tools"
		spec: {
			parentRefs: [{name: "ai", kind: "Gateway", group: "gateway.networking.k8s.io"}] @exact()
			path: "/mcp"
			backendRefs: [{name: "github-mcp", port: 8080, path: "/mcp", kind?: _|_, group?: _|_, toolSelector?: _|_, securityPolicy?: _|_}] @exact()
			securityPolicy?: _|_
		}
	}
}

"servers by Service or Backend, with tool filters and an API key from a Secret by name": test.#ComponentRender & _mcpRoute & {
	parameter: {
		gateway: "ai"
		path:    "/tools"
		servers: [{
			name:      "kubernetes-mcp"
			namespace: "mcp"
			port:      3000
			path:      "/"
			tools: {include: ["pods_list", "pods_log"]}
		}, {
			name: "github"
			kind: "Backend"
			port: 443
			tools: exclude: ["delete_repository"]
			apiKeySecret: "github-token"
		}]
	}
	expect: output: spec: {
		path: "/tools"
		backendRefs: [{
			name:      "kubernetes-mcp"
			namespace: "mcp"
			port:      3000
			path:      "/"
			toolSelector: include: ["pods_list", "pods_log"]
		}, {
			name:  "github"
			group: "gateway.envoyproxy.io"
			kind:  "Backend"
			toolSelector: exclude: ["delete_repository"]
			securityPolicy: apiKey: secretRef: name: "github-token"
		}] @exact()
	}
}

"auth checks callers' OAuth tokens against an issuer": test.#ComponentRender & _mcpRoute & {
	parameter: {
		gateway: "ai"
		servers: [{name: "github-mcp", port: 8080}]
		auth: {
			issuer:   "https://auth.example.com/realms/ai"
			resource: "https://ai.example.com/mcp"
			audiences: ["ai-gateway"]
			jwksURI: "https://auth.example.com/realms/ai/protocol/openid-connect/certs"
			scopes: ["mcp:tools"]
		}
	}
	expect: output: spec: securityPolicy: oauth: {
		issuer: "https://auth.example.com/realms/ai"
		audiences: ["ai-gateway"]
		jwks: remoteJWKS: uri: "https://auth.example.com/realms/ai/protocol/openid-connect/certs"
		protectedResourceMetadata: {resource: "https://ai.example.com/mcp", scopesSupported: ["mcp:tools"]}
	}
}

"refuses a route with no servers": test.#ComponentRender & _mcpRoute & {
	parameter: {gateway: "ai", servers: []}
	expect: error: _
}

"healthy once Agent Router accepts the route": test.#ComponentStatus & _mcpRoute & {
	parameter: {gateway: "ai", servers: [{name: "github-mcp", port: 8080}, {name: "kubernetes-mcp", port: 3000}]}
	observed: output: status: conditions: [{type: "Accepted", status: "True"}]
	expect: {healthy: true, message: "Accepted: 2 servers at /mcp on Gateway ai", details: {gateway: "ai", path: "/mcp", servers: "github-mcp,kubernetes-mcp"}}
}

"a refused route says why": test.#ComponentStatus & _mcpRoute & {
	parameter: {gateway: "ai", servers: [{name: "github-mcp", port: 8080}]}
	observed: output: status: conditions: [{type: "NotAccepted", status: "False", message: "Gateway ai/ai not found"}]
	expect: {healthy: false, message: "Gateway ai/ai not found"}
}

"a path of its own reaches the status": test.#ComponentStatus & _mcpRoute & {
	parameter: {gateway: "ai", path: "/tools", servers: [{name: "github-mcp", port: 8080}]}
	observed: output: status: conditions: [{type: "Accepted", status: "True"}]
	expect: {healthy: true, message: "Accepted: 1 server at /tools on Gateway ai", details: path: "/tools"}
}
