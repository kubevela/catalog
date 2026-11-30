package main

import "encoding/json"

// Puts the Workload Kueue makes for a Job or a pod under it in the resource tree, where its admission conditions
// show. A rule for a parent KubeVela already knows adds to the children it lists.
_resourceTopology: {
	name: "kueue-resource-topology"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      "kueue-topology"
			namespace: "vela-system"
			labels: {
				"rules.oam.dev/resources":       "true"
				"rules.oam.dev/resource-format": "json"
			}
		}
		data: rules: json.Marshal([for parent in [{group: "batch", kind: "Job"}, {group: "", kind: "Pod"}] {
			parentResourceType: parent
			childrenResourceType: [{apiVersion: "kueue.x-k8s.io/v1beta2", kind: "Workload"}]
		}])
	}]
}
