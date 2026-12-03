import "vela/test"

_trait: {
	definition: "../crates/volcano/v1alpha1/definitions/scheduling"
	context: name: "serve"
	_workload: *_deployment | {...}
	workload: _workload
}

_deployment: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	metadata: name: "serve"
	spec: template: spec: containers: [{name: "serve", image: "server:1.4"}]
}

"hands a Deployment's pods to Volcano in the default queue": test.#TraitRender & _trait & {
	parameter: {}
	expect: {
		output: {
			metadata: annotations: "scheduling.volcano.sh/group-min-member"?: _|_
			spec: template: {
				metadata: annotations: {"scheduling.volcano.sh/queue-name": "default"} @exact()
				spec: {schedulerName: "volcano", priorityClassName?: _|_}
			}
		}
		outputs: {} @exact()
	}
}

"a queue, a gang size and a priority": test.#TraitRender & _trait & {
	parameter: {queue: "serving", minAvailable: 2, priorityClassName: "high"}
	expect: output: {
		// Volcano reads the gang size from the pods' owner, which a Deployment's ReplicaSet copies from it.
		metadata: annotations: "scheduling.volcano.sh/group-min-member": "2"
		spec: template: {
			metadata: annotations: "scheduling.volcano.sh/queue-name": "serving"
			spec: {schedulerName: "volcano", priorityClassName: "high"}
		}
	}
}

"another Volcano scheduler, by name": test.#TraitRender & _trait & {
	parameter: schedulerName: "batch"
	expect: output: spec: template: spec: schedulerName: "batch"
}

"a StatefulSet's pods too": test.#TraitRender & _trait & {
	_workload: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: name: "serve", spec: template: spec: containers: [{name: "serve"}]}
	parameter: {queue: "serving", minAvailable: 3}
	expect: output: {
		metadata: annotations: "scheduling.volcano.sh/group-min-member": "3"
		spec: template: {
			metadata: annotations: "scheduling.volcano.sh/queue-name": "serving"
			spec: schedulerName: "volcano"
		}
	}
}

"a Kubernetes Job's pods too": test.#TraitRender & _trait & {
	_workload: {apiVersion: "batch/v1", kind: "Job", metadata: name: "serve", spec: template: spec: containers: [{name: "serve"}]}
	parameter: queue: "batch"
	expect: output: spec: template: {
		metadata: annotations: "scheduling.volcano.sh/queue-name": "batch"
		spec: schedulerName: "volcano"
	}
}

"refuses a gang size under one": test.#TraitRender & _trait & {
	parameter: minAvailable: 0
	expect: error:           =~"minAvailable"
}

// #TraitStatus needs a trait that renders outputs, so the status goes through a component carrying the trait.
_carrying: {
	definition: "fixtures/deployment"
	context: name: "serve"
}

"healthy, naming the queue and the scheduler": test.#ComponentStatus & _carrying & {
	traits: [{definition: "../crates/volcano/v1alpha1/definitions/scheduling", parameter: {}}]
	expect: traits: scheduling: {healthy: true, message: "Scheduled by volcano in queue default", details: {queue: "default", schedulerName: "volcano"}}
}

"the gang size is in the message and details": test.#ComponentStatus & _carrying & {
	traits: [{definition: "../crates/volcano/v1alpha1/definitions/scheduling", parameter: {queue: "serving", minAvailable: 2}}]
	expect: traits: scheduling: {healthy: true, message: "Scheduled by volcano in queue serving, gang of 2", details: {queue: "serving", minAvailable: "2"}}
}
