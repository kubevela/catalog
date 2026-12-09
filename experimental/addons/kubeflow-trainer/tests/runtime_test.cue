import "vela/test"

_runtime: {
	definition: "kubeflow-trainer/v1alpha1/runtime"
	context: {name: "torch-cpu", namespace: "vela-system"}
}

// The trainer's replicated job, as Trainer finds it: the node container in the job labelled as the trainer step.
_node: {
	name: "node"
	template: {
		metadata: labels: "trainer.kubeflow.org/trainjob-ancestor-step": "trainer"
		spec: template: spec: containers: [{name: "node", ...}]
	}
}

"a torch runtime on one node, with the image the built-in torch-distributed uses": test.#ComponentRender & _runtime & {
	expect: output: {
		apiVersion: "trainer.kubeflow.org/v1alpha1"
		kind:       "ClusterTrainingRuntime"
		metadata: {
			name: "torch-cpu"
			labels: "trainer.kubeflow.org/framework": "torch"
		}
		spec: {
			mlPolicy: {numNodes: 1, torch: {}} @exact()
			template: spec: replicatedJobs: [_node & {
				template: spec: template: spec: containers: [{name: "node", image: "pytorch/pytorch:2.15.0-cuda13.4-cudnn9-runtime"}] @exact()
			}] @exact()
		} @exact()
	}
}

"a torch runtime with its own image, command and node count": test.#ComponentRender & _runtime & {
	parameter: {
		image: "ghcr.io/example/torch-cpu:2.6"
		command: ["torchrun", "/app/train.py"]
		numNodes: 2
	}
	expect: output: spec: {
		mlPolicy: {numNodes: 2, torch: {}}
		template: spec: replicatedJobs: [_node & {
			template: spec: template: spec: containers: [{name: "node", image: "ghcr.io/example/torch-cpu:2.6", command: ["torchrun", "/app/train.py"]}]
		}]
	}
}

"a jax runtime": test.#ComponentRender & _runtime & {
	parameter: framework: "jax"
	expect: output: {
		metadata: labels: "trainer.kubeflow.org/framework": "jax"
		spec: {
			mlPolicy: {numNodes: 1, jax: {}} @exact()
			template: spec: replicatedJobs: [_node & {template: spec: template: spec: containers: [{image: "nvcr.io/nvidia/jax:25.10-py3"}]}]
		}
	}
}

"an xgboost runtime, with Trainer's own xgboost image at its version": test.#ComponentRender & _runtime & {
	parameter: framework: "xgboost"
	expect: output: {
		metadata: labels: "trainer.kubeflow.org/framework": "xgboost"
		spec: {
			mlPolicy: {numNodes: 1, xgboost: {}} @exact()
			template: spec: replicatedJobs: [_node & {template: spec: template: spec: containers: [{image: "ghcr.io/kubeflow/trainer/xgboost-runtime:v2.4.0"}]}]
		}
	}
}

"refuses a framework the definition has no layout for": test.#ComponentRender & _runtime & {
	parameter: framework: "deepspeed"
	expect: error: =~"deepspeed"
}

// The initializers write /workspace/dataset and /workspace/model on a volume the trainer nodes mount too, and the
// nodes start once both have finished.
"initializers fetch the dataset and the model into a shared workspace before the nodes start": test.#ComponentRender & _runtime & {
	parameter: initializers: {dataset: true, model: true}
	expect: output: spec: template: spec: {
		volumeClaimPolicies: [{templates: [{
			metadata: name: "initializer"
			spec: {accessModes: ["ReadWriteOnce"], resources: requests: storage: "10Gi"} @exact()
		}]}] @exact()
		replicatedJobs: [{
			name: "dataset-initializer"
			template: {
				metadata: labels: "trainer.kubeflow.org/trainjob-ancestor-step": "dataset-initializer"
				spec: template: spec: containers: [{
					name:  "dataset-initializer"
					image: "ghcr.io/kubeflow/trainer/dataset-initializer:v2.4.0"
					volumeMounts: [{name: "initializer", mountPath: "/workspace"}]
				}] @exact()
			}
		}, {
			name: "model-initializer"
			template: {
				metadata: labels: "trainer.kubeflow.org/trainjob-ancestor-step": "model-initializer"
				spec: template: spec: containers: [{
					name:  "model-initializer"
					image: "ghcr.io/kubeflow/trainer/model-initializer:v2.4.0"
					volumeMounts: [{name: "initializer", mountPath: "/workspace"}]
				}] @exact()
			}
		}, _node & {
			dependsOn: [{name: "dataset-initializer", status: "Complete"}, {name: "model-initializer", status: "Complete"}] @exact()
			template: spec: template: spec: containers: [{name: "node", volumeMounts: [{name: "initializer", mountPath: "/workspace"}]}]
		}] @exact()
	}
}

