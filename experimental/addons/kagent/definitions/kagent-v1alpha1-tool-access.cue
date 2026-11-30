import "list"

"kagent-v1alpha1-tool-access": {
	type:        "trait"
	description: "Grants a kagent agent its tools: each MCP server it may call with every tool named, the ones a person must approve first, and other agents it may hand work to. One trait holds every grant."
	annotations: "definition.oam.dev/crate-full-name": "kagent-v1alpha1-tool-access"
	labels: {
		"definition.oam.dev/crate":             "kagent"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "tool-access"
	}
	attributes: {
		crate:      "kagent"
		apiVersion: "v1alpha1"
		// The type kagent/v1alpha1/agent declares (see there); the template refuses any other workload.
		appliesToWorkloads: ["autodetects.core.oam.dev"]
		podDisruptive: true
		// A trait's status sees only its own outputs, not the Agent it patches, so the agent's health is on its component.
		status: {
			customStatus: #"""
				_servers: *parameter.mcpServers | []
				_agents: *parameter.agents | []
				_count: len([for s in _servers for t in s.tools {t}])
				_parts: [
					if len(_servers) > 0 {"\(_count) tool\([if _count != 1 {"s"}, ""][0]) from \(len(_servers)) server\([if len(_servers) != 1 {"s"}, ""][0])"},
					if len(_agents) > 0 {"\(len(_agents)) agent\([if len(_agents) != 1 {"s"}, ""][0])"},
				]
				message: "Grants \([if len(_parts) == 2 {"\(_parts[0]), and \(_parts[1])"}, if len(_parts) == 1 {_parts[0]}, "nothing"][0])"
				"""#
			details: #"""
				import "strings"
				if parameter.mcpServers != _|_ if len(parameter.mcpServers) > 0 {
					servers: strings.Join([for s in parameter.mcpServers {
						"\([if s.namespace != _|_ {"\(s.namespace)/"}, ""][0])\(s.name): \(strings.Join(s.tools, ", "))\([if s.requireApproval != _|_ if len(s.requireApproval) > 0 {" (approval: \(strings.Join(s.requireApproval, ", ")))"}, ""][0])"
					}], "; ")
				}
				if parameter.agents != _|_ if len(parameter.agents) > 0 {
					agents: strings.Join([for a in parameter.agents {"\([if a.namespace != _|_ {"\(a.namespace)/"}, ""][0])\(a.name)"}], ", ")
				}
				"""#
		}
	}
}

template: {
	_servers: *parameter.mcpServers | []
	_agents: *parameter.agents | []
	_total: len(_servers) + len(_agents)

	errs: [
		if context.output.kind != "Agent" {
			"kagent/v1alpha1/tool-access grants tools to a kagent/v1alpha1/agent component, and this one renders a \(context.output.kind)"
		},
		if _total == 0 {"grant at least one MCP server or agent"},
		if _total > 20 {"an agent takes 20 servers and agents at most, and this grants \(_total)"},
		for s in _servers if s.requireApproval != _|_ for a in s.requireApproval if !list.Contains(s.tools, a) {
			"requireApproval names \(a), which is not in the tools granted from \(s.name)"
		},
		if context.output.spec.declarative.tools != _|_ {
			"this agent has tools from another kagent/v1alpha1/tool-access trait already: put every grant in one"
		},
	]

	patch: spec: declarative: tools: [
		for s in _servers {
			type: "McpServer"
			mcpServer: {
				name:     s.name
				kind:     s.kind
				apiGroup: "kagent.dev"
				if s.namespace != _|_ {namespace: s.namespace}
				toolNames: s.tools
				if s.requireApproval != _|_ {requireApproval: s.requireApproval}
				if s.forwardHeaders != _|_ {allowedHeaders: s.forwardHeaders}
			}
		},
		for a in _agents {
			type: "Agent"
			agent: {
				name: a.name
				if a.namespace != _|_ {namespace: a.namespace}
			}
			if a.isolateSessions != _|_ {isolateSessions: a.isolateSessions}
		},
	]

	parameter: {
		// +usage=MCP servers the agent may call, each with every tool it may use named: a server's tools are listed in its status.discoveredTools (RemoteMCPServer)
		// +ui:label=MCP Servers
		// +ui:rowKey=name
		mcpServers?: [...{
			// +usage=Name of the server: a kagent/v1alpha1/remote-mcp-server or kagent/v1alpha1/mcp-server component, or kagent-shared-tool-server for kagent's built-in tools
			// +ui:label=Name
			name: string
			// +usage=RemoteMCPServer for a kagent/v1alpha1/remote-mcp-server or the built-in tool server; MCPServer for a kagent/v1alpha1/mcp-server
			// +ui:label=Kind
			kind: *"RemoteMCPServer" | "MCPServer"
			// +usage=Namespace of the server, if not this one. The server must share itself with this namespace
			// +ui:label=Namespace
			namespace?: string
			// +usage=Tools the agent may call. An agent is never granted a whole server
			// +ui:label=Tools
			tools: [string, ...string] & list.MaxItems(50)
			// +usage=Tools a person must approve in kagent's UI before each call. Each must be in tools
			// +ui:label=Require Approval
			requireApproval?: [...string] & list.MaxItems(50)
			// +usage=Headers of the request to the agent to pass on to the server, such as x-user-email
			// +ui:advanced
			// +ui:label=Forward Headers
			forwardHeaders?: [...string]
		}]
		// +usage=Other agents this agent may hand work to, as tools
		// +ui:label=Agents
		// +ui:rowKey=name
		agents?: [...{
			// +usage=Name of the agent
			// +ui:label=Name
			name: string
			// +usage=Namespace of the agent, if not this one. The agent must share itself with this namespace
			// +ui:label=Namespace
			namespace?: string
			// +usage=Start a new session with the agent on every call, so parallel calls do not share one
			// +ui:advanced
			// +ui:label=Isolate Sessions
			isolateSessions?: bool
		}]
	}
}
