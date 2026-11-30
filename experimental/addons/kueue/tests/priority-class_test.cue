import "vela/test"

_class: {
	definition: "../crates/kueue/v1alpha1/definitions/priority-class"
	context: {name: "high", namespace: "platform"}
}

"a WorkloadPriorityClass named for the component": test.#ComponentRender & _class & {
	parameter: {value: 1000, description: "Interactive inference, ahead of training"}
	expect: {
		output: {
			apiVersion: "kueue.x-k8s.io/v1beta2"
			kind:       "WorkloadPriorityClass"
			metadata: name: "high"
			value:       1000
			description: "Interactive inference, ahead of training"
		}
		outputs: {} @exact()
	}
}

"name sets the class's, and the description is optional": test.#ComponentRender & _class & {
	parameter: {name: "batch-low", value: -10}
	expect: output: {metadata: name: "batch-low", value: -10, description?: _|_}
}

"refuses a class with no value": test.#ComponentRender & _class & {
	parameter: {}
	expect: error: =~"value"
}

"healthy once created, saying its value": test.#ComponentStatus & _class & {
	parameter: value: 1000
	expect: {healthy: true, message: "Priority 1000"}
}
