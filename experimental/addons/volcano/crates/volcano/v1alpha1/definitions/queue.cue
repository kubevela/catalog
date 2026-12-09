queue: {
	type:        "component"
	description: "A Volcano Queue: a share of the cluster that jobs submit to, by weight, with a cap, a guarantee and a parent for hierarchy."
	attributes: {
		workload: {
			definition: {
				apiVersion: "scheduling.volcano.sh/v1beta1"
				kind:       "Queue"
			}
			type: "queues.scheduling.volcano.sh"
		}
		status: {
			healthPolicy: #"""
				isHealth: (*context.output.status.state | "") == "Open"
				"""#
			// Volcano 1.16 reports what a queue holds as allocated; older versions also counted its jobs.
			customStatus: #"""
				import "strings"

				_s: *context.output.status | {}
				_a: *_s.allocated | {}
				_held: [
					if _a.cpu != _|_ {"\(_a.cpu) CPU"},
					if _a.memory != _|_ {"\(_a.memory) memory"},
				]
				message: [
					if _s.state == _|_ {"Waiting for Volcano"},
					if len(_held) == 0 {"\(_s.state): nothing allocated"},
					"\(_s.state): \(strings.Join(_held, ", ")) allocated",
				][0]
				"""#
			details: #"""
				$s: *context.output.status | {}
				state: *$s.state | "Unknown"
				for k in ["running", "inqueue", "pending", "completed"] if $s[k] != _|_ {
					(k): "\($s[k])"
				}
				for r, q in *$s.allocated | {} {
					"allocated.\(r)": "\(q)"
				}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "scheduling.volcano.sh/v1beta1"
		kind:       "Queue"
		metadata: name: context.name
		spec: {
			weight:      parameter.weight
			reclaimable: parameter.reclaimable
			if parameter.capability != _|_ {capability: _resources & {_r: parameter.capability}}
			if parameter.deserved != _|_ {deserved: _resources & {_r: parameter.deserved}}
			if parameter.guarantee != _|_ {guarantee: resource: _resources & {_r: parameter.guarantee}}
			if parameter.parent != _|_ {parent: parameter.parent}
			if parameter.priority != _|_ {priority: parameter.priority}
		}
	}

	_resources: {
		_r: {...}
		if _r.cpu != _|_ {cpu: _r.cpu}
		if _r.memory != _|_ {memory: _r.memory}
		if _r.gpu != _|_ {(parameter.gpuResource): _r.gpu}
	}

	errs: [
		if context.name == "root" || context.name == "default" {
			"Volcano makes the root and default queues itself: name the component something else"
		},
		if parameter.parent != _|_ if parameter.parent == context.name {
			"queue \(context.name) can't be its own parent"
		},
	]

	#Resources: {
		// +usage=CPU, in cores (8) or millicores (500m)
		// +ui:label=CPU
		// +ui:type=CPU
		cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
		// +usage=Memory, in bytes or with a suffix such as Gi
		// +ui:label=Memory
		// +ui:type=Memory
		memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		// +usage=GPUs, counted as gpuResource
		// +ui:label=GPUs
		gpu?: int & >=0
	}

	parameter: {
		// +usage=Share of the cluster against other queues: a queue of weight 2 deserves twice what one of weight 1 does. Default: 1
		// +ui:label=Weight
		weight: *1 | int & >=1
		// +usage=Most the queue's jobs may use at once, however idle the cluster
		// +ui:label=Capability
		capability?: #Resources
		// +usage=What the queue deserves, which jobs in other queues may borrow while it's idle and give back when it needs it, under the capacity plugin
		// +ui:label=Deserved
		deserved?: #Resources
		// +usage=Resources kept for the queue alone, which no other queue borrows
		// +ui:label=Guarantee
		guarantee?: #Resources
		// +usage=Let other queues reclaim what this queue uses beyond its share. Default: true
		// +ui:label=Reclaimable
		reclaimable: *true | bool
		// +usage=Queue this one sits under, for hierarchical queues. Needs Volcano's capacity plugin with enableHierarchy in the scheduler's configuration. Default: root
		// +ui:advanced
		// +ui:label=Parent
		parent?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=Priority against other queues: higher is scheduled first and reclaimed from last
		// +ui:advanced
		// +ui:label=Priority
		priority?: int & >=0
		// +usage=Device resource GPUs are counted as. Default: nvidia.com/gpu
		// +ui:advanced
		// +ui:label=GPU Resource
		gpuResource: *"nvidia.com/gpu" | string
	}
}
