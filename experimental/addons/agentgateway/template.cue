package main

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			gatewayAPI,
			agentgatewayCRDs,
			agentgatewayController,
		]
		policies: [
			{
				type: "topology"
				name: "deploy-topology"
				properties: {
					if parameter.clusters != _|_ {
						clusters: parameter.clusters
					}
					if parameter.clusters == _|_ {
						clusterLabelSelector: {}
					}
				}
			},
			{
				// KubeVela only looks at CRDs here and never writes or deletes them.
				// The Gateway API CRDs belong to the cluster, and agentgateway's own
				// CRDs are installed by Helm and are too large for KubeVela to apply.
				type: "read-only"
				name: "crds-are-read-only"
				properties: rules: [{
					selector: resourceTypes: ["CustomResourceDefinition"]
				}]
			},
		]
	}
}
