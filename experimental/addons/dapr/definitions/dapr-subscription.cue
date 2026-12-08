"dapr-subscription": {
	type:        "trait"
	description: "Released in the dapr addon 1.0.0: a Dapr Subscription, v1alpha1, of the component's app to topic on pubsubname, delivered to route. New work takes dapr/v1alpha1/subscription."
	attributes: {
		appliesToWorkloads: ["deployments.apps"]
		podDisruptive: true
		status: customStatus: #"""
			message: "Delivers \(parameter.topic) from \(parameter.pubsubname) to \(parameter.route)"
			"""#
	}
}

template: {
	parameter: {
		// +usage=The topic
		topic: string
		// +usage=The app's path Dapr delivers messages to
		route: string
		// +usage=The pub/sub Component to subscribe through
		pubsubname: string
	}

	outputs: daprSubscription: {
		apiVersion: "dapr.io/v1alpha1"
		kind:       "Subscription"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			topic:      parameter.topic
			route:      parameter.route
			pubsubname: parameter.pubsubname
		}
		scopes: [
			context.name,
		]
	}
}
