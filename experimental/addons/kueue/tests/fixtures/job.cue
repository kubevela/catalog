// A minimal Job component, for the status of a trait that renders no outputs of its own.
job: {
	type: "component"
	attributes: workload: {
		definition: {apiVersion: "batch/v1", kind: "Job"}
		type: "jobs.batch"
	}
}

template: output: {
	apiVersion: "batch/v1"
	kind:       "Job"
	spec: template: spec: {
		restartPolicy: "Never"
		containers: [{name: context.name, image: "trainer:1.4"}]
	}
}
