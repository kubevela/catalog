import "vela/test"

_job: {
	definition: "kubeflow-trainer/v1alpha1/job"
	context: {name: "mnist", namespace: "ml"}
}

"the least a job takes: the default torch-distributed runtime, as it comes": test.#ComponentRender & _job & {
	expect: output: {
		apiVersion: "trainer.kubeflow.org/v1alpha1"
		kind:       "TrainJob"
		metadata: name: "mnist"
		spec: {
			runtimeRef: {name: "torch-distributed", apiGroup: "trainer.kubeflow.org", kind: "ClusterTrainingRuntime"} @exact()
		} @exact()
	}
}

"a training run: image, command, nodes and processes, resources per node": test.#ComponentRender & _job & {
	parameter: {
		image: "ghcr.io/example/train:1.0"
		command: ["torchrun", "train.py"]
		args: ["--epochs", "3"]
		numNodes:       2
		numProcPerNode: 1
		resources: {cpu: "2", memory: "4Gi"}
		activeDeadlineSeconds: 3600
	}
	expect: output: spec: {
		runtimeRef: name:      "torch-distributed"
		activeDeadlineSeconds: 3600
		trainer: {
			image: "ghcr.io/example/train:1.0"
			command: ["torchrun", "train.py"]
			args: ["--epochs", "3"]
			numNodes:       2
			numProcPerNode: 1
			resourcesPerNode: limits: {cpu: "2", memory: "4Gi"} @exact()
		} @exact()
	}
}

"env takes a value, or a key of a Secret": test.#ComponentRender & _job & {
	parameter: env: [
		{name: "EPOCHS", value: "3"},
		{name: "WANDB_API_KEY", secret: {name: "wandb", key: "api-key"}},
	]
	expect: output: spec: trainer: env: [
		{name: "EPOCHS", value: "3", valueFrom?: _|_},
		{name: "WANDB_API_KEY", valueFrom: secretKeyRef: {name: "wandb", key: "api-key"}, value?: _|_},
	] @exact()
}

"refuses an env entry with both a value and a Secret": test.#ComponentRender & _job & {
	parameter: env: [{name: "X", value: "1", secret: {name: "s", key: "k"}}]
	expect: error: =~"env X sets both value and secret: give one"
}

"a GPU count requests nvidia.com/gpu per node": test.#ComponentRender & _job & {
	parameter: resources: {cpu: 8, memory: "32Gi", gpu: 2}
	expect: output: spec: trainer: resourcesPerNode: limits: {cpu: 8, memory: "32Gi", "nvidia.com/gpu": 2} @exact()
}

"gpuResource names another device, such as AMD's": test.#ComponentRender & _job & {
	parameter: resources: {gpu: 1, gpuResource: "amd.com/gpu"}
	expect: output: spec: trainer: resourcesPerNode: limits: {"amd.com/gpu": 1} @exact()
}

"refuses gpuResource without a gpu count": test.#ComponentRender & _job & {
	parameter: resources: gpuResource: "amd.com/gpu"
	expect: error: =~"resources.gpuResource names the device to count: set resources.gpu too"
}

"refuses a cpu that isn't a quantity": test.#ComponentRender & _job & {
	parameter: resources: cpu: "two"
	expect: error: =~"two"
}

"a dataset and a model fetched first, from HuggingFace and S3, with credentials from Configs": test.#ComponentRender & _job & {
	parameter: {
		runtime: "torch-with-data"
		dataset: {uri: "s3://datasets/mnist", credentials: "minio"}
		model: {uri: "hf://Qwen/Qwen2.5-0.5B", credentials: "hf-token"}
	}
	expect: output: spec: {
		runtimeRef: name: "torch-with-data"
		initializer: {
			dataset: {storageUri: "s3://datasets/mnist", secretRef: name: "minio"} @exact()
			model: {storageUri: "hf://Qwen/Qwen2.5-0.5B", secretRef: name: "hf-token"} @exact()
		} @exact()
	}
}

"a public model needs no credentials": test.#ComponentRender & _job & {
	parameter: model: uri: "hf://sshleifer/tiny-gpt2"
	expect: output: spec: initializer: {model: {storageUri: "hf://sshleifer/tiny-gpt2"} @exact()} @exact()
}

"refuses a dataset that isn't on HuggingFace or S3": test.#ComponentRender & _job & {
	parameter: dataset: uri: "gs://bucket/data"
	expect: error: =~"gs://bucket/data"
}

// KubeVela applies a custom resource as a JSON merge patch, which replaces a list whole: a runtimePatches of the
// job's own would wipe Kueue's entry, and suspend is Kueue's to set.
"never renders runtimePatches, suspend or managedBy, whatever is set": test.#ComponentRender & _job & {
	parameter: {
		image: "ghcr.io/example/train:1.0"
		numNodes: 2
		dataset: uri: "hf://ylecun/mnist"
	}
	expect: output: spec: {
		runtimePatches?: _|_
		suspend?:        _|_
		managedBy?:      _|_
	}
}

