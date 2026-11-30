import "vela/test"

_access: {
	definition: "../definitions/kagent-v1alpha1-tool-access"
	context: {name: "triage", namespace: "team-a"}
	workload: {
		apiVersion: "kagent.dev/v1alpha2"
		kind:       "Agent"
		metadata: name: "triage"
		spec: {type: "Declarative", declarative: {modelConfig: "gpt", systemMessage: "hi"}}
	}
}

_grants: mcpServers: [{
	name: "everything"
	kind: "MCPServer"
	tools: ["echo", "get-sum"]
}, {
	name:      "kagent-shared-tool-server"
	namespace: "kagent"
	tools: ["k8s_get_resources", "k8s_get_events", "k8s_get_pod_logs"]
	requireApproval: ["k8s_get_pod_logs"]
}]

"grants each named tool of each server": test.#TraitRender & _access & {
	parameter: _grants
	expect: output: spec: declarative: {
		modelConfig: "gpt"
		tools: [{
			type: "McpServer"
			mcpServer: {name: "everything", kind: "MCPServer", apiGroup: "kagent.dev", toolNames: ["echo", "get-sum"], namespace?: _|_, requireApproval?: _|_}
		}, {
			type: "McpServer"
			mcpServer: {
				name:      "kagent-shared-tool-server"
				kind:      "RemoteMCPServer"
				apiGroup:  "kagent.dev"
				namespace: "kagent"
				toolNames: ["k8s_get_resources", "k8s_get_events", "k8s_get_pod_logs"]
				requireApproval: ["k8s_get_pod_logs"]
			}
		}]
	}
}

"forwards the named request headers to a server": test.#TraitRender & _access & {
	parameter: mcpServers: [{name: "github", tools: ["get_issue"], forwardHeaders: ["x-user-email"]}]
	expect: output: spec: declarative: tools: [{mcpServer: allowedHeaders: ["x-user-email"]}]
}

"other agents as tools": test.#TraitRender & _access & {
	parameter: agents: [{name: "k8s-agent", namespace: "kagent"}, {name: "researcher", isolateSessions: true}]
	expect: output: spec: declarative: tools: [
		{type: "Agent", agent: {name: "k8s-agent", namespace: "kagent"}, isolateSessions?: _|_},
		{type: "Agent", agent: {name: "researcher", namespace?: _|_}, isolateSessions: true},
	]
}

"servers first, then agents": test.#TraitRender & _access & {
	parameter: {agents: [{name: "k8s-agent", namespace: "kagent"}], mcpServers: [{name: "everything", kind: "MCPServer", tools: ["echo"]}]}
	expect: output: spec: declarative: tools: [{type: "McpServer"}, {type: "Agent"}]
}

"refuses a grant of nothing": test.#TraitRender & _access & {
	parameter: {}
	expect: error: =~"grant at least one MCP server or agent"
}

"refuses a server with no tools named": test.#TraitRender & _access & {
	parameter: mcpServers: [{name: "everything", kind: "MCPServer", tools: []}]
	expect: error: =~"tools"
}

"refuses approval for a tool not granted": test.#TraitRender & _access & {
	parameter: mcpServers: [{name: "everything", kind: "MCPServer", tools: ["echo"], requireApproval: ["get-sum"]}]
	expect: error: =~"requireApproval names get-sum, which is not in the tools granted from everything"
}

"refuses more than 20 servers and agents": test.#TraitRender & _access & {
	parameter: mcpServers: [for i in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20] {name: "s\(i)", tools: ["t"]}]
	expect: error: =~"an agent takes 20 servers and agents at most, and this grants 21"
}

"refuses a second grant on one agent": test.#TraitRender & _access & {
	workload: spec: declarative: tools: [{type: "McpServer", mcpServer: {name: "x", toolNames: ["y"]}}]
	parameter: _grants
	expect: error: =~"this agent has tools from another kagent/v1alpha1/tool-access trait already: put every grant in one"
}

// A trait without outputs has its status read beside its component's.
_onAgent: {
	definition: "../definitions/kagent-v1alpha1-agent"
	context: {name: "triage", namespace: "team-a"}
	parameter: {model: "gpt", systemPrompt: "hi"}
}

"the message counts the grants": test.#ComponentStatus & _onAgent & {
	traits: [{definition: "../definitions/kagent-v1alpha1-tool-access", parameter: _grants & {agents: [{name: "k8s-agent", namespace: "kagent"}]}}]
	expect: traits: "kagent-v1alpha1-tool-access": {
		message: "Grants 5 tools from 2 servers, and 1 agent"
		details: servers: "everything: echo, get-sum; kagent/kagent-shared-tool-server: k8s_get_resources, k8s_get_events, k8s_get_pod_logs (approval: k8s_get_pod_logs)"
	}
}

"one server, no agents": test.#ComponentStatus & _onAgent & {
	traits: [{definition: "../definitions/kagent-v1alpha1-tool-access", parameter: mcpServers: [{name: "everything", kind: "MCPServer", tools: ["echo"]}]}]
	expect: traits: "kagent-v1alpha1-tool-access": {message: "Grants 1 tool from 1 server", details: {servers: "everything: echo", agents?: _|_}}
}

"agents alone": test.#ComponentStatus & _onAgent & {
	traits: [{definition: "../definitions/kagent-v1alpha1-tool-access", parameter: agents: [{name: "k8s-agent", namespace: "kagent"}, {name: "researcher"}]}]
	expect: traits: "kagent-v1alpha1-tool-access": {message: "Grants 2 agents", details: {agents: "kagent/k8s-agent, researcher", servers?: _|_}}
}

"grants and a runtime patch one agent side by side": test.#ComponentRender & _onAgent & {
	traits: [
		{definition: "../definitions/kagent-v1alpha1-tool-access", parameter: mcpServers: [{name: "everything", kind: "MCPServer", tools: ["echo"]}]},
		{definition: "../definitions/kagent-v1alpha1-agent-runtime", parameter: replicas: 2},
	]
	expect: output: spec: declarative: {
		modelConfig: "gpt"
		tools: [{type: "McpServer", mcpServer: {name: "everything", toolNames: ["echo"]}}]
		deployment: replicas: 2
	}
}

"refuses a component that is not a kagent agent": test.#TraitRender & {
	definition: "../definitions/kagent-v1alpha1-tool-access"
	context: {name: "triage", namespace: "team-a"}
	workload: {apiVersion: "kagent.dev/v1alpha2", kind: "ModelConfig", metadata: name: "gpt", spec: {}}
	parameter: mcpServers: [{name: "everything", kind: "MCPServer", tools: ["echo"]}]
	expect: error: =~"kagent/v1alpha1/tool-access grants tools to a kagent/v1alpha1/agent component, and this one renders a ModelConfig"
}
