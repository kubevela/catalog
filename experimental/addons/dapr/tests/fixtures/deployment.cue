// A minimal Deployment component, for the status of a trait that renders no outputs of its own.
deployment: {
	type: "component"
	attributes: workload: {
		definition: {apiVersion: "apps/v1", kind: "Deployment"}
		type: "deployments.apps"
	}
}

template: output: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	spec: template: spec: containers: [{name: context.name, image: "shop:1.0"}]
}
