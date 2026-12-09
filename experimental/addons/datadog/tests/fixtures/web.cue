// A minimal Deployment component, for the status of a trait that renders no outputs of its own.
web: {
	type: "component"
	attributes: workload: {
		definition: {apiVersion: "apps/v1", kind: "Deployment"}
		type: "deployments.apps"
	}
}

template: output: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	spec: {
		selector: matchLabels: app: context.name
		template: {
			metadata: labels: app: context.name
			spec: containers: [{name: context.name, image: "shop:1.4.2"}]
		}
	}
}
