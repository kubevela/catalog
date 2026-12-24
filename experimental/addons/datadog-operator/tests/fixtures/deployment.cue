// A plain Deployment component for the trait tests to attach to.
deployment: {
	type: "component"
	attributes: workload: {
		definition: {apiVersion: "apps/v1", kind: "Deployment"}
		type: "deployments.apps"
	}
	attributes: status: healthPolicy: "isHealth: true"
}

template: {
	output: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: context.name
		spec: {
			selector: matchLabels: app: context.name
			template: {
				metadata: labels: app: context.name
				spec: containers: [{name: context.name, image: parameter.image}]
			}
		}
	}
	parameter: image: string
}
