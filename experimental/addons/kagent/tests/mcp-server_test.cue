import "vela/test"

_mcp: {
	definition: "../crates/kagent/v1alpha1/definitions/mcp-server"
	context: {name: "everything", namespace: "team-a"}
}

_everything: {image: "node:22-alpine", command: "npx", args: ["-y", "@modelcontextprotocol/server-everything"]}

"a stdio MCP server, which kmcp bridges to HTTP": test.#ComponentRender & _mcp & {
	parameter: _everything
	expect: output: {
		apiVersion: "kagent.dev/v1alpha1"
		kind:       "MCPServer"
		metadata: name: "everything"
		spec: {
			transportType: "stdio"
			stdioTransport: {}
			httpTransport?: _|_
			deployment: {
				image: "node:22-alpine"
				cmd:   "npx"
				args: ["-y", "@modelcontextprotocol/server-everything"]
				env?:        _|_
				secretRefs?: _|_
			}
		}
	}
}

"an HTTP MCP server on its port and path": test.#ComponentRender & _mcp & {
	parameter: {image: "ghcr.io/example/mcp:1.0", transport: "http", http: {port: 8080, path: "/v1/mcp"}}
	expect: output: spec: {
		transportType: "http"
		httpTransport: {targetPort: 8080, path: "/v1/mcp"}
		stdioTransport?: _|_
		deployment: port: 8080
	}
}

"an HTTP MCP server defaults to port 3000 and /mcp": test.#ComponentRender & _mcp & {
	parameter: {image: "ghcr.io/example/mcp:1.0", transport: "http"}
	expect: output: spec: {httpTransport: {targetPort: 3000, path: "/mcp"}, deployment: port: 3000}
}

"settings as env, keys as whole Secrets": test.#ComponentRender & _mcp & {
	parameter: _everything & {env: LOG_LEVEL: "debug", secretEnvFrom: ["github-token"]}
	expect: output: spec: deployment: {env: LOG_LEVEL: "debug", secretRefs: [{name: "github-token"}]}
}

"replicas and resources": test.#ComponentRender & _mcp & {
	parameter: _everything & {replicas: 2, resources: limits: memory: "256Mi"}
	expect: output: spec: deployment: {replicas: 2, resources: limits: memory: "256Mi"}
}

"refuses http settings on a stdio server": test.#ComponentRender & _mcp & {
	parameter: _everything & {http: port: 8080}
	expect: error: =~"http applies to transport http, and this server's transport is stdio"
}

"refuses an MCP server without an image": test.#ComponentRender & _mcp & {
	parameter: command: "npx"
	expect: error:      =~"image"
}

"ready once kmcp reports Ready": test.#ComponentStatus & _mcp & {
	parameter: _everything
	observed: output: status: conditions: [
		{type: "Accepted", status: "True"},
		{type: "ResolvedRefs", status: "True"},
		{type: "Programmed", status: "True"},
		{type: "Ready", status: "True", reason: "Available"},
	]
	expect: {healthy: true, message: "Ready", details: {transport: "stdio", image: "node:22-alpine"}}
}

"not ready says which step is not done": test.#ComponentStatus & _mcp & {
	parameter: _everything
	observed: output: status: conditions: [
		{type: "Accepted", status: "True"},
		{type: "ResolvedRefs", status: "False", reason: "SecretNotFound", message: "secret github-token not found"},
		{type: "Ready", status: "False", reason: "PodsNotReady"},
	]
	expect: {healthy: false, message: "secret github-token not found"}
}

"not ready with no message gives the condition and reason": test.#ComponentStatus & _mcp & {
	parameter: _everything
	observed: output: status: conditions: [
		{type: "Accepted", status: "True"},
		{type: "ResolvedRefs", status: "True"},
		{type: "Programmed", status: "True"},
		{type: "Ready", status: "False", reason: "PodsNotReady"},
	]
	expect: {healthy: false, message: "Ready: PodsNotReady"}
}

"waits for kagent before it has looked": test.#ComponentStatus & _mcp & {
	parameter: _everything
	expect: {healthy: false, message: "Waiting for kagent"}
}
