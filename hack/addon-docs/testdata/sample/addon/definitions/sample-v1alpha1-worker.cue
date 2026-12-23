"sample-v1alpha1-worker": {
	type:        "component"
	description: "Runs a sample worker as a Job."
	annotations: "definition.oam.dev/crate-full-name": "sample-v1alpha1-worker"
	labels: {
		"definition.oam.dev/crate":             "sample"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "worker"
	}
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
