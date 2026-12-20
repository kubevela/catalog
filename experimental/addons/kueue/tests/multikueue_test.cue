import "vela/test"

_mk: {
	definition: "kueue/v1alpha1/multikueue"
	context: {name: "workers", namespace: "vela-system"}
}

"an AdmissionCheck sending workloads to workers through their ClusterProfiles, and no kubeconfig": test.#ComponentRender & _mk & {
	parameter: clusters: [{name: "worker-1"}, {name: "worker-2", clusterProfile: "gpu-east"}]
	expect: {
		output: {
			apiVersion: "kueue.x-k8s.io/v1beta2"
			kind:       "AdmissionCheck"
			metadata: name: "workers"
			spec: {
				controllerName: "kueue.x-k8s.io/multikueue"
				parameters: {apiGroup: "kueue.x-k8s.io", kind: "MultiKueueConfig", name: "workers"}
			} @exact()
		}
		outputs: {
			config: {kind: "MultiKueueConfig", metadata: name: "workers", spec: clusters: ["worker-1", "worker-2"]}
			"cluster-worker-1": {
				apiVersion: "kueue.x-k8s.io/v1beta2"
				kind:       "MultiKueueCluster"
				metadata: name: "worker-1"
				spec: {clusterSource: {clusterProfileRef: name: "worker-1"} @exact()} @exact()
			}
			"cluster-worker-2": spec: clusterSource: clusterProfileRef: name: "gpu-east"
		} @exact()
	}
}

"name sets the check's and its config's": test.#ComponentRender & _mk & {
	parameter: {name: "to-gpus", clusters: [{name: "worker-1"}]}
	expect: {
		output: {metadata: name: "to-gpus", spec: parameters: name: "to-gpus"}
		outputs: config: metadata: name: "to-gpus"
	}
}

"refuses a worker listed twice": test.#ComponentRender & _mk & {
	parameter: clusters: [{name: "worker-1"}, {name: "worker-1", clusterProfile: "other"}]
	expect: error: =~"worker worker-1 is listed twice"
}

"refuses no workers": test.#ComponentRender & _mk & {
	parameter: clusters: []
	expect: error: =~"clusters"
}

"refuses a kubeconfig, which the definition has no field for": test.#ComponentRender & _mk & {
	parameter: clusters: [{name: "worker-1", kubeConfig: {location: "worker-1", locationType: "Secret"}}]
	expect: error: =~"worker worker-1 has a kubeConfig, which keeps a long-lived worker credential on the manager: this definition reaches workers through ClusterProfiles only"
}

_mkCond: {
	_status: *"True" | string
	_reason: *"Active" | string
	_message: *"Connected" | string
	out: [{type: "Active", status: _status, reason: _reason, message: _message}]
}

"healthy once the check is active and every worker connected": test.#ComponentStatus & _mk & {
	parameter: clusters: [{name: "worker-1"}]
	observed: {
		output: status: conditions: _mkCond.out
		outputs: "cluster-worker-1": status: conditions: _mkCond.out
	}
	expect: {
		healthy: true
		message: "Active, 1 worker clusters connected"
		details: {admissionCheck: "workers", workers: "1"}
	}
}

"a worker not connected says why, as Kueue does": test.#ComponentStatus & _mk & {
	parameter: clusters: [{name: "worker-1"}]
	observed: {
		output: status: conditions: _mkCond.out
		outputs: "cluster-worker-1": status: conditions: (_mkCond & {_status: "False", _reason: "BadClusterProfile", _message: "no access provider matches"}).out
	}
	expect: {
		healthy: false
		message: "worker worker-1: BadClusterProfile: no access provider matches"
	}
}

"an inactive check says why": test.#ComponentStatus & _mk & {
	parameter: clusters: [{name: "worker-1"}]
	observed: {
		output: status: conditions: (_mkCond & {_status: "False", _reason: "Inactive", _message: "Missing clusters: [worker-1]"}).out
		outputs: "cluster-worker-1": status: conditions: _mkCond.out
	}
	expect: {healthy: false, message: "AdmissionCheck workers: Inactive: Missing clusters: [worker-1]"}
}

"a queue that sends its workloads through the check": test.#ComponentRender & {
	definition: "kueue/v1alpha1/queue"
	context: {name: "ml", namespace: "vela-system"}
	parameter: {
		flavors: [{name: "default-flavor"}]
		resourceGroups: [{flavors: [{name: "default-flavor", resources: [{name: "cpu", nominal: "8"}]}]}]
		localQueues: [{namespace: "ml-team"}]
		admissionChecks: ["workers"]
	}
	expect: output: spec: admissionChecksStrategy: admissionChecks: [{name: "workers"}] @exact()
}

"a queue with no admission checks has no strategy": test.#ComponentRender & {
	definition: "kueue/v1alpha1/queue"
	context: {name: "ml", namespace: "vela-system"}
	parameter: {
		flavors: [{name: "default-flavor"}]
		resourceGroups: [{flavors: [{name: "default-flavor", resources: [{name: "cpu", nominal: "8"}]}]}]
		localQueues: [{namespace: "ml-team"}]
	}
	expect: output: spec: admissionChecksStrategy?: _|_
}

"refuses an admission check listed twice": test.#ComponentRender & {
	definition: "kueue/v1alpha1/queue"
	context: {name: "ml", namespace: "vela-system"}
	parameter: {
		flavors: [{name: "default-flavor"}]
		resourceGroups: [{flavors: [{name: "default-flavor", resources: [{name: "cpu", nominal: "8"}]}]}]
		admissionChecks: ["workers", "workers"]
	}
	expect: error: =~"admission check workers is listed twice"
}
