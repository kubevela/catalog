"volcano-job": {
	alias: ""
	annotations: {}
	attributes: {
		workload: {
			definition: {
				apiVersion: "batch.volcano.sh/v1alpha1"
				kind:       "Job"
			}
			type: "jobs.batch.volcano.sh"
		}
		// As released, it reports no health; the message says what Volcano does with the Job.
		status: customStatus: #"""
			_s: *context.output.status | {}
			_phase: *_s.state.phase | ""
			message: [
				if _phase == "" {"Waiting for Volcano"},
				"\(_phase): \(*_s.running | 0) running, \(*_s.pending | 0) pending, \(*_s.succeeded | 0) succeeded, \(*_s.failed | 0) failed",
			][0]
			"""#
	}
	description: "A Volcano Job from Volcano's own fields, as in addon 1.0.0. New work is better on volcano/v1alpha1/job, which types its tasks and reports health."
	labels: {}
	type: "component"
}

template: {
	output: {
		kind:       "Job"
		apiVersion: "batch.volcano.sh/v1alpha1"
		metadata: {
			name: context.name
		}
		spec: {
			schedulerName:     parameter.schedulerName
			minAvailable:      parameter.minAvailable
			volumes:           parameter.volumes
			tasks:             parameter.tasks
			policies:          parameter.policies
			plugins:           parameter.plugins
			queue:             parameter.queue
			maxRetry:          parameter.maxRetry
			priorityClassName: parameter.priorityClassName
		}
	}
	parameter: {
		// +usage=Scheduler for the Job: volcano, or default-scheduler
		schedulerName: *null | string
		// +usage=Pods that must run for the Job to count as running
		minAvailable: *null | int
		// +usage=Volumes the Job mounts, as in Volcano's Job spec
		volumes: *null | [...]
		// +usage=The Job's tasks, as in Volcano's Job spec
		tasks: *null | [...]
		// +usage=What happens to the Job on an event, for every task that sets no policies of its own
		policies: *null | [...]
		// +usage=Volcano plugins for the Job, such as ssh, svc and env
		plugins: *null | {...}
		// +usage=Queue the Job belongs to
		queue: *null | string
		// +usage=PriorityClass of the Job, for preemption
		priorityClassName: *null | string
		// +usage=Times the Job may be retried
		maxRetry: *null | int
	}
}
