// A kagent Agent (api.kagent.dev/v1alpha3, checked against the kagent 1.1.0 CRD).
// The Harness, AgentTemplate and EgressPolicy it names have to be in the Agent's own
// namespace; a ModelConfig or RemoteMCPServer elsewhere has to admit this namespace in
// its allowedNamespaces.
"kagent-agent": {
	type:        "component"
	description: "A kagent Agent: its prompt, model, MCP tools, subagents and skills, run by a Harness in the same namespace."
	labels: "definition.oam.dev/provides": "ai-agent"
	// Autodetect: the CRD comes from a chart installed after the definitions, and
	// a fixed workload type is rejected at admission until the CRD exists.
	attributes: {
		workload: type: "autodetects.core.oam.dev"
		// Healthy once kagent reports Ready for the current spec.
		status: {
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				_status: *[for c in _conditions if c.type == "Ready" {c.status}][0] | "Unknown"
				_message: *[for c in _conditions if c.type == "Ready" && c.message != _|_ {c.message}][0] | ""
				_observed: *context.output.status.observedGeneration | -1
				_generation: *context.output.metadata.generation | 0
				isHealth: _status == "True" && _observed == _generation
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_status: *[for c in _conditions if c.type == "Ready" {c.status}][0] | "Unknown"
				_message: *[for c in _conditions if c.type == "Ready" && c.message != _|_ {c.message}][0] | ""
				_observed: *context.output.status.observedGeneration | -1
				_generation: *context.output.metadata.generation | 0
				if _message == "" {message: "Ready=\(_status)"}
				if _message != "" {message: "Ready=\(_status) \(_message)"}
				"""#
		}
	}
}

template: {
	_inlineFields: ["description", "model", "systemPrompt", "systemPromptFrom", "outputSchema", "outputSchemaFrom", "outputSchemaStrict", "mcpServers", "subAgents", "skills"]
	_inlineSet:    [for f in _inlineFields if parameter[f] != _|_ {f}]

	// CUE cannot raise an error with a message, so a failed check looks up a field of
	// this empty struct, and the error names the missing field: the message.
	_fail:   {}
	_strict: *parameter.outputSchemaStrict | false
	_checks: [
		if parameter.template != _|_ && len(_inlineSet) > 0 {_fail["template cannot be combined with the inline fields"]},
		if parameter.systemPrompt != _|_ && parameter.systemPromptFrom != _|_ {_fail["systemPrompt and systemPromptFrom cannot both be set"]},
		if parameter.outputSchema != _|_ && parameter.outputSchemaFrom != _|_ {_fail["outputSchema and outputSchemaFrom cannot both be set"]},
		if _strict && parameter.outputSchema == _|_ && parameter.outputSchemaFrom == _|_ {_fail["outputSchemaStrict needs outputSchema or outputSchemaFrom"]},
		if parameter.skills != _|_ for s in parameter.skills if (s.oci != _|_) == (s.git != _|_) {_fail["a skill takes exactly one of oci and git"]},
		if parameter.skills != _|_ if len(parameter.skills) > 50 {_fail["at most 50 skills"]},
		if len(_tools) > 50 {_fail["at most 50 mcpServers and subAgents together"]},
		if parameter.mcpServers != _|_ for m in parameter.mcpServers if m.tools != _|_ if len(m.tools) > 50 {_fail["an mcpServers entry takes at most 50 tools"]},
		// The CRD leaves modelConfig optional, for BYO harnesses; the managed harnesses the
		// kagent chart creates refuse an agent without one when they reconcile it.
		if parameter.template == _|_ && parameter.model == _|_ if len([for h in ["kagent-default", "codex-default", "claude-default"] if h == parameter.harness {h}]) > 0 {_fail["model is required with the \(parameter.harness) harness"]},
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
		kind:       "Agent"
		metadata: {
			name: context.name
			if len(_checks) > 0 {annotations: _checks[0]}
		}
		spec: {
			harnessRef: name: parameter.harness
			if parameter.template != _|_ {
				template: ref: name: parameter.template
			}
			if parameter.template == _|_ {
				template: inline: {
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
		}
	}

	#ConfigMapKey: {
		name: string & !=""
		key:  string & !=""
	}

	parameter: close({
		// +usage=Harness in this namespace that runs the agent. The kagent chart creates kagent-default only in the kagent namespace.
		harness: *"kagent-default" | (string & !="")
		// +usage=An AgentTemplate in this namespace to take the prompt, model and tools from. Cannot be combined with the fields below.
		template?: string & !=""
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
