worker: {
	type:        "component"
	description: "Runs a sample worker as a Job."
	attributes: {
		crate:      "sample"
		apiVersion: "v1alpha1"
		workload: definition: {
			apiVersion: "batch/v1"
			kind:       "Job"
		}
	}
}

template: {
	output: {
		apiVersion: "batch/v1"
		kind:       "Job"
		metadata: name: context.name
	}
	parameter: {
		// +usage=Image to run
		image: string
	}
}
