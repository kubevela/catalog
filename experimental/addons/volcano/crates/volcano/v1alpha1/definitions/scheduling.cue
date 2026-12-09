scheduling: {
	type:        "trait"
	description: "Hands a Deployment's, StatefulSet's or Job's pods to Volcano, in a queue, optionally as a gang that starts together or not at all."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "jobs.batch"]
		// The scheduler and queue are in the pod template, so the pods are replaced.
		podDisruptive: true
		// A trait's status sees only its own outputs, not the workload it patches, so whether the pods are scheduled shows
		// in the component's health.
		status: {
			// A status sees the properties as written, without the parameters' defaults.
			customStatus: #"""
				_queue: *parameter.queue | "default"
				_scheduler: *parameter.schedulerName | "volcano"
				message: [
					if parameter.minAvailable != _|_ {"Scheduled by \(_scheduler) in queue \(_queue), gang of \(parameter.minAvailable)"},
					"Scheduled by \(_scheduler) in queue \(_queue)",
				][0]
				"""#
			details: #"""
				queue:         *parameter.queue | "default"
				schedulerName: *parameter.schedulerName | "volcano"
				if parameter.minAvailable != _|_ {minAvailable: "\(parameter.minAvailable)"}
				"""#
		}
	}
}

template: {
	patch: {
		// Volcano makes a PodGroup per owner of the pods, a Deployment's ReplicaSet, a StatefulSet or a Job, and reads its
		// size from that owner's annotations, which a ReplicaSet copies from its Deployment.
		if parameter.minAvailable != _|_ {
			metadata: annotations: "scheduling.volcano.sh/group-min-member": "\(parameter.minAvailable)"
		}
		spec: template: {
			metadata: annotations: "scheduling.volcano.sh/queue-name": parameter.queue
			spec: {
				schedulerName: parameter.schedulerName
				if parameter.priorityClassName != _|_ {priorityClassName: parameter.priorityClassName}
			}
		}
	}

	parameter: {
		// +usage=Queue the pods are scheduled in, such as one made with the volcano/v1alpha1/queue component. Default: default, the queue Volcano makes itself
		// +ui:label=Queue
		// +ui:placeholder=default
		queue: *"default" | string
		// +usage=Pods that must fit at once before any of them starts, a gang. Default: none, each pod scheduled alone
		// +ui:label=Min Available
		minAvailable?: int & >=1
		// +usage=PriorityClass for the pods, used to order and preempt within and across queues
		// +ui:label=Priority Class
		priorityClassName?: string
		// +usage=Scheduler to hand the pods to, if Volcano was installed under another name. Default: volcano
		// +ui:advanced
		// +ui:label=Scheduler Name
		schedulerName: *"volcano" | string
	}
}
