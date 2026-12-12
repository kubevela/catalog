package main

_charts: "oci://cr.agentgateway.dev/charts"

// agentgateway's own CRDs: AgentgatewayBackend, AgentgatewayPolicy,
// AgentgatewayParameters and AgentgatewayModel.
agentgatewayCRDs: {
	name: "agentgateway-crds"
	type: "helmchart"
	dependsOn: ["gateway-api"]
	properties: {
		chart: {
			source:  "\(_charts)/agentgateway-crds"
			version: parameter.version
		}
		release: {
			name:      "agentgateway-crds"
			namespace: parameter.namespace
		}
	}
}

// The controller. It watches Gateways of class agentgateway and starts a
// proxy for each one.
agentgatewayController: {
	name: "agentgateway"
	type: "helmchart"
	dependsOn: ["agentgateway-crds"]
	properties: {
		chart: {
			source:  "\(_charts)/agentgateway"
			version: parameter.version
		}
		release: {
			name:      "agentgateway"
			namespace: parameter.namespace
		}
		if parameter.values != _|_ {
			values: parameter.values
		}
		healthStatus: [{
			resource: {
				kind: "Deployment"
				name: "agentgateway"
			}
			condition: type: "Available"
		}]
	}
}
