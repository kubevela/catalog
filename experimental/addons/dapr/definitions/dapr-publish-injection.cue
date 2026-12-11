"dapr-publish-injection": {
	type:        "trait"
	description: "Released in the dapr addon 1.0.0: gives the component's pods a Dapr sidecar under the component's name. New work takes dapr/v1alpha1/sidecar."
	attributes: {
		appliesToWorkloads: ["deployments.apps"]
		podDisruptive: true
		status: customStatus: #"""
			message: "Dapr app \(context.name), calling out only"
			"""#
	}
}

template: patch: spec: template: metadata: annotations: {
	"dapr.io/enabled": "true"
	"dapr.io/app-id":  context.name
}
