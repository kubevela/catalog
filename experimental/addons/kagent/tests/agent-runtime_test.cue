import "vela/test"

_runtime: {
	definition: "../definitions/kagent-v1alpha1-agent-runtime"
	context: {name: "triage", namespace: "team-a"}
	workload: {
		apiVersion: "kagent.dev/v1alpha2"
		kind:       "Agent"
		metadata: name: "triage"
		spec: {type: "Declarative", declarative: {modelConfig: "gpt", systemMessage: "hi"}}
	}
}

"runs the agent with a service account, replicas and resources": test.#TraitRender & _runtime & {
	parameter: {
		serviceAccountName: "triage-sa"
		replicas:           2
		resources: limits: memory: "512Mi"
	}
	expect: output: spec: declarative: {
		modelConfig: "gpt"
		deployment: {serviceAccountName: "triage-sa", replicas: 2, resources: limits: memory: "512Mi"}
	}
}

"a service account of its own, annotated for a cloud role": test.#TraitRender & _runtime & {
	parameter: serviceAccount: annotations: "eks.amazonaws.com/role-arn": "arn:aws:iam::123456789012:role/triage"
	expect: output: spec: declarative: deployment: {
		serviceAccountConfig: annotations: "eks.amazonaws.com/role-arn": "arn:aws:iam::123456789012:role/triage"
		serviceAccountName?: _|_
	}
}

"env from Secrets only": test.#TraitRender & _runtime & {
	parameter: secretEnv: [{name: "GITHUB_TOKEN", secret: {name: "github", key: "token"}}]
	expect: output: spec: declarative: deployment: env: [{name: "GITHUB_TOKEN", valueFrom: secretKeyRef: {name: "github", key: "token"}}]
}

"node placement and pull secrets": test.#TraitRender & _runtime & {
	parameter: {
		nodeSelector: pool: "agents"
		tolerations: [{key: "agents", operator: "Exists", effect: "NoSchedule"}]
		imagePullSecrets: ["regcred"]
	}
	expect: output: spec: declarative: deployment: {
		nodeSelector: pool: "agents"
		tolerations: [{key: "agents", operator: "Exists", effect: "NoSchedule"}]
		imagePullSecrets: [{name: "regcred"}]
	}
}

"refuses a named service account beside one of its own": test.#TraitRender & _runtime & {
	parameter: {serviceAccountName: "triage-sa", serviceAccount: annotations: a: "b"}
	expect: error: =~"serviceAccountName and serviceAccount are two ways to give the agent its identity: choose one"
}

"refuses a runtime that sets nothing": test.#TraitRender & _runtime & {
	parameter: {}
	expect: error: =~"set at least one of"
}

"refuses a second runtime on one agent": test.#TraitRender & _runtime & {
	workload: spec: declarative: deployment: replicas: 3
	parameter: replicas: 2
	expect: error:       =~"this agent has a runtime from another kagent/v1alpha1/agent-runtime trait already: put it in one"
}

"refuses a plain env value": test.#TraitRender & _runtime & {
	parameter: secretEnv: [{name: "GITHUB_TOKEN", value: "ghp_x"}]
	expect: error: {
		message: =~"value"
		message: !~"ghp_x"
	}
}

// A trait without outputs has its status read beside its component's.
_onAgent: {
	definition: "../definitions/kagent-v1alpha1-agent"
	context: {name: "triage", namespace: "team-a"}
	parameter: {model: "gpt", systemPrompt: "hi"}
}

"the message says how the agent runs": test.#ComponentStatus & _onAgent & {
	traits: [{definition: "../definitions/kagent-v1alpha1-agent-runtime", parameter: {serviceAccountName: "triage-sa", replicas: 2}}]
	expect: traits: "kagent-v1alpha1-agent-runtime": {message: "Runs with service account triage-sa, 2 replicas", details: serviceAccount: "triage-sa"}
}

"an own service account, and one Secret's env": test.#ComponentStatus & _onAgent & {
	traits: [{definition: "../definitions/kagent-v1alpha1-agent-runtime", parameter: {serviceAccount: annotations: a: "b", secretEnv: [{name: "T", secret: {name: "s", key: "k"}}]}}]
	expect: traits: "kagent-v1alpha1-agent-runtime": {message: "Runs with its own service account, annotated, 1 env from a Secret", details: serviceAccount: "triage"}
}

"resources alone": test.#ComponentStatus & _onAgent & {
	traits: [{definition: "../definitions/kagent-v1alpha1-agent-runtime", parameter: resources: limits: memory: "512Mi"}]
	expect: traits: "kagent-v1alpha1-agent-runtime": {message: "Runs with resources set", details: serviceAccount: "triage"}
}

"refuses a component that is not a kagent agent": test.#TraitRender & {
	definition: "../definitions/kagent-v1alpha1-agent-runtime"
	context: {name: "triage", namespace: "team-a"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "web", spec: {}}
	parameter: replicas: 2
	expect: error:       =~"kagent/v1alpha1/agent-runtime runs a kagent/v1alpha1/agent component, and this one renders a Deployment"
}
