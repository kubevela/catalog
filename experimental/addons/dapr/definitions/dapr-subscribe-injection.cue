"dapr-subscribe-injection": {
	type:        "trait"
	description: "Released in the dapr addon 1.0.0: gives the component's pods a Dapr sidecar under the component's name, reaching the app on port. New work takes dapr/v1alpha1/sidecar."
	attributes: {
		appliesToWorkloads: ["deployments.apps"]
		podDisruptive: true
		status: customStatus: #"""
			message: "Dapr app \(context.name), reached on port \(parameter.port)"
			"""#
	}
}

template: {
	parameter: {
		// +usage=The port the app listens on, as text, for Dapr to deliver to
		port: string
	}

	patch: spec: template: metadata: annotations: {
		"dapr.io/enabled":  "true"
		"dapr.io/app-id":   context.name
		"dapr.io/app-port": parameter.port
	}
}
