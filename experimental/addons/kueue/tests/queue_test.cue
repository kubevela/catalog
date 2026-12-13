import "vela/test"

_queue: {
	definition: "../crates/kueue/v1alpha1/definitions/queue"
	context: {name: "ml-team", namespace: "platform"}
}

// A CPU and memory queue on one flavour it creates, for the ml namespace.
_quota: {
	flavors: [{name: "default-flavor"}]
	resourceGroups: [{flavors: [{name: "default-flavor", resources: [{name: "cpu", nominal: "16"}, {name: "memory", nominal: "64Gi"}]}]}]
}
_cpu: _quota & {localQueues: [{namespace: "ml"}]}

"a ClusterQueue, its LocalQueue and the flavour it creates": test.#ComponentRender & _queue & {
	parameter: _cpu
	expect: {
		output: {
			apiVersion: "kueue.x-k8s.io/v1beta2"
			kind:       "ClusterQueue"
			metadata: name: "ml-team"
			spec: {
				resourceGroups: [{
					coveredResources: ["cpu", "memory"]
					flavors: [{name: "default-flavor", resources: [{name: "cpu", nominalQuota: "16"}, {name: "memory", nominalQuota: "64Gi"}]}]
				}]
				namespaceSelector: matchExpressions: [{key: "kubernetes.io/metadata.name", operator: "In", values: ["ml"]}]
				queueingStrategy: "BestEffortFIFO"
				preemption: {withinClusterQueue: "Never", reclaimWithinCohort: "Never"}
				stopPolicy:  "None"
				cohortName?: _|_
			}
		}
		outputs: {
			"flavor-default-flavor": {
				apiVersion: "kueue.x-k8s.io/v1beta2"
				kind:       "ResourceFlavor"
				metadata: name: "default-flavor"
				spec: {} @exact()
			}
			"localqueue-ml-ml-team": {
				apiVersion: "kueue.x-k8s.io/v1beta2"
				kind:       "LocalQueue"
				metadata: {name: "ml-team", namespace: "ml"}
				spec: clusterQueue: "ml-team"
			}
		} @exact()
	}
}

"a flavour another queue created is referenced, not created": test.#ComponentRender & _queue & {
	parameter: {
		existingFlavors: ["shared-gpu"]
		resourceGroups: [{flavors: [{name: "shared-gpu", resources: [{name: "nvidia.com/gpu", nominal: 8}]}]}]
		localQueues: [{namespace: "ml", name: "training"}]
	}
	expect: {
		output: spec: resourceGroups: [{coveredResources: ["nvidia.com/gpu"], flavors: [{name: "shared-gpu", resources: [{nominalQuota: 8}]}]}]
		outputs: {"localqueue-ml-training": metadata: name: "training"} @exact()
	}
}

"a created flavour carries its node labels, taints and tolerations": test.#ComponentRender & _queue & {
	parameter: {
		flavors: [{
			name: "spot"
			nodeLabels: "node.kubernetes.io/lifecycle": "spot"
			nodeTaints: [{key: "spot", value: "true", effect: "NoSchedule"}]
			tolerations: [{key: "spot", operator: "Exists", effect: "NoSchedule"}]
		}]
		resourceGroups: [{flavors: [{name: "spot", resources: [{name: "cpu", nominal: 8}]}]}]
	}
	expect: outputs: "flavor-spot": spec: {
		nodeLabels: "node.kubernetes.io/lifecycle": "spot"
		nodeTaints: [{key: "spot", value: "true", effect: "NoSchedule"}]
		tolerations: [{key: "spot", operator: "Exists", effect: "NoSchedule"}]
	}
}

