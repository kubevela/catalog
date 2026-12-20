"local-queue": {
	type:        "component"
	description: "A Kueue LocalQueue in the Application's namespace, submitting to a ClusterQueue the platform made. The ClusterQueue's namespace selector decides whether the queue admits anything."
	attributes: {
		workload: {
			definition: {
				apiVersion: "kueue.x-k8s.io/v1beta2"
				kind:       "LocalQueue"
			}
			type: "localqueues.kueue.x-k8s.io"
		}
		status: {
			healthPolicy: #"""
				isHealth: len([for c in *context.output.status.conditions | [] if c.type == "Active" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				message: [
					for c in *context.output.status.conditions | [] if c.type == "Active" && c.status != "True" {
						[if c.reason != _|_ if c.message != _|_ {"\(c.reason): \(c.message)"}, if c.reason != _|_ {c.reason}, "inactive"][0]
					},
					for c in *context.output.status.conditions | [] if c.type == "Active" && c.status == "True" {
						"Active, \(*context.output.status.pendingWorkloads | 0) pending, \(*context.output.status.admittedWorkloads | 0) admitted"
					},
					"Waiting for Kueue",
				][0]
				"""#
			details: #"""
				clusterQueue:      context.output.spec.clusterQueue
				pendingWorkloads:  "\(*context.output.status.pendingWorkloads | 0)"
				admittedWorkloads: "\(*context.output.status.admittedWorkloads | 0)"
				for f in *context.output.status.flavorsUsage | [] for r in f.resources {
					"usage.\(f.name).\(r.name)": "\(r.total)"
				}
				"""#
		}
	}
}

template: {
	_name: [if parameter.name != _|_ {parameter.name}, context.name][0]

	errs: [
		if _name == "default" && !parameter.defaultQueue {
			"a LocalQueue named default queues every workload in \(context.namespace) that names no queue: set defaultQueue: true to mean it"
		},
		if _name != "default" && parameter.defaultQueue {
			"defaultQueue applies to a LocalQueue named default, not \(_name)"
		},
	]

	output: {
		apiVersion: "kueue.x-k8s.io/v1beta2"
		kind:       "LocalQueue"
		metadata: name: _name
		spec: {
			clusterQueue: parameter.clusterQueue
			stopPolicy:   parameter.stop
		}
	}

	parameter: {
		// +usage=ClusterQueue to submit to, one the platform made with the kueue/v1alpha1/queue component. It admits this queue's workloads only if its namespaces include this one
		// +ui:label=Cluster Queue
		// +ui:placeholder=ml
		clusterQueue: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=Name of the LocalQueue, which the kueue/v1alpha1/queued trait's queue names. Default: the component's name. A LocalQueue named default queues every workload in the namespace that names no queue, so it needs defaultQueue
		// +ui:label=Name
		name?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Set true on a LocalQueue named default, to mean it: it queues every workload in its namespace that names no queue
		// +ui:label=Default Queue
		// +ui:advanced
		defaultQueue: *false | bool
		// +usage=Pause the queue: Hold admits nothing new, HoldAndDrain also evicts what it admitted. Default: None
		// +ui:label=Stop
		// +ui:advanced
		stop: *"None" | "Hold" | "HoldAndDrain"
	}
}
