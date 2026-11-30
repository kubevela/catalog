import "vela/test"

_trait: {
	definition: "../definitions/kueue-v1alpha1-queued"
	context: name: "train"
	_workload: *_job | {...}
	workload: _workload
}

_job: {
	apiVersion: "batch/v1"
	kind:       "Job"
	metadata: name: "train"
	spec: template: spec: containers: [{name: "train", image: "trainer:1.4"}]
}

"puts a Job in the queue with the label on the Job": test.#TraitRender & _trait & {
	parameter: queue: "training"
	expect: {
		output: metadata: labels: {
			"kueue.x-k8s.io/queue-name":             "training"
			"kueue.x-k8s.io/priority-class"?:        _|_
			"kueue.x-k8s.io/max-exec-time-seconds"?: _|_
		}
		outputs: {} @exact()
	}
}

"puts a Deployment in the queue, leaving its pods to Kueue": test.#TraitRender & _trait & {
	_workload: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: "train"
		spec: template: spec: containers: [{name: "train", image: "serve:1.4"}]
	}
	parameter: queue: "training"
	expect: output: {
		metadata: labels: "kueue.x-k8s.io/queue-name": "training"
		spec: template: metadata?:                     _|_
	}
}

"puts a StatefulSet in the queue": test.#TraitRender & _trait & {
	_workload: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: name: "train", spec: template: spec: containers: [{name: "train"}]}
	parameter: queue: "training"
	expect: output: metadata: labels: "kueue.x-k8s.io/queue-name": "training"
}

"puts a CronJob's runs in the queue through its job template": test.#TraitRender & _trait & {
	_workload: {
		apiVersion: "batch/v1"
		kind:       "CronJob"
		metadata: name: "train"
		spec: {
			schedule: "0 2 * * *"
			jobTemplate: spec: template: spec: containers: [{name: "train"}]
		}
	}
	parameter: queue: "training"
	expect: output: {
		metadata: labels: "kueue.x-k8s.io/queue-name"?: _|_
		spec: jobTemplate: metadata: labels: "kueue.x-k8s.io/queue-name": "training"
	}
}

"puts any other job kind in the queue by its own labels": test.#TraitRender & _trait & {
	_workload: {apiVersion: "jobset.x-k8s.io/v1alpha2", kind: "JobSet", metadata: name: "train", spec: replicatedJobs: []}
	parameter: queue: "training"
	expect: output: metadata: labels: "kueue.x-k8s.io/queue-name": "training"
}

"a priority class and a time limit are labels too": test.#TraitRender & _trait & {
	parameter: {queue: "training", priorityClass: "high", maxExecutionTime: 3600}
	expect: output: metadata: labels: {
		"kueue.x-k8s.io/queue-name":            "training"
		"kueue.x-k8s.io/priority-class":        "high"
		"kueue.x-k8s.io/max-exec-time-seconds": "3600"
	}
}

"refuses a DaemonSet, which Kueue cannot queue": test.#TraitRender & _trait & {
	_workload: {apiVersion: "apps/v1", kind: "DaemonSet", metadata: name: "train", spec: template: spec: containers: [{name: "train"}]}
	parameter: queue: "training"
	expect: error:    =~"Kueue cannot queue a DaemonSet: put the kueue/v1alpha1/queued trait on"
}

"refuses a trait with no queue": test.#TraitRender & _trait & {
	parameter: {}
	expect: error: =~"queue"
}

"refuses a time limit under a second": test.#TraitRender & _trait & {
	parameter: {queue: "training", maxExecutionTime: 0}
	expect: error: =~"maxExecutionTime"
}

// #TraitStatus needs a trait that renders outputs, so the status goes through a component carrying the trait.
_carrying: {
	definition: "fixtures/job"
	context: name: "train"
}

"healthy, naming the queue: the component's own health carries the wait": test.#ComponentStatus & _carrying & {
	traits: [{definition: "../definitions/kueue-v1alpha1-queued", parameter: queue: "training"}]
	expect: traits: "kueue-v1alpha1-queued": {healthy: true, message: "Queued through training", details: queue: "training"}
}

"the message and details carry the priority class": test.#ComponentStatus & _carrying & {
	traits: [{definition: "../definitions/kueue-v1alpha1-queued", parameter: {queue: "training", priorityClass: "high"}}]
	expect: traits: "kueue-v1alpha1-queued": {healthy: true, message: "Queued through training at priority high", details: {queue: "training", priorityClass: "high"}}
}
