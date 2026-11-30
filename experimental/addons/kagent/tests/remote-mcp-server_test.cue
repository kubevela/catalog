import "vela/test"

_remote: {
	definition: "../crates/kagent/v1alpha1/definitions/remote-mcp-server"
	context: {name: "github", namespace: "team-a"}
}

_github: {url: "https://api.githubcopilot.com/mcp/", description: "GitHub's MCP server: issues, pull requests and code search"}

"a remote MCP server agents reach over streamable HTTP": test.#ComponentRender & _remote & {
	parameter: _github
	expect: output: {
		apiVersion: "kagent.dev/v1alpha2"
		kind:       "RemoteMCPServer"
		metadata: name: "github"
		spec: {
			url:                "https://api.githubcopilot.com/mcp/"
			description:        "GitHub's MCP server: issues, pull requests and code search"
			protocol:           "STREAMABLE_HTTP"
			timeout:            "30s"
			headersFrom?:       _|_
			allowedNamespaces?: _|_
			tls?:               _|_
		}
	}
}

"headers come from Secrets and ConfigMaps": test.#ComponentRender & _remote & {
	parameter: _github & {headers: [
		{name: "Authorization", fromSecret: {name: "github-mcp", key: "authorization"}},
		{name: "X-Tenant", fromConfigMap: {name: "mcp-settings", key: "tenant"}},
	]}
	expect: output: spec: headersFrom: [
		{name: "Authorization", valueFrom: {type: "Secret", name: "github-mcp", key: "authorization"}},
		{name: "X-Tenant", valueFrom: {type: "ConfigMap", name: "mcp-settings", key: "tenant"}},
	]
}

"SSE, its read timeout, and a longer call timeout": test.#ComponentRender & _remote & {
	parameter: _github & {protocol: "SSE", timeout: "1m", sseReadTimeout: "10m"}
	expect: output: spec: {protocol: "SSE", timeout: "1m", sseReadTimeout: "10m"}
}

"shareWith lets labelled namespaces' agents use it": test.#ComponentRender & _remote & {
	parameter: _github & {shareWith: namespaceLabels: "kagent.dev/tools": "github"}
	expect: output: spec: allowedNamespaces: {from: "Selector", selector: matchLabels: "kagent.dev/tools": "github"}
}

"tls verification off for a self-signed server": test.#ComponentRender & _remote & {
	parameter: _github & {tls: disableVerify: true}
	expect: output: spec: tls: disableVerify: true
}

"refuses a header with no source": test.#ComponentRender & _remote & {
	parameter: _github & {headers: [{name: "Authorization"}]}
	expect: error: =~"header Authorization takes its value from exactly one of fromSecret or fromConfigMap"
}

"refuses a header with two sources": test.#ComponentRender & _remote & {
	parameter: _github & {headers: [{name: "Authorization", fromSecret: {name: "a", key: "b"}, fromConfigMap: {name: "c", key: "d"}}]}
	expect: error: =~"header Authorization takes its value from exactly one of fromSecret or fromConfigMap"
}

"refuses a plain header value": test.#ComponentRender & _remote & {
	parameter: _github & {headers: [{name: "Authorization", value: "Bearer x"}]}
	expect: error: {
		message: =~"value"
		message: !~"Bearer x"
	}
}

"refuses tls with an http url": test.#ComponentRender & _remote & {
	parameter: {url: "http://mcp.team-a:8080/mcp", description: "d", tls: disableVerify: true}
	expect: error: =~"tls applies to an https url"
}

"refuses a url that is not http or https": test.#ComponentRender & _remote & {
	parameter: {url: "mcp.team-a:8080", description: "d"}
	expect: error: =~"url"
}

"refuses a timeout that is not a duration": test.#ComponentRender & _remote & {
	parameter: _github & {timeout: "soon"}
	expect: error: =~"timeout"
}

"accepted, counting the tools it found": test.#ComponentStatus & _remote & {
	parameter: _github
	observed: output: status: {
		conditions: [{type: "Accepted", status: "True", message: "Remote MCP server configuration accepted"}]
		discoveredTools: [{name: "get_issue"}, {name: "list_issues"}, {name: "search_code"}]
	}
	expect: {healthy: true, message: "Accepted: 3 tools", details: {url: "https://api.githubcopilot.com/mcp/", tools: "get_issue, list_issues, search_code"}}
}

"not accepted gives the discovery error": test.#ComponentStatus & _remote & {
	parameter: _github
	observed: output: status: conditions: [{type: "Accepted", status: "False", reason: "ReconcileFailed", message: "failed to list tools: 401 Unauthorized"}]
	expect: {healthy: false, message: "failed to list tools: 401 Unauthorized"}
}

"waits for kagent before it has looked": test.#ComponentStatus & _remote & {
	parameter: _github
	expect: {healthy: false, message: "Waiting for kagent", details: {url: "https://api.githubcopilot.com/mcp/", tools?: _|_}}
}