"two flavours in a group, a cohort, and borrowing and lending limits": test.#ComponentRender & _queue & {
	parameter: {
		existingFlavors: ["on-demand", "spot"]
		resourceGroups: [{flavors: [
			{name: "on-demand", resources: [{name: "cpu", nominal: 8, borrowingLimit: 4}]},
			{name: "spot", resources: [{name: "cpu", nominal: 16, lendingLimit: "8"}]},
		]}]
		cohort: "research"
	}
	expect: output: spec: {
		cohortName: "research"
		resourceGroups: [{
			coveredResources: ["cpu"]
			flavors: [
				{name: "on-demand", resources: [{name: "cpu", nominalQuota: 8, borrowingLimit: 4}]},
				{name: "spot", resources: [{name: "cpu", nominalQuota: 16, lendingLimit: "8"}]},
			]
		}]
	}
}

"namespaces all admits every namespace": test.#ComponentRender & _queue & {
	parameter: _cpu & {namespaces: "all"}
	expect: output: spec: {
		namespaceSelector: {} @exact()
	}
}

"namespaces selector takes the selector given": test.#ComponentRender & _queue & {
	parameter: _cpu & {namespaces: "selector", namespaceSelector: matchLabels: team: "ml"}
	expect: output: spec: {
		namespaceSelector: {matchLabels: team: "ml"} @exact()
	}
}

"queueing, preemption and stop pass through": test.#ComponentRender & _queue & {
	parameter: _cpu & {queueing: "StrictFIFO", preemption: {withinQueue: "LowerPriority", reclaimWithinCohort: "Any"}, stop: "Hold"}
	expect: output: spec: {
		queueingStrategy: "StrictFIFO"
		preemption: {withinClusterQueue: "LowerPriority", reclaimWithinCohort: "Any"}
		stopPolicy: "Hold"
	}
}

"name sets the ClusterQueue's, and the LocalQueues point at it": test.#ComponentRender & _queue & {
	parameter: _cpu & {name: "ml"}
	expect: {
		output: metadata: name: "ml"
		outputs: "localqueue-ml-ml": spec: clusterQueue: "ml"
	}
}

"a LocalQueue named default, set as the namespace's default queue": test.#ComponentRender & _queue & {
	parameter: _quota & {localQueues: [{namespace: "ml", name: "default", defaultQueue: true}]}
	expect: outputs: "localqueue-ml-default": metadata: {name: "default", namespace: "ml"}
}

"refuses a LocalQueue named default without defaultQueue, since it queues every workload in its namespace": test.#ComponentRender & _queue & {
	parameter: _quota & {localQueues: [{namespace: "ml", name: "default"}]}
	expect: error: =~"a LocalQueue named default queues every workload in ml: set defaultQueue: true to mean it"
}

"refuses defaultQueue on a LocalQueue not named default": test.#ComponentRender & _queue & {
	parameter: _quota & {localQueues: [{namespace: "ml", name: "training", defaultQueue: true}]}
	expect: error: =~"defaultQueue applies to a LocalQueue named default, not training"
}

"refuses two LocalQueues with one namespace and name": test.#ComponentRender & _queue & {
	parameter: _quota & {localQueues: [{namespace: "ml"}, {namespace: "ml"}]}
	expect: error: =~"LocalQueue ml/ml-team is listed twice"
}

"refuses a flavour whose resources differ from the group's first": test.#ComponentRender & _queue & {
	parameter: resourceGroups: [{flavors: [
		{name: "a", resources: [{name: "cpu", nominal: 1}, {name: "memory", nominal: "1Gi"}]},
		{name: "b", resources: [{name: "memory", nominal: "1Gi"}, {name: "cpu", nominal: 1}]},
	]}]
	expect: error: =~"flavour b lists memory, cpu: every flavour in a group lists the same resources in the same order, here cpu, memory"
}

"refuses a resource in two groups": test.#ComponentRender & _queue & {
	parameter: resourceGroups: [
		{flavors: [{name: "a", resources: [{name: "cpu", nominal: 1}]}]},
		{flavors: [{name: "b", resources: [{name: "cpu", nominal: 1}]}]},
	]
	expect: error: =~"cpu is in more than one resource group"
}

"refuses a flavour created twice": test.#ComponentRender & _queue & {
	parameter: {flavors: [{name: "default-flavor"}, {name: "default-flavor"}], resourceGroups: _quota.resourceGroups}
	expect: error: =~"flavour default-flavor is listed twice in flavors"
}

