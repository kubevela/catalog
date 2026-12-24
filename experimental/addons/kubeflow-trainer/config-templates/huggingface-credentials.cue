metadata: {
	name:        "huggingface-credentials"
	alias:       "HuggingFace Credentials"
	description: "A HuggingFace access token, for a TrainJob to fetch a private or gated dataset or model. Create it in the job's namespace and name it in the job's dataset or model credentials"
	sensitive:   true
	scope:       "project"
}

template: {
	// The Secret Trainer's initializers read through the TrainJob's secretRef, each key as an environment variable.
	output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		type: "Opaque"
		stringData: ACCESS_TOKEN: parameter.token
	}

	parameter: {
		// +usage=A HuggingFace access token with read access to the dataset or model
		// +ui:label=Token
		// +ui:type=Password
		token: =~"."
	}
}
