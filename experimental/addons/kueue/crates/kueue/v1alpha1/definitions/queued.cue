queued: {
	type:        "trait"
	description: "Puts the component's workload in a Kueue LocalQueue, so it starts once the queue's quota allows."
	attributes: {
		appliesToWorkloads: ["*"]
		// A label on the object: Kueue copies it into the pod template itself.
		podDisruptive: false
		// A trait's status sees only its own outputs, not the workload it labels, so whether the workload waits shows
		// in the component's health.
		status: {
			customStatus: #"""
				message: [
					if parameter.priorityClass != _|_ {"Queued through \(parameter.queue) at priority \(parameter.priorityClass)"},
					"Queued through \(parameter.queue)",
				][0]
				"""#
			details: #"""
				queue: parameter.queue
				if parameter.priorityClass != _|_ {priorityClass: parameter.priorityClass}
				"""#
		}
	}
}

template: {
	_labels: {
		"kueue.x-k8s.io/queue-name": parameter.queue
		if parameter.priorityClass != _|_ {"kueue.x-k8s.io/priority-class": parameter.priorityClass}
		if parameter.maxExecutionTime != _|_ {"kueue.x-k8s.io/max-exec-time-seconds": "\(parameter.maxExecutionTime)"}
	}

	_isRayJob: context.output.apiVersion == "ray.io/v1" && context.output.kind == "RayJob"

	errs: [
		if context.output.kind == "DaemonSet" {"Kueue cannot queue a DaemonSet: put the kueue/v1alpha1/queued trait on a Deployment, StatefulSet, Job or CronJob"},
		if _isRayJob if (*context.output.spec.shutdownAfterJobFinishes | false) != true {
			"Kueue only runs a RayJob that shuts its cluster down when it finishes: set shutdownAfterJobFinishes"
		},
		// Kueue suspends a queued workload and lets it go on admission; a definition rendering suspend would write it
		// back on every state keep. A CronJob's own suspend pauses its schedule, which is the user's.
		if context.output.spec.jobTemplate == _|_ if context.output.spec.suspend != _|_ {
			"spec.suspend is Kueue's to set on a queued \(context.output.kind): leave it out"
		},
		if _isRayJob if context.output.spec.clusterSelector != _|_ {
			"Kueue cannot queue a RayJob on an existing RayCluster: give the RayJob its own cluster"
		},
	]

	patch: {
		// A CronJob's runs are queued, not the CronJob, so its Jobs carry the label.
		if context.output.spec.jobTemplate != _|_ {
			spec: jobTemplate: metadata: labels: _labels
		}
		if context.output.spec.jobTemplate == _|_ {
			metadata: labels: _labels
			if parameter.elastic {
				metadata: annotations: "kueue.x-k8s.io/elastic-job": "true"
			}
		}
	}

	parameter: {
		// +usage=LocalQueue in the component's namespace to submit to. Kueue refuses a change to it while the workload runs: scale a Deployment to 0, or let a Job finish, before moving it to another queue
		// +ui:label=Queue
		// +ui:placeholder=training
		queue: string
		// +usage=WorkloadPriorityClass for queueing and preemption, such as one made with the kueue/v1alpha1/priority-class component. A class that does not exist leaves the workload waiting
		// +ui:label=Priority Class
		priorityClass?: string
		// +usage=Longest a Job may run once admitted, in seconds, before Kueue evicts it
		// +ui:label=Max Execution Time
		maxExecutionTime?: int & >=1
		// +usage=Let the workload grow and shrink inside its quota once admitted, such as an autoscaling RayCluster or RayService. Needs Kueue's ElasticJobsViaWorkloadSlices feature gate, in the addon's featureGates
		// +ui:label=Elastic
		// +ui:advanced
		elastic: *false | bool
	}
}
