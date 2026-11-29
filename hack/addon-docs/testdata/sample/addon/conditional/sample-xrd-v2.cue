// +if parameter.major == 2
// +if-text=major is 2
// +if-label=Sample 2
"sample-xrd": {
	type:        "component"
	description: "Defines a composite API for major 2."
	annotations: {}
	labels: {}
	attributes: workload: type: "autodetects.core.oam.dev"
}

template: {
	output: {
		apiVersion: "example.io/v2"
		kind:       "Definition"
		metadata: name: context.name
	}
	parameter: {
		// +usage=The API group
		group: string
		// +usage=Scope of the API (major 2)
		scope: *"Namespaced" | "Cluster"
	}
}
