"kueue-v1alpha1-priority-class": {
	type:        "component"
	description: "A Kueue WorkloadPriorityClass, the priority a queued workload takes for queueing and preemption, apart from its pods' priority."
	annotations: "definition.oam.dev/crate-full-name": "kueue-v1alpha1-priority-class"
	labels: {
		"definition.oam.dev/crate":             "kueue"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "priority-class"
	}
	attributes: {
		crate:      "kueue"
		apiVersion: "v1alpha1"
		// The admission webhook resolves a workload kind through the API server, and the chart's CRDs arrive after the
		// addon's definitions, so the kind is autodetected from what the template renders.
		workload: type: "autodetects.core.oam.dev"
		status: customStatus: #"""
			message: "Priority \(context.output.value)"
			"""#
	}
}

template: {
	output: {
		apiVersion: "kueue.x-k8s.io/v1beta2"
		kind:       "WorkloadPriorityClass"
		metadata: name: [if parameter.name != _|_ {parameter.name}, context.name][0]
		value: parameter.value
		if parameter.description != _|_ {description: parameter.description}
	}

	parameter: {
		// +usage=Name of the class, which the kueue/v1alpha1/queued trait's priorityClass names. Classes are cluster scoped. Default: the component's name
		// +ui:label=Name
		name?: string
		// +usage=Priority: a higher value is admitted first, and may preempt lower ones where the queue allows
		// +ui:label=Value
		value: int
		// +usage=What the class is for
		// +ui:label=Description
		description?: string
	}
}
