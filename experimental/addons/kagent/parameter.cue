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
	valuesSecret: *"kagent-provider-values" | string
	// +usage=Substrate worker image for the default WorkerPool (gVisor sandbox class).
	workerImage: *"ghcr.io/kagent-dev/substrate/ateworker-gvisor:v1.0.0" | string
	// +usage=Image with kubectl, used by the database setup Job.
	kubectlImage: *"alpine/k8s:1.35.5" | string
}
