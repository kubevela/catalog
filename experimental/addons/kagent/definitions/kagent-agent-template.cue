// A kagent AgentTemplate (api.kagent.dev/v1alpha3, checked against the kagent 1.0.1 CRD):
// a prompt, model and tool set that Agents in the same namespace reuse, as their own
// template or as a subagent. Its parameters are the kagent-agent component's inline ones; keep
// the two in step.
"kagent-agent-template": {
	type:        "component"
	description: "A kagent AgentTemplate: a reusable prompt, model and tool set for agents and subagents in the same namespace."
	labels: "definition.oam.dev/provides": "ai-agent-template"
	attributes: {
		workload: type: "autodetects.core.oam.dev"
		// An AgentTemplate has no status; the Agents that use it report whether it works.
		status: healthPolicy: #"""
			isHealth: true
			"""#
	}
}

template: {
	_fail:   {}
	_strict: *parameter.outputSchemaStrict | false
	_checks: [
		if parameter.systemPrompt != _|_ && parameter.systemPromptFrom != _|_ {_fail["systemPrompt and systemPromptFrom cannot both be set"]},
		if parameter.outputSchema != _|_ && parameter.outputSchemaFrom != _|_ {_fail["outputSchema and outputSchemaFrom cannot both be set"]},
		if _strict && parameter.outputSchema == _|_ && parameter.outputSchemaFrom == _|_ {_fail["outputSchemaStrict needs outputSchema or outputSchemaFrom"]},
		if parameter.skills != _|_ for s in parameter.skills if (s.oci != _|_) == (s.git != _|_) {_fail["a skill takes exactly one of oci and git"]},
		if parameter.skills != _|_ if len(parameter.skills) > 50 {_fail["at most 50 skills"]},
		if len(_tools) > 50 {_fail["at most 50 mcpServers and subAgents together"]},
		if parameter.mcpServers != _|_ for m in parameter.mcpServers if m.tools != _|_ if len(m.tools) > 50 {_fail["an mcpServers entry takes at most 50 tools"]},
	]

	_tools: [
		if parameter.mcpServers != _|_ for m in parameter.mcpServers {
			mcp: {
				server: {
					kind: "RemoteMCPServer"
					name: m.name
					if m.namespace != _|_ {namespace: m.namespace}
				}
				if m.tools != _|_ {tools: m.tools}
				if m.requireApproval != _|_ {requireApproval: m.requireApproval}
			}
		},
		if parameter.subAgents != _|_ for s in parameter.subAgents {
			subAgent: {
				name:        s.name
				description: s.description
				templateRef: name: s.template
			}
		},
	]

	output: {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "AgentTemplate"
		metadata: {
			name: context.name
			if len(_checks) > 0 {annotations: _checks[0]}
		}
		spec: {
			if parameter.description != _|_ {description: parameter.description}
			if parameter.model != _|_ {modelConfig: parameter.model}
			if parameter.systemPrompt != _|_ {systemPrompt: parameter.systemPrompt}
			if parameter.systemPromptFrom != _|_ {systemPromptFrom: parameter.systemPromptFrom}
			if parameter.outputSchema != _|_ {outputSchema: parameter.outputSchema}
			if parameter.outputSchemaFrom != _|_ {outputSchemaFrom: parameter.outputSchemaFrom}
			if parameter.outputSchemaStrict != _|_ {outputSchemaStrict: parameter.outputSchemaStrict}
			if len(_tools) > 0 {tools: _tools}
			if parameter.skills != _|_ {
				skills: [for s in parameter.skills {
					name: s.name
					source: {
						if s.oci != _|_ {oci: s.oci}
						if s.git != _|_ {git: s.git}
						if s.path != _|_ {path: s.path}
					}
				}]
			}
		}
	}

	#ConfigMapKey: {
		name: string & !=""
		key:  string & !=""
	}

	parameter: close({
		// +usage=What the agent does, shown to users and to agents that delegate to it.
		description?: string
		// +usage=ModelConfig the agent uses. One in another namespace has to admit this namespace in its allowedNamespaces.
		model?: close({
			name:       string & !=""
			namespace?: string & !=""
		})
		// +usage=The system prompt. Cannot be combined with systemPromptFrom.
		systemPrompt?: string
		// +usage=A key of a ConfigMap in this namespace that holds the system prompt.
		systemPromptFrom?: close(#ConfigMapKey)
		// +usage=JSON Schema the agent's final answer has to match.
		outputSchema?: {...}
		// +usage=A key of a ConfigMap in this namespace that holds the output JSON Schema, as JSON.
		outputSchemaFrom?: close(#ConfigMapKey)
		// +usage=Refuse answers that do not match the output schema. Needs outputSchema or outputSchemaFrom.
		outputSchemaStrict?: bool
		// +usage=RemoteMCPServers whose tools the agent may call. One in another namespace has to admit this namespace in its allowedNamespaces.
		mcpServers?: [...close({
			// +usage=Name of the RemoteMCPServer.
			name: string & !=""
			// +usage=Its namespace; defaults to the agent's.
			namespace?: string & !=""
			// +usage=Tool names to expose. Leave out to expose every tool the server lists.
			tools?: [...(string & !="")]
			// +usage=Pause for approval before each call to these tools.
			requireApproval?: bool
		})]
		// +usage=Agents this one can delegate to, each built from an AgentTemplate in this namespace.
		subAgents?: [...close({
			name:        string & !=""
			description: string & !=""
			// +usage=Name of the AgentTemplate.
			template: string & !=""
		})]
		// +usage=Skills the agent loads, each from a digest-pinned OCI image or a Git commit.
		skills?: [...close({
			name: string & !=""
			// +usage=OCI image pinned by digest. Exactly one of oci and git.
			oci?: string & =~"^[^[:space:]@]+@sha256:[0-9a-f]{64}$"
			// +usage=Git repository and full commit ID. Exactly one of oci and git.
			git?: close({
				url:    string & =~"^https?://[^[:space:]]+$"
				commit: string & =~"^([0-9a-fA-F]{40}|[0-9a-fA-F]{64})$"
			})
			// +usage=Directory within the image or commit; relative, without "..".
			path?: string & !~"^/" & !~"(^|/)\\.\\.(/|$)"
		})]
	})
}
