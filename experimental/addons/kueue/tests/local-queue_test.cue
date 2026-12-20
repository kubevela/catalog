import "vela/test"

_lq: {
	definition: "kueue/v1alpha1/local-queue"
	context: {name: "training", namespace: "ml-team"}
}

"a LocalQueue in the Application's namespace, named for the component": test.#ComponentRender & _lq & {
	parameter: clusterQueue: "ml"
	expect: {
		output: {
			apiVersion: "kueue.x-k8s.io/v1beta2"
			kind:       "LocalQueue"
			metadata: name: "training"
			spec: {clusterQueue: "ml", stopPolicy: "None"} @exact()
		}
		outputs: {} @exact()
	}
}

"name and stop set the queue's": test.#ComponentRender & _lq & {
	parameter: {clusterQueue: "ml", name: "batch", stop: "HoldAndDrain"}
	expect: output: {metadata: name: "batch", spec: stopPolicy: "HoldAndDrain"}
}

"a LocalQueue named default, meant": test.#ComponentRender & _lq & {
	parameter: {clusterQueue: "ml", name: "default", defaultQueue: true}
	expect: output: metadata: name: "default"
}

"refuses a LocalQueue named default without defaultQueue": test.#ComponentRender & _lq & {
	parameter: {clusterQueue: "ml", name: "default"}
	expect: error: =~"a LocalQueue named default queues every workload in ml-team that names no queue: set defaultQueue: true to mean it"
}

"refuses defaultQueue on a queue not named default": test.#ComponentRender & _lq & {
	parameter: {clusterQueue: "ml", defaultQueue: true}
	expect: error: =~"defaultQueue applies to a LocalQueue named default, not training"
}

"refuses a LocalQueue with no ClusterQueue": test.#ComponentRender & _lq & {
	parameter: {}
	expect: error: =~"clusterQueue"
}

_lqStatus: {
	_cond: *{type: "Active", status: "True", reason: "Ready", message: "Can submit new workloads to localQueue"} | {...}
	out: {
		apiVersion: "kueue.x-k8s.io/v1beta2"
		kind:       "LocalQueue"
		metadata: {name: "training", namespace: "ml-team"}
		spec: clusterQueue: "ml"
		status: {
			conditions: [_cond]
			pendingWorkloads:  3
			admittedWorkloads: 1
			flavorsUsage: [{name: "default-flavor", resources: [{name: "cpu", total: "12"}, {name: "memory", total: "24Gi"}]}]
		}
	}
}

"healthy when active, saying what waits and runs, with usage per flavour": test.#ComponentStatus & _lq & {
	parameter: clusterQueue: "ml"
	observed: output: status: _lqStatus.out.status
	expect: {
		healthy: true
		message: "Active, 3 pending, 1 admitted"
		details: {
			clusterQueue:                  "ml"
			pendingWorkloads:              "3"
			admittedWorkloads:             "1"
			"usage.default-flavor.cpu":    "12"
			"usage.default-flavor.memory": "24Gi"
		}
	}
}

"inactive with Kueue's reason, such as a ClusterQueue that doesn't admit this namespace": test.#ComponentStatus & _lq & {
	parameter: clusterQueue: "ml"
	observed: output: status: (_lqStatus & {_cond: {type: "Active", status: "False", reason: "ClusterQueueDoesNotExist", message: "Can't submit new workloads to clusterQueue"}}).out.status
	expect: {
		healthy: false
		message: "ClusterQueueDoesNotExist: Can't submit new workloads to clusterQueue"
	}
}

"waiting for Kueue before it reports": test.#ComponentStatus & _lq & {
	parameter: clusterQueue: "ml"
	observed: output: {}
	expect: {healthy: false, message: "Waiting for Kueue"}
}
