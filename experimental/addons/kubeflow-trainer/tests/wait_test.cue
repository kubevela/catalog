import "vela/test"

_wait: {
	definition: "kubeflow-trainer/v1alpha1/wait"
	crds: ["crds/trainer.yaml"]
	context: namespace: "ml"
}

// _trainJob is the TrainJob mnist with the conditions given.
_trainJob: {
	_conditions: [...{...}]
	_status: {...}
	out: {
		apiVersion: "trainer.kubeflow.org/v1alpha1"
		kind:       "TrainJob"
		metadata: {name: "mnist", namespace: "ml"}
		spec: runtimeRef: name: "torch-distributed"
		status: _status & {conditions: _conditions}
	}
}

"succeeds once the TrainJob is complete": test.#WorkflowStepExec & _wait & {
	parameter: job: "mnist"
	resources: [(_trainJob & {_conditions: [{type: "Complete", status: "True", reason: "JobsCompleted", message: "TrainJob is completed", lastTransitionTime: "2026-12-04T10:00:00Z"}]}).out]
	expect: {
		phase: "succeeded"
		calls: "vela/kube": "#Read": [{$params: value: {kind: "TrainJob", metadata: {name: "mnist", namespace: "ml"}}}]
	}
}

"fails the step once the TrainJob fails, saying why": test.#WorkflowStepExec & _wait & {
	parameter: job: "mnist"
	resources: [(_trainJob & {_conditions: [{type: "Failed", status: "True", reason: "JobsFailed", message: "jobset failed: node-0 exceeded its backoff limit", lastTransitionTime: "2026-12-04T10:00:00Z"}]}).out]
	expect: {phase: "failed", message: =~"TrainJob mnist failed: jobset failed: node-0 exceeded its backoff limit"}
}

"waits while it runs, with its progress": test.#WorkflowStepExec & _wait & {
	parameter: job: "mnist"
	resources: [(_trainJob & {_conditions: [], _status: trainerStatus: {progressPercentage: 42, estimatedRemainingSeconds: 730}}).out]
	expect: {phase: "running", message: =~"Waiting for TrainJob mnist to complete: 42% done"}
}

"waits while it is suspended in a queue": test.#WorkflowStepExec & _wait & {
	parameter: job: "mnist"
	resources: [(_trainJob & {_conditions: [{type: "Suspended", status: "True", reason: "Suspended", message: "TrainJob is suspended", lastTransitionTime: "2026-12-04T10:00:00Z"}]}).out]
	expect: {phase: "running", message: =~"Waiting for TrainJob mnist to complete: waiting in a queue"}
}

"waits while it runs, saying so where Trainer reports no progress": test.#WorkflowStepExec & _wait & {
	parameter: job: "mnist"
	resources: [(_trainJob & {_conditions: []}).out]
	expect: {phase: "running", message: "Waiting for TrainJob mnist to complete: running"}
}

"waits for a TrainJob that doesn't exist yet": test.#WorkflowStepExec & _wait & {
	parameter: job: "mnist"
	expect: {phase: "running", message: =~"Waiting for TrainJob mnist in ml"}
}

"reads the TrainJob in another namespace": test.#WorkflowStepExec & _wait & {
	parameter: {job: "mnist", namespace: "research"}
	expect: {
		phase: "running"
		calls: "vela/kube": "#Read": [{$params: value: metadata: {name: "mnist", namespace: "research"}}]
	}
}

"reads the TrainJob on the cluster named": test.#WorkflowStepExec & _wait & {
	parameter: {job: "mnist", cluster: "gpu-west"}
	mocks: "vela/kube": "#Read": {$returns: err: "not found"}
	expect: calls: "vela/kube": "#Read": [{$params: cluster: "gpu-west"}]
}
