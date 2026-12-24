"dapr-publish-message-broker": {
	type:        "trait"
	description: "Released in the dapr addon 1.0.0: a Dapr Component beside the component, written as Dapr's own fields. New work takes the dapr/v1alpha1 component definitions, whose fields are typed and whose credentials come only by reference."
	attributes: {
		appliesToWorkloads: ["deployments.apps"]
		podDisruptive: true
		status: customStatus: #"""
			message: "Dapr Component \(parameter.name), \(parameter.type) \(parameter.version)"
			"""#
	}
}

template: {
	parameter: {
		// +usage=The Component's name
		name: string
		// +usage=Dapr's component type, such as pubsub.redis
		type: string
		// +usage=The component's version, such as v1
		version: string
		// +usage=The component's metadata, as Dapr takes it: a value, or a secretKeyRef to a Secret. Give a credential as a secretKeyRef, never as a value
		metadata: [...{
			// +usage=The field's name
			name: string
			// +usage=The field's value
			value?: _
			// +usage=A Secret holding the field's value
			secretKeyRef?: {
				// +usage=The Secret's name
				name: string
				// +usage=The key within it
				key: string
			}
		}]
	}

	outputs: daprComponent: {
		apiVersion: "dapr.io/v1alpha1"
		kind:       "Component"
		metadata: {
			name:      parameter.name
			namespace: context.namespace
		}
		spec: {
			type:     parameter.type
			version:  parameter.version
			metadata: parameter.metadata
		}
	}
}
