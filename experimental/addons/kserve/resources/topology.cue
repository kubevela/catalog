package main

import "encoding/json"

// The objects KServe's controllers make for a model, which VelaUX's resource tree shows under it: KServe makes them,
// not KubeVela, so the tree finds them only through these rules. A kind whose CRD is missing is skipped.
_topology: {
	name: "kserve-topology"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      "kserve-topology"
			namespace: "vela-system"
			labels: {
				"rules.oam.dev/resources":       "true"
				"rules.oam.dev/resource-format": "json"
			}
		}
		data: rules: json.Marshal([{
			parentResourceType: {group: "serving.kserve.io", kind: "InferenceService"}
			childrenResourceType: [
				{apiVersion: "apps/v1", kind: "Deployment"},
				{apiVersion: "v1", kind: "Service"},
				{apiVersion: "autoscaling/v2", kind: "HorizontalPodAutoscaler"},
				{apiVersion: "networking.k8s.io/v1", kind: "Ingress"},
				{apiVersion: "gateway.networking.k8s.io/v1", kind: "HTTPRoute"},
				{apiVersion: "serving.knative.dev/v1", kind: "Service"},
			]
		}, {
			parentResourceType: {group: "serving.kserve.io", kind: "LLMInferenceService"}
			childrenResourceType: [
				{apiVersion: "apps/v1", kind: "Deployment"},
				{apiVersion: "leaderworkerset.x-k8s.io/v1", kind: "LeaderWorkerSet"},
				{apiVersion: "v1", kind: "Service"},
				{apiVersion: "gateway.networking.k8s.io/v1", kind: "HTTPRoute"},
				{apiVersion: "inference.networking.k8s.io/v1", kind: "InferencePool"},
			]
		}])
	}]
}
