// +if-text=major is 2
// +if-label=Sample 2
// +if parameter.major == 2
"sample-policy": {
	type:        "component"
	description: "Activates only the APIs you list."
	annotations: {}
	labels: {}
	attributes: workload: type: "autodetects.core.oam.dev"
}

template: {
	output: {
		apiVersion: "example.io/v2"
		kind:       "Policy"
		metadata: name: context.name
	}
	parameter: {
		// +usage=APIs to activate
		activate: [...string]
	}
}