"refuses a flavour in resourceGroups that is neither created nor existing": test.#ComponentRender & _queue & {
	parameter: {flavors: [{name: "spot"}], resourceGroups: _quota.resourceGroups}
	expect: error: =~"flavour default-flavor is in resourceGroups but not in flavors: add it to flavors, or to existingFlavors if another queue creates it"
}

"refuses a flavour both created and existing": test.#ComponentRender & _queue & {
	parameter: _quota & {existingFlavors: ["default-flavor"]}
	expect: error: =~"flavour default-flavor is in both flavors and existingFlavors: list it in one"
}

"refuses namespaces selector without a selector": test.#ComponentRender & _queue & {
	parameter: _cpu & {namespaces: "selector"}
	expect: error: =~"namespaces selector needs a namespaceSelector"
}

"refuses a quota that is not a quantity": test.#ComponentRender & _queue & {
	parameter: resourceGroups: [{flavors: [{name: "a", resources: [{name: "cpu", nominal: "lots"}]}]}]
	expect: error: =~"nominal"
}

"refuses a group with no flavours": test.#ComponentRender & _queue & {
	parameter: resourceGroups: [{flavors: []}]
	expect: error: =~"flavors"
}

"healthy once the ClusterQueue and its LocalQueues are active, counting its workloads": test.#ComponentStatus & _queue & {
	parameter: _cpu
	observed: {
		output: status: {
			conditions: [{type: "Active", status: "True", reason: "Ready", message: "Can admit new workloads"}]
			pendingWorkloads:  3
			admittedWorkloads: 2
			flavorsUsage: [{name: "default-flavor", resources: [{name: "cpu", total: "6"}, {name: "memory", total: "12Gi"}]}]
		}
		outputs: "localqueue-ml-ml-team": status: conditions: [{type: "Active", status: "True", reason: "Ready"}]
	}
	expect: {
		healthy: true
		message: "Active, 3 pending, 2 admitted"
		details: {
			pendingWorkloads:              "3"
			admittedWorkloads:             "2"
			"usage.default-flavor.cpu":    "6/16"
			"usage.default-flavor.memory": "12Gi/64Gi"
		}
	}
}

"the cohort is in the details": test.#ComponentStatus & _queue & {
	parameter: _cpu & {cohort: "research"}
	observed: {
		output: status: conditions: [{type: "Active", status: "True", reason: "Ready"}]
		outputs: "localqueue-ml-ml-team": status: conditions: [{type: "Active", status: "True", reason: "Ready"}]
	}
	expect: {healthy: true, message: "Active, 0 pending, 0 admitted", details: cohort: "research"}
}

"not healthy while a flavour it names is missing, saying which": test.#ComponentStatus & _queue & {
	parameter: _cpu
	observed: {
		output: status: conditions: [{type: "Active", status: "False", reason: "FlavorNotFound", message: "Can't admit new workloads: references missing ResourceFlavor(s): default-flavor."}]
		outputs: "localqueue-ml-ml-team": status: conditions: [{type: "Active", status: "False", reason: "ClusterQueueIsInactive"}]
	}
	expect: {healthy: false, message: "FlavorNotFound: Can't admit new workloads: references missing ResourceFlavor(s): default-flavor."}
}

"not healthy while a LocalQueue is inactive, naming it": test.#ComponentStatus & _queue & {
	parameter: _cpu
	observed: {
		output: status: conditions: [{type: "Active", status: "True", reason: "Ready"}]
		outputs: "localqueue-ml-ml-team": status: conditions: [{type: "Active", status: "False", reason: "Stopped", message: "LocalQueue is stopped"}]
	}
	expect: {healthy: false, message: "LocalQueue ml/ml-team: Stopped: LocalQueue is stopped"}
}

"not healthy before Kueue reports on it": test.#ComponentStatus & _queue & {
	parameter: _cpu
	expect: {healthy: false, message: "Waiting for Kueue"}
}
