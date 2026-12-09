package main

import "encoding/json"

// Rules for VelaUX's resource tree: kagent makes a Deployment and Service for each Agent, and kmcp for each MCPServer.
_resourceTopology: {
	name: "kagent-resource-topology"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      "kagent-topology"
			namespace: "vela-system"
			labels: {
				"rules.oam.dev/resources":       "true"
				"rules.oam.dev/resource-format": "json"
			}
		}
		data: rules: json.Marshal([for k in ["Agent", "MCPServer"] {
			parentResourceType: {group: "kagent.dev", kind: k}
			childrenResourceType: [
				{apiVersion: "apps/v1", kind: "Deployment"},
				{apiVersion: "v1", kind: "Service"},
			]
		}])
	}]
}
