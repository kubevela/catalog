// +if parameter.major == 1
// +if-text=major is 1
// +if-label=Sample 1
"sample-xrd": {
	type:        "component"
	description: "Defines a composite API for major 1."
	annotations: {}
	labels: {}
	attributes: workload: type: "autodetects.core.oam.dev"
}

template: {
	output: {
		apiVersion: "example.io/v1"
		kind:       "Definition"
		metadata: name: context.name
	}
	parameter: {
		// +usage=The API group
		group: string
		// +usage=Claim names (major 1 only)
		claimNames?: [...string]
	}
}
