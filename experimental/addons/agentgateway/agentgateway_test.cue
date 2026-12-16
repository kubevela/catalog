import "vela/test"

"checks for the Gateway API, then installs the CRD chart, then the controller": test.#AddonRender & {
	addon: "."
	expect: {
		components: {
			"gateway-api": {
				type: "k8s-objects"
				properties: objects: [
					{kind: "CustomResourceDefinition", metadata: name: "gatewayclasses.gateway.networking.k8s.io"},
					{kind: "CustomResourceDefinition", metadata: name: "gateways.gateway.networking.k8s.io"},
					{kind: "CustomResourceDefinition", metadata: name: "httproutes.gateway.networking.k8s.io"},
				]
			}
			"agentgateway-crds": {
				type: "helmchart"
				dependsOn: ["gateway-api"]
				properties: {
					chart: {source: "oci://cr.agentgateway.dev/charts/agentgateway-crds", version: "v1.7.0"}
					release: {name: "agentgateway-crds", namespace: "agentgateway-system"}
				}
			}
			agentgateway: {
				type: "helmchart"
				dependsOn: ["agentgateway-crds"]
				properties: {
					chart: {source: "oci://cr.agentgateway.dev/charts/agentgateway", version: "v1.7.0"}
					release: {name: "agentgateway", namespace: "agentgateway-system"}
					values?: _|_
				}
			}
		}
		application: spec: policies: [
			{type: "topology", properties: clusterLabelSelector: {}},
			{type: "read-only", properties: rules: [{selector: resourceTypes: ["CustomResourceDefinition"]}]},
		] @contains()
	}
}

"version, namespace, values and clusters follow the parameters": test.#AddonRender & {
	addon: "."
	parameter: {
		version:   "v1.7.1"
		namespace: "gateways"
		values: controller: logLevel: "debug"
		clusters: ["prod-us"]
	}
	expect: {
		components: {
			"agentgateway-crds": properties: {
				chart: version: "v1.7.1"
				release: namespace: "gateways"
			}
			agentgateway: properties: {
				chart: version: "v1.7.1"
				release: namespace: "gateways"
				values: controller: logLevel: "debug"
			}
		}
		application: spec: policies: [{type: "topology", properties: clusters: ["prod-us"]}] @contains()
	}
}
