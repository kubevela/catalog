import "vela/test"

_qs: {
	definition: "kueue/v1alpha1/queue-status"
	crds: ["crds/kueue.yaml"]
	context: {name: "q", namespace: "ml-team"}
}

// _qsLQ is a team's LocalQueue as Kueue reports it.
_qsLQ: {
	_cond: *{type: "Active", status: "True", reason: "Ready", message: "Can submit new workloads to localQueue"} | {...}
	_ns: *"ml-team" | string
	out: {
		apiVersion: "kueue.x-k8s.io/v1beta2"
		kind:       "LocalQueue"
		metadata: {name: "training", namespace: _ns}
		spec: clusterQueue: "ml"
		status: {
			conditions: [_cond & {lastTransitionTime: "2026-12-19T10:00:00Z"}]
			pendingWorkloads:  3
			admittedWorkloads: 1
			flavorsUsage: [{name: "default-flavor", resources: [{name: "cpu", total: "12"}, {name: "memory", total: "24Gi"}]}]
		}
	}
}

"what a LocalQueue is doing": test.#SourceExec & _qs & {
	parameter: name: "training"
	resources: [_qsLQ.out]
	expect: {
		output: {
			name:         "training"
			namespace:    "ml-team"
			clusterQueue: "ml"
			active:       true
			reason:       ""
			pending:      3
			admitted:     1
			usage: {"default-flavor/cpu": "12", "default-flavor/memory": "24Gi"} @exact()
			flavors: ["default-flavor"]
		} @exact()
		calls: "vela/kube": "#Get": [{$params: resource: {kind: "LocalQueue", metadata: {name: "training", namespace: "ml-team"}}}]
	}
}

"an inactive queue says why": test.#SourceExec & _qs & {
	parameter: name: "training"
	resources: [(_qsLQ & {_cond: {type: "Active", status: "False", reason: "ClusterQueueIsInactive", message: "Can't submit new workloads to clusterQueue"}}).out]
	expect: output: {active: false, reason: "Can't submit new workloads to clusterQueue"}
}

"a queue in another namespace": test.#SourceExec & _qs & {
	parameter: {name: "training", namespace: "vision"}
	resources: [(_qsLQ & {_ns: "vision"}).out]
	expect: {
		output: namespace: "vision"
		calls: "vela/kube": "#Get": [{$params: resource: metadata: namespace: "vision"}]
	}
}