"healthy before Trainer reports on it": test.#ComponentStatus & _job & {
	expect: {healthy: true, message: "Waiting for Trainer", details: {state: "Waiting", runtime: "torch-distributed"}}
}

"healthy while suspended, saying it waits in a queue": test.#ComponentStatus & _job & {
	observed: output: status: conditions: [{type: "Suspended", status: "True", reason: "Suspended", message: "TrainJob is suspended"}]
	expect: {healthy: true, message: "Waiting in a queue", details: state: "Suspended"}
}

"healthy while the initializers fetch the dataset and model": test.#ComponentStatus & _job & {
	observed: output: status: jobsStatus: [
		{name: "dataset-initializer", active: 1, ready: 1, succeeded: 0, failed: 0, suspended: 0},
		{name: "model-initializer", active: 1, ready: 1, succeeded: 0, failed: 0, suspended: 0},
		{name: "node", active: 0, ready: 0, succeeded: 0, failed: 0, suspended: 0},
	]
	expect: {healthy: true, message: "Fetching the dataset and the model", details: {state: "Initializing", jobs: "dataset-initializer 1 active; model-initializer 1 active; node waiting"}}
}

"healthy while the dataset alone is fetched": test.#ComponentStatus & _job & {
	observed: output: status: jobsStatus: [
		{name: "dataset-initializer", active: 1, ready: 0, succeeded: 0, failed: 0, suspended: 0},
		{name: "node", active: 0, ready: 0, succeeded: 0, failed: 0, suspended: 0},
	]
	expect: message: "Fetching the dataset"
}

"healthy while running": test.#ComponentStatus & _job & {
	observed: output: status: {
		conditions: [{type: "Suspended", status: "False", reason: "Resumed", message: "TrainJob is resumed"}]
		jobsStatus: [{name: "node", active: 1, ready: 1, succeeded: 0, failed: 0, suspended: 0}]
	}
	expect: {healthy: true, message: "Running", details: {state: "Running", jobs: "node 1 active"}}
}

"starting while the nodes' pods wait for room, as a gang Volcano holds does": test.#ComponentStatus & _job & {
	observed: output: status: jobsStatus: [{name: "node", active: 4, ready: 0, succeeded: 0, failed: 0, suspended: 0}]
	expect: {healthy: true, message: "Starting", details: {state: "Starting", jobs: "node 4 active"}}
}

"running with TrainJobStatus on: the progress and the time left": test.#ComponentStatus & _job & {
	observed: output: status: {
		jobsStatus: [{name: "node", active: 1, ready: 1}]
		trainerStatus: {progressPercentage: 42, estimatedRemainingSeconds: 730, lastUpdatedTime: "2026-12-04T10:00:00Z"}
	}
	expect: {healthy: true, message: "Running, 42%, about 12m left", details: {state: "Running", progress: "42%", timeLeft: "12m"}}
}

"running for hours yet": test.#ComponentStatus & _job & {
	observed: output: status: {
		jobsStatus: [{name: "node", active: 1, ready: 1}]
		trainerStatus: {progressPercentage: 3, estimatedRemainingSeconds: 7500}
	}
	expect: message: "Running, 3%, about 2h 5m left"
}

"running, nearly done": test.#ComponentStatus & _job & {
	observed: output: status: {
		jobsStatus: [{name: "node", active: 1, ready: 1}]
		trainerStatus: {progressPercentage: 99, estimatedRemainingSeconds: 20}
	}
	expect: message: "Running, 99%, under a minute left"
}

"healthy once complete": test.#ComponentStatus & _job & {
	observed: output: status: {
		conditions: [{type: "Complete", status: "True", reason: "JobsCompleted", message: "TrainJob is completed"}]
		jobsStatus: [{name: "node", active: 0, succeeded: 1}]
	}
	expect: {healthy: true, message: "Complete", details: {state: "Complete", jobs: "node 1 succeeded"}}
}

"not healthy once failed, saying why": test.#ComponentStatus & _job & {
	observed: output: status: conditions: [{type: "Failed", status: "True", reason: "JobsFailed", message: "jobset failed: node-0 exceeded its backoff limit"}]
	expect: {healthy: false, message: "Failed: jobset failed: node-0 exceeded its backoff limit", details: state: "Failed"}
}

"not healthy past its deadline": test.#ComponentStatus & _job & {
	parameter: activeDeadlineSeconds: 60
	observed: output: status: conditions: [{type: "Failed", status: "True", reason: "DeadlineExceeded", message: "TrainJob exceeded its active deadline"}]
	expect: {healthy: false, message: "Failed: TrainJob exceeded its active deadline"}
}

"counts each replicated job's Jobs by state": test.#ComponentStatus & _job & {
	observed: output: status: jobsStatus: [
		{name: "dataset-initializer", active: 0, ready: 0, succeeded: 1, failed: 0, suspended: 0},
		{name: "node", active: 1, ready: 0, succeeded: 0, failed: 2, suspended: 0},
	]
	expect: details: jobs: "dataset-initializer 1 succeeded; node 1 active, 2 failed"
}
