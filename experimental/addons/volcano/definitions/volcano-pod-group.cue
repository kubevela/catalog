"volcano-pod-group": {
	alias: ""
	annotations: {}
	attributes: {
		workload: {
			definition: {
				apiVersion: "scheduling.volcano.sh/v1beta1"
				kind:       "PodGroup"
			}
			type: "podgroups.scheduling.volcano.sh"
		}
		// As released, it reports no health; the message says what Volcano reports of the group.
		status: customStatus: #"""
			_s: *context.output.status | {}
			message: [
				if _s.phase == _|_ {"Waiting for Volcano"},
				"\(_s.phase): \(*_s.running | 0) running, \(*_s.succeeded | 0) succeeded, \(*_s.failed | 0) failed",
			][0]
			"""#
	}
	description: "A Volcano PodGroup from Volcano's own fields, as in addon 1.0.0: pods naming it start together. The volcano/v1alpha1/scheduling trait makes one for a workload's pods instead."
	labels: {}
	type: "component"
}

template: {
	output: {
		kind:       "PodGroup"
		apiVersion: "scheduling.volcano.sh/v1beta1"
		metadata: {
			name: context.name
		}
		spec: {
			queue:             parameter.queue
			minMember:         parameter.minMember
			minResources:      parameter.minResources
			priorityClassName: parameter.priorityClassName
		}
	}
	parameter: {
		// +usage=Queue the PodGroup belongs to, which must be Open
		queue: *null | string
		// +usage=PriorityClass of the PodGroup, which orders the groups in a queue. system-node-critical and system-cluster-critical are reserved
		priorityClassName: *null | string
		// +usage=Least resources the PodGroup needs to run, as a resource list: none of its pods start until they fit
		minResources: *null | {...}
		// +usage=Least pods that must run: none start until that many fit
		minMember: *null | int
	}
}
