parameter: {
	// +usage=OCI repository that hosts the kagent Helm charts.
	chartRepo: *"oci://ghcr.io/kagent-dev/kagent/helm" | string
	// +usage=Version of the kagent-crds and kagent charts.
	chartVersion: *"1.0.1" | string
	// +usage=Default model provider: openAI, anthropic, azureOpenAI, ollama, mistral and so on, as the kagent chart names them.
	defaultProvider: *"openAI" | string
	// +usage=Default model name for the OpenAI provider.
	openAIModel: *"gpt-5-mini" | string
	// +usage=Name of a Secret in the vela-system namespace (where the addon Application is) whose values.yaml key holds chart values such as providers.openAI.apiKey. Keep it out of Git (External Secrets, Sealed Secrets).
	valuesSecret: *"kagent-provider-values" | (string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$" & =~"^.{1,253}$")
	// +usage=Substrate worker image for the default WorkerPool (gVisor sandbox class).
	workerImage: *"ghcr.io/kagent-dev/substrate/ateworker-gvisor:v1.0.0@sha256:ba3b63e1d307f7dc5e5191d586811c8736bd3f69ec6209f5f4ea061fed5ffeee" | string
	// +usage=Image with kubectl, used by the database setup Job. Keep its minor version within one of the cluster's.
	kubectlImage: *"alpine/k8s:1.36.7@sha256:43858221294d9744b8782bd5f7b11da782e9f635d3a7e07738800f8482a5a757" | string
}
