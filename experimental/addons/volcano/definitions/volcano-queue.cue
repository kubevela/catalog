"volcano-queue": {
	alias: ""
	annotations: {}
	attributes: {
		workload: {
			definition: {
				apiVersion: "scheduling.volcano.sh/v1beta1"
				kind:       "Queue"
			}
			type: "queues.scheduling.volcano.sh"
		}
		// As released, it reports no health; the message says what Volcano reports of the queue.
		status: customStatus: #"""
			_s: *context.output.status | {}
			message: [
				if _s.state == _|_ {"Waiting for Volcano"},
				"\(_s.state): \(*_s.running | 0) running, \(*_s.inqueue | 0) inqueue, \(*_s.pending | 0) pending",
			][0]
			"""#
	}
	description: "A Volcano Queue from Volcano's own fields, as in addon 1.0.0. New work is better on volcano/v1alpha1/queue, which types its resources and reports health."
	labels: {}
	type: "component"
}

template: {
	output: {
		kind:       "Queue"
		apiVersion: "scheduling.volcano.sh/v1beta1"
		metadata: {
			name: context.name
		}
		spec: {
			reclaimable: parameter.reclaimable
			weight:      parameter.weight
			capability:  parameter.capability
		}
	}
	parameter: {
		// +usage=Share of the cluster against other queues' weights. A soft constraint
		weight: *null | int
		// +usage=Let other queues reclaim what this queue uses beyond its share
		reclaimable: *null | bool
		// +usage=Most the queue may use, as a resource list. A hard constraint
		capability: *null | {...}
	}
}
