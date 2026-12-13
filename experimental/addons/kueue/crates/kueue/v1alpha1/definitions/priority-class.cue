"priority-class": {
	type:        "component"
	description: "A Kueue WorkloadPriorityClass, the priority a queued workload takes for queueing and preemption, apart from its pods' priority."
	attributes: {
		workload: {
			definition: {
				apiVersion: "kueue.x-k8s.io/v1beta2"
				kind:       "WorkloadPriorityClass"
			}
			type: "workloadpriorityclasses.kueue.x-k8s.io"
		}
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
