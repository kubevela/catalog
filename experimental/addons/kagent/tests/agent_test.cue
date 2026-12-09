import "vela/test"

_agent: {
	definition: "../crates/kagent/v1alpha1/definitions/agent"
	context: {name: "triage", namespace: "team-a"}
}

_triage: {model: "gpt", systemPrompt: "You help team-a's on-call engineer."}

"a declarative agent on a model, with its prompt": test.#ComponentRender & _agent & {
	parameter: _triage & {description: "Answers questions about team-a's workloads"}
	expect: output: {
		apiVersion: "kagent.dev/v1alpha2"
		kind:       "Agent"
		metadata: name: "triage"
		spec: {
			type:        "Declarative"
			description: "Answers questions about team-a's workloads"
			declarative: {
				modelConfig:   "gpt"
				systemMessage: "You help team-a's on-call engineer."
				runtime:       "go"
				stream:        false
				tools?:        _|_
				deployment?:   _|_
			}
			allowedNamespaces?: _|_
		}
	}
}

"the prompt from a ConfigMap": test.#ComponentRender & _agent & {
	parameter: {model: "gpt", systemPromptFrom: {configMap: "prompts", key: "triage.md"}}
	expect: output: spec: declarative: {
		systemMessageFrom: {type: "ConfigMap", name: "prompts", key: "triage.md"}
		systemMessage?: _|_
	}
}

"the prompt from a Secret": test.#ComponentRender & _agent & {
	parameter: {model: "gpt", systemPromptFrom: {secret: "prompts", key: "triage"}}
	expect: output: spec: declarative: systemMessageFrom: {type: "Secret", name: "prompts", key: "triage"}
}

"the python runtime, streaming": test.#ComponentRender & _agent & {
	parameter: _triage & {runtime: "python", stream: true}
	expect: output: spec: declarative: {runtime: "python", stream: true}
}

"shareWith lets labelled namespaces use the agent as a tool": test.#ComponentRender & _agent & {
	parameter: _triage & {shareWith: namespaceLabels: team: "platform"}
	expect: output: spec: allowedNamespaces: {from: "Selector", selector: matchLabels: team: "platform"}
}

"shareWith All lets every namespace use it": test.#ComponentRender & _agent & {
	parameter: _triage & {shareWith: from: "All"}
	expect: output: spec: allowedNamespaces: {from: "All", selector?: _|_}
}

"skills go on the agent's A2A card": test.#ComponentRender & _agent & {
	parameter: _triage & {a2aSkills: [{name: "triage", description: "Looks into a failing workload", tags: ["k8s"], examples: ["Why is shop-web crashing?"]}]}
	expect: output: spec: declarative: a2aConfig: skills: [{id: "triage", name: "triage", description: "Looks into a failing workload", tags: ["k8s"], examples: ["Why is shop-web crashing?"]}]
}

"long-term memory on an embedding model": test.#ComponentRender & _agent & {
	parameter: _triage & {memory: model: "embeddings"}
	expect: output: spec: declarative: memory: {modelConfig: "embeddings", ttlDays: 15}
}

"refuses an agent with no prompt": test.#ComponentRender & _agent & {
	parameter: model: "gpt"
	expect: error:    =~"give the agent systemPrompt or systemPromptFrom"
}

"refuses both a prompt and a prompt source": test.#ComponentRender & _agent & {
	parameter: _triage & {systemPromptFrom: {configMap: "prompts", key: "triage.md"}}
	expect: error: =~"systemPrompt and systemPromptFrom are two ways to give the prompt: choose one"
}

"refuses a prompt source of both kinds": test.#ComponentRender & _agent & {
	parameter: {model: "gpt", systemPromptFrom: {configMap: "prompts", secret: "prompts", key: "triage"}}
	expect: error: =~"systemPromptFrom reads exactly one of configMap or secret"
}

"refuses an agent without a model": test.#ComponentRender & _agent & {
	parameter: systemPrompt: "hi"
	expect: error:           =~"model"
}

"refuses a Selector share with no labels": test.#ComponentRender & _agent & {
	parameter: _triage & {shareWith: from: "Selector"}
	expect: error: =~"shareWith from Selector needs namespaceLabels"
}

"ready once accepted and its Deployment is ready": test.#ComponentStatus & _agent & {
	parameter: _triage
	observed: output: status: conditions: [
		{type: "Accepted", status: "True", reason: "Reconciled"},
		{type: "Ready", status: "True", message: "Deployment is ready"},
	]
	expect: {healthy: true, message: "Ready"}
}

"not ready while its pods start": test.#ComponentStatus & _agent & {
	parameter: _triage
	observed: output: status: conditions: [
		{type: "Accepted", status: "True", reason: "Reconciled"},
		{type: "Ready", status: "False", reason: "DeploymentNotReady", message: "Deployment is not ready, 0/1 pods are ready"},
	]
	expect: {healthy: false, message: "Deployment is not ready, 0/1 pods are ready"}
}

"not accepted says why, ahead of readiness": test.#ComponentStatus & _agent & {
	parameter: _triage
	observed: output: status: conditions: [
		{type: "Ready", status: "False", reason: "DeploymentNotFound", message: "Deployment not found"},
		{type: "Accepted", status: "False", reason: "ReconcileFailed", message: "RemoteMCPServer kagent/kagent-tool-server does not allow namespace team-a"},
	]
	expect: {healthy: false, message: "RemoteMCPServer kagent/kagent-tool-server does not allow namespace team-a"}
}

"a false condition with no message gives its reason": test.#ComponentStatus & _agent & {
	parameter: _triage
	observed: output: status: conditions: [{type: "Accepted", status: "False", reason: "ReconcileFailed"}]
	expect: {healthy: false, message: "Accepted: ReconcileFailed"}
}

"accepted alone is not ready": test.#ComponentStatus & _agent & {
	parameter: _triage
	observed: output: status: conditions: [{type: "Accepted", status: "True", reason: "Reconciled"}]
	expect: {healthy: false, message: "Waiting for its Deployment"}
}

"waits for kagent before it has looked": test.#ComponentStatus & _agent & {
	parameter: _triage
	expect: {healthy: false, message: "Waiting for kagent"}
}

"details name the model, runtime and A2A path": test.#ComponentStatus & _agent & {
	parameter: _triage
	observed: output: status: conditions: [{type: "Accepted", status: "True"}, {type: "Ready", status: "True"}]
	expect: details: {model: "gpt", runtime: "go", a2aPath: "/api/a2a/team-a/triage"}
}
