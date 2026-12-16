parameter: {
	// +usage=Namespace the agentgateway controller is installed into
	namespace: *"agentgateway-system" | string
	// +usage=Version of agentgateway, which is also the version of its two Helm charts
	version: *"v1.7.0" | string
	// +usage=Extra Helm values for the agentgateway controller chart
	values?: {...}
	// +usage=Clusters to install agentgateway on. Every cluster when not set
	clusters?: [...string]
}
