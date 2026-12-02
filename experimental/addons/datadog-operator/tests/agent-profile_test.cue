import "vela/test"

_profile: {
	definition: "datadog-operator/v1alpha1/agent-profile"
	context: {name: "gpu-nodes", namespace: "datadog"}
}

"a profile for the nodes it matches, with its agent settings": test.#ComponentRender & _profile & {
	parameter: {
		nodes: [{key: "pool", operator: "In", values: ["gpu"]}]
		config: {
			features: gpu: enabled: true
			override: nodeAgent: containers: agent: resources: requests: cpu: "500m"
		}
	}
	expect: output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogAgentProfile"
		metadata: name: "gpu-nodes"
		spec: {
			profileAffinity: profileNodeAffinity: [{key: "pool", operator: "In", values: ["gpu"]}]
			config: {
				features: gpu: enabled: true
				override: nodeAgent: containers: agent: resources: requests: cpu: "500m"
			}
		} @exact()
	}
}

"refuses an operator node affinity doesn't have": test.#ComponentRender & _profile & {
	parameter: nodes: [{key: "pool", operator: "Like", values: ["gpu"]}]
	expect: error: =~"Like"
}

"refuses a profile that matches no nodes": test.#ComponentRender & _profile & {
	parameter: nodes: []
	expect: error:    =~"nodes"
}

"healthy once valid and applied": test.#ComponentStatus & _profile & {
	parameter: nodes: [{key: "pool", operator: "Exists"}]
	observed: output: status: {
		valid:   "True"
		applied: "True"
		createStrategy: {status: "Completed", nodesLabeled: 3, podsReady: 3, maxUnavailable: 1}
	}
	expect: {healthy: true, message: "Applied", details: {nodesLabeled: "3", podsReady: "3", createStrategy: "Completed"}}
}

"an Error condition counts only when True": test.#ComponentStatus & _profile & {
	parameter: nodes: [{key: "pool", operator: "Exists"}]
	observed: output: status: {
		valid:   "True"
		applied: "True"
		conditions: [{type: "DatadogAgentInternalReconcileError", status: "False", reason: "DatadogAgentInternal_reconcile_ok", message: "", lastTransitionTime: "2026-12-02T10:00:00Z"}]
	}
	expect: {healthy: true, message: "Applied"}
}

"an Error condition that is True says why": test.#ComponentStatus & _profile & {
	parameter: nodes: [{key: "pool", operator: "Exists"}]
	observed: output: status: {
		valid:   "True"
		applied: "False"
		conditions: [{type: "DatadogAgentInternalReconcileError", status: "True", reason: "DatadogAgentInternal_reconcile_error", message: "cannot label node pool-a", lastTransitionTime: "2026-12-02T10:00:00Z"}]
	}
	expect: {healthy: false, message: "DatadogAgentInternalReconcileError: cannot label node pool-a"}
}

"not healthy when invalid, saying why": test.#ComponentStatus & _profile & {
	parameter: nodes: [{key: "pool", operator: "Exists"}]
	observed: output: status: {
		valid:   "False"
		applied: "False"
		conditions: [{type: "Valid", status: "False", reason: "Invalid", message: "conflicts with profile cpu-nodes", lastTransitionTime: "2026-12-02T10:00:00Z"}]
	}
	expect: {healthy: false, message: "Valid: conflicts with profile cpu-nodes"}
}

"waiting for the operator names the switch that turns its controller on": test.#ComponentStatus & _profile & {
	parameter: nodes: [{key: "pool", operator: "Exists"}]
	expect: {healthy: false, message: "Waiting for the Datadog Operator: its profile controller is on with the addon's apiResources.agentProfiles"}
}
