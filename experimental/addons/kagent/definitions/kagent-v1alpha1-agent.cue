"kagent-v1alpha1-agent": {
	type:        "component"
	description: "A kagent agent: a model, a system prompt and, through the kagent/v1alpha1/tool-access trait, the tools it may call. kagent runs it as a Deployment that answers over A2A and in kagent's UI."
	annotations: "definition.oam.dev/crate-full-name": "kagent-v1alpha1-agent"
	labels: {
		"definition.oam.dev/crate":             "kagent"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "agent"
	}
	attributes: {
		crate:      "kagent"
		apiVersion: "v1alpha1"
		// Not agents.kagent.dev: the CLI applies an addon's definitions before its chart installs the Agent CRD,
		// and the definition webhook refuses a workload type it can't resolve.
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				isHealth: len([for c in _conditions if (c.type == "Accepted" || c.type == "Ready") && c.status == "True" {c}]) == 2
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				// Accepted first: an agent kagent refused has no Deployment to be ready.
				_down: [for t in ["Accepted", "Ready"] for c in _conditions if c.type == t && c.status != "True" {c}]
				_accepted: [for c in _conditions if c.type == "Accepted" && c.status == "True" {c}]
				message: [
					for c in _down if c.message != _|_ if c.message != "" {c.message},
					for c in _down if c.reason != _|_ {"\(c.type): \(c.reason)"},
					if len([for c in _conditions if (c.type == "Accepted" || c.type == "Ready") && c.status == "True" {c}]) == 2 {"Ready"},
					if len(_accepted) > 0 {"Waiting for its Deployment"},
					"Waiting for kagent",
				][0]
				"""#
			details: #"""
				model:   context.output.spec.declarative.modelConfig
				runtime: context.output.spec.declarative.runtime
				a2aPath: "/api/a2a/\(context.output.metadata.namespace)/\(context.output.metadata.name)"
				"""#
		}
	}
}

template: {
	_from: parameter.systemPromptFrom

	errs: [
		if parameter.systemPrompt == _|_ && _from == _|_ {"give the agent systemPrompt or systemPromptFrom"},
		if parameter.systemPrompt != _|_ && _from != _|_ {
			"systemPrompt and systemPromptFrom are two ways to give the prompt: choose one"
		},
		if _from != _|_ if len([for k in ["configMap", "secret"] if _from[k] != _|_ {k}]) != 1 {
			"systemPromptFrom reads exactly one of configMap or secret"
		},
		if parameter.shareWith != _|_ if parameter.shareWith.from == "Selector" && parameter.shareWith.namespaceLabels == _|_ {
			"shareWith from Selector needs namespaceLabels, the labels a namespace must carry"
		},
		if parameter.shareWith != _|_ if parameter.shareWith.from == "All" && parameter.shareWith.namespaceLabels != _|_ {
			"shareWith from All shares with every namespace: drop namespaceLabels"
		},
	]

	output: {
		apiVersion: "kagent.dev/v1alpha2"
		kind:       "Agent"
		metadata: name: context.name
		spec: {
			type: "Declarative"
			if parameter.description != _|_ {description: parameter.description}
			declarative: {
				modelConfig: parameter.model
				runtime:     parameter.runtime
				stream:      parameter.stream
				if parameter.systemPrompt != _|_ {systemMessage: parameter.systemPrompt}
				if _from != _|_ {
					systemMessageFrom: {
						if _from.configMap != _|_ {type: "ConfigMap", name: _from.configMap}
						if _from.secret != _|_ {type: "Secret", name: _from.secret}
						key: _from.key
					}
				}
				if parameter.a2aSkills != _|_ {
					a2aConfig: skills: [for s in parameter.a2aSkills {s & {id: s.name}}]
				}
				if parameter.memory != _|_ {
					memory: {modelConfig: parameter.memory.model, ttlDays: parameter.memory.ttlDays}
				}
			}
			if parameter.shareWith != _|_ {
				allowedNamespaces: {
					from: parameter.shareWith.from
					if parameter.shareWith.namespaceLabels != _|_ {selector: matchLabels: parameter.shareWith.namespaceLabels}
				}
			}
		}
	}

	parameter: {
		// +usage=Name of a kagent/v1alpha1/model (a ModelConfig) in this namespace. kagent's default-model-config lives in kagent's namespace alone
		// +ui:label=Model
		model: string
		// +usage=The agent's system prompt. Give this or systemPromptFrom
		// +ui:label=System Prompt
		systemPrompt?: string
		// +usage=Read the system prompt from a ConfigMap or Secret in this namespace instead
		// +ui:advanced
		// +ui:label=System Prompt From
		systemPromptFrom?: {
			// +usage=ConfigMap holding the prompt
			// +ui:label=ConfigMap
			configMap?: string
			// +usage=Secret holding the prompt
			// +ui:label=Secret
			secret?: string
			// +usage=Key holding the prompt
			// +ui:label=Key
			key: string
		}
		// +usage=What the agent does, shown on its A2A card and in kagent's UI
		// +ui:label=Description
		description?: string
		// +usage=The agent's runtime: go for kagent's Go runtime, python for its Python one (Google ADK)
		// +ui:label=Runtime
		runtime: *"go" | "python"
		// +usage=Stream replies as they are written. Default: false, since kagent 0.10 makes no tool calls while streaming from an Ollama model
		// +ui:label=Stream
		stream: *false | bool
		// +usage=Let agents in other namespaces use this agent as a tool. Default: this namespace alone
		// +ui:advanced
		// +ui:label=Share With
		shareWith?: {
			// +usage=Selector shares it with namespaces carrying namespaceLabels; All with every namespace
			// +ui:label=From
			from: *"Selector" | "All"
			// +usage=Labels a namespace must carry, with from Selector
			// +ui:label=Namespace Labels
			namespaceLabels?: [string]: string
		}
		// +usage=Skills on the agent's A2A card, for other agents and clients to discover
		// +ui:advanced
		// +ui:label=A2A Skills
		// +ui:rowKey=name
		a2aSkills?: [...{
			// +usage=Skill name, also its ID
			// +ui:label=Name
			name: string
			// +usage=What the skill does
			// +ui:label=Description
			description?: string
			// +usage=Tags to find it by
			// +ui:label=Tags
			tags?: [...string]
			// +usage=Example requests
			// +ui:label=Examples
			examples?: [...string]
		}]
		// +usage=Long-term memory, which needs the addon's memory parameter (an external PostgreSQL with pgvector)
		// +ui:advanced
		// +ui:label=Memory
		memory?: {
			// +usage=A kagent/v1alpha1/model in this namespace whose provider makes the embeddings
			// +ui:label=Model
			model: string
			// +usage=Days a memory is kept
			// +ui:label=TTL Days
			ttlDays: *15 | int & >=1
		}
	}
}
