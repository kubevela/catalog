package main

// Objects applied beside the Application, on the control plane.
outputs: "spiffe-id": spiffeIDTrait

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			if parameter.createNamespace {
				spireNamespace
			},
			spireCRDs,
			if parameter.tornjak.enabled {
				tornjakPolicy
			},
			spire,
			if _tornjakAuth {
				tornjakAuth
			},
			if _federates {
				spireFederation
			},
		]
		policies: [
			{
				type: "topology"
				name: "deploy-spire"
				properties: {
					// No namespace override: each component names the namespace
					// of its objects, and KubeVela refuses to apply a helmchart
					// component's objects under one.
					if parameter.clusters != _|_ {
						clusters: parameter.clusters
					}
					if parameter.clusters == _|_ {
						clusterLabelSelector: {}
					}
				}
			},
			{
				type: "take-over"
				name: "take-over-namespace"
				properties: rules: [{
					selector: resourceTypes: ["Namespace"]
				}]
			},
			{
				type: "shared-resource"
				name: "shared-namespace"
				properties: rules: [{
					selector: resourceTypes: ["Namespace"]
				}]
			},
			{
				// Deleting the namespace while Helm is still uninstalling the
				// releases in it leaves them stuck, so disabling keeps it.
				type: "garbage-collect"
				name: "keep-namespace"
				properties: rules: [{
					selector: resourceTypes: ["Namespace"]
					strategy: "never"
				}]
			},
		]
	}
}
