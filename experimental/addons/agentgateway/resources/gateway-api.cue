package main

// A check, not an install. The read-only policy in template.cue makes KubeVela
// look for these CRDs without creating them, so enabling the addon stops here,
// with a message naming the missing CRD, on a cluster without the Gateway API.
gatewayAPI: {
	name: "gateway-api"
	type: "k8s-objects"
	properties: objects: [for n in ["gatewayclasses", "gateways", "httproutes"] {
		apiVersion: "apiextensions.k8s.io/v1"
		kind:       "CustomResourceDefinition"
		metadata: name: "\(n).gateway.networking.k8s.io"
	}]
}