"the dataset alone, on a workspace of a given size and storage class, with initializer images of another release": test.#ComponentRender & _runtime & {
	parameter: initializers: {dataset: true, workspaceSize: "2Gi", storageClassName: "local-path", imageTag: "v2.4.1"}
	expect: output: spec: template: spec: {
		volumeClaimPolicies: [{templates: [{spec: {resources: requests: storage: "2Gi", storageClassName: "local-path"}}]}]
		replicatedJobs: [{
			name: "dataset-initializer"
			template: spec: template: spec: containers: [{image: "ghcr.io/kubeflow/trainer/dataset-initializer:v2.4.1"}]
		}, _node & {
			dependsOn: [{name: "dataset-initializer", status: "Complete"}] @exact()
		}] @exact()
	}
}

"refuses initializers that fetch nothing": test.#ComponentRender & _runtime & {
	parameter: initializers: {}
	expect: error: =~"initializers fetch nothing: set dataset, model or both"
}

"refuses a workspace size that isn't a quantity": test.#ComponentRender & _runtime & {
	parameter: initializers: {model: true, workspaceSize: "big"}
	expect: error: =~"big"
}

"gang-scheduled by Volcano: a PodGroup policy, in a queue, with a network topology": test.#ComponentRender & _runtime & {
	parameter: {
		numNodes:       4
		gangScheduling: "volcano"
		volcano: {queue: "research", networkTopology: {mode: "hard", highestTierAllowed: 2}}
	}
	expect: output: spec: {
		podGroupPolicy: volcano: networkTopology: {mode: "hard", highestTierAllowed: 2} @exact()
		template: metadata: annotations: "scheduling.volcano.sh/queue-name": "research"
	}
}

"gang-scheduled by Volcano in Volcano's default queue": test.#ComponentRender & _runtime & {
	parameter: gangScheduling: "volcano"
	expect: output: spec: {
		podGroupPolicy: {volcano: {} @exact()} @exact()
		template: metadata?: _|_
	}
}

"gang-scheduled pods, the initializers' too, go to Volcano's scheduler": test.#ComponentRender & _runtime & {
	parameter: {gangScheduling: "volcano", initializers: dataset: true}
	expect: output: spec: template: spec: replicatedJobs: [
		{template: spec: template: spec: schedulerName: "volcano"},
		{template: spec: template: spec: schedulerName: "volcano"},
	]
}

"pods without gang scheduling keep the default scheduler": test.#ComponentRender & _runtime & {
	parameter: initializers: model: true
	expect: output: spec: template: spec: replicatedJobs: [
		{template: spec: template: spec: schedulerName?: _|_},
		{template: spec: template: spec: schedulerName?: _|_},
	]
}

"refuses Volcano options without gangScheduling volcano": test.#ComponentRender & _runtime & {
	parameter: volcano: queue: "research"
	expect: error: =~"volcano sets Volcano's options: set gangScheduling to volcano too"
}

"pod placement reaches every replicated job's pods": test.#ComponentRender & _runtime & {
	parameter: {
		initializers: model: true
		nodeSelector: pool: "training"
		tolerations: [{key: "training", operator: "Exists", effect: "NoSchedule"}]
		priorityClassName: "batch"
	}
	expect: output: spec: template: spec: replicatedJobs: [{
		template: spec: template: spec: {
			nodeSelector: pool: "training"
			tolerations: [{key: "training", operator: "Exists", effect: "NoSchedule"}]
			priorityClassName: "batch"
		}
	}, {
		template: spec: template: spec: {
			nodeSelector: pool: "training"
			priorityClassName: "batch"
		}
	}]
}

"healthy once it exists, saying what it runs": test.#ComponentStatus & _runtime & {
	parameter: {numNodes: 2, gangScheduling: "volcano", volcano: queue: "research"}
	expect: {
		healthy: true
		message: "torch, 2 nodes, gang-scheduled by Volcano in queue research"
		details: {framework: "torch", numNodes: "2", gangScheduling: "volcano", initializers: "none"}
	}
}

"one node, no gang, with its initializers": test.#ComponentStatus & _runtime & {
	parameter: initializers: {dataset: true, model: true}
	expect: {
		message: "torch, 1 node, fetching the dataset and the model first"
		details: initializers: "dataset, model"
	}
}
