metadata: {
	name:        "vector-sink-credentials"
	alias:       "Vector Sink Credentials"
	description: "The credentials the vector addon's platform sinks read, by key. Name the Config vector-sink-credentials and distribute it to the vector namespace of each cluster the addon runs on."
	sensitive:   true
	scope:       "system"
}

template: {
	output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		type:       "Opaque"
		stringData: parameter.credentials
	}

	parameter: {
		// +usage=Each credential by the key a platform sink's credentials name, such as loki-password
		// +ui:label=Credentials
		credentials: [=~"^[-._a-zA-Z0-9]+$"]: string
	}
}
