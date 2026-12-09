package main

import "encoding/json"

// Lets the resource graph and vela status --tree follow a model down to the pods KAITO runs it in.
resourceTopology: {
	type: "k8s-objects"
	name: "kaito-resource-topology"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      "kaito-topology"
			namespace: "vela-system"
			labels: {
				"rules.oam.dev/resources":       "true"
				"rules.oam.dev/resource-format": "json"
			}
		}
		data: rules: json.Marshal([{
			parentResourceType: {group: "kaito.sh", kind: "Workspace"}
			childrenResourceType: [
				{apiVersion: "apps/v1", kind: "StatefulSet"},
				{apiVersion: "apps/v1", kind: "Deployment"},
				{apiVersion: "batch/v1", kind: "Job"},
				{apiVersion: "v1", kind: "Service"},
			]
		}, {
			parentResourceType: {group: "kaito.sh", kind: "InferenceSet"}
			childrenResourceType: [{apiVersion: "kaito.sh/v1beta1", kind: "Workspace"}]
		}])
	}]
}
