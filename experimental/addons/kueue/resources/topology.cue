package main

import "encoding/json"

// Puts the Workload Kueue makes for a workload under it in the resource tree, where its admission conditions show:
// one rule for every kind Kueue can queue, whatever integrations lists. A Deployment's or StatefulSet's Workloads
// belong to its pods. A rule for a parent KubeVela already knows adds to the children it lists, and one whose kind's
// CRD is missing is skipped.
_queuedKinds: [
	{group: "batch", kind: "Job"},
	{group: "", kind: "Pod"},
	{group: "jobset.x-k8s.io", kind: "JobSet"},
	for k in ["MPIJob", "PyTorchJob", "TFJob", "PaddleJob", "XGBoostJob", "JAXJob"] {group: "kubeflow.org", kind: k},
	{group: "trainer.kubeflow.org", kind: "TrainJob"},
	for k in ["RayJob", "RayCluster", "RayService"] {group: "ray.io", kind: k},
	{group: "workload.codeflare.dev", kind: "AppWrapper"},
	{group: "leaderworkerset.x-k8s.io", kind: "LeaderWorkerSet"},
	{group: "sparkoperator.k8s.io", kind: "SparkApplication"},
]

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
		data: rules: json.Marshal([for parent in _queuedKinds {
			parentResourceType: parent
			childrenResourceType: [{apiVersion: "kueue.x-k8s.io/v1beta2", kind: "Workload"}]
		}])
	}]
}
