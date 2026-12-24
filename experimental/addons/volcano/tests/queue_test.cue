import "vela/test"

_queue: {
	definition: "../crates/volcano/v1alpha1/definitions/queue"
	context: {name: "research", namespace: "platform"}
}

"a queue with Volcano's defaults": test.#ComponentRender & _queue & {
	parameter: {}
	expect: output: {
		apiVersion: "scheduling.volcano.sh/v1beta1"
		kind:       "Queue"
		metadata: name: "research"
		spec: {weight: 1, reclaimable: true} @exact()
	}
}

"a weighted queue with a cap, a share and a guarantee": test.#ComponentRender & _queue & {
	parameter: {
		weight:      4
		reclaimable: false
		capability: {cpu: "16", memory: "64Gi", gpu: 4}
		deserved: {cpu: 8, memory: "32Gi"}
		guarantee: {cpu: "2", memory: "8Gi"}
		priority: 10
	}
	expect: output: spec: {
		weight:      4
		reclaimable: false
		capability: {cpu: "16", memory: "64Gi", "nvidia.com/gpu": 4} @exact()
		deserved: {cpu: 8, memory: "32Gi"} @exact()
		guarantee: resource: {cpu: "2", memory: "8Gi"} @exact()
		priority: 10
	}
}

"GPUs count as the device resource named": test.#ComponentRender & _queue & {
	parameter: {capability: gpu: 8, gpuResource: "amd.com/gpu"}
	expect: output: spec: capability: {"amd.com/gpu": 8} @exact()
}

"a child queue under a parent, for Volcano's hierarchical capacity plugin": test.#ComponentRender & _queue & {
	parameter: {parent: "platform", deserved: cpu: "4"}
	expect: output: spec: parent: "platform"
}

"refuses a queue that is its own parent": test.#ComponentRender & _queue & {
	parameter: parent: "research"
	expect: error:     =~"queue research can't be its own parent"
}

"refuses Volcano's own root queue": test.#ComponentRender & {
	definition: _queue.definition
	context: name: "root"
	parameter: {}
	expect: error: =~"Volcano makes the root and default queues itself: name the component something else"
}

"refuses Volcano's own default queue": test.#ComponentRender & {
	definition: _queue.definition
	context: name: "default"
	parameter: {}
	expect: error: =~"Volcano makes the root and default queues itself"
}

"refuses a weight below one": test.#ComponentRender & _queue & {
	parameter: weight: 0
	expect: error:     =~"weight"
}

"refuses CPU that isn't a quantity": test.#ComponentRender & _queue & {
	parameter: capability: cpu: "four"
	expect: error: =~"cpu"
}

// Volcano 1.16 reports what a queue holds as allocated, not as job counts.
"healthy once open, with what it holds": test.#ComponentStatus & _queue & {
	parameter: {}
	observed: output: status: {state: "Open", allocated: {cpu: "900m", memory: "192Mi", pods: "3"}, reservation: {}}
	expect: {
		healthy: true
		message: "Open: 900m CPU, 192Mi memory allocated"
		details: {state: "Open", "allocated.cpu": "900m", "allocated.memory": "192Mi", "allocated.pods": "3"} @exact()
	}
}

"open and holding nothing": test.#ComponentStatus & _queue & {
	parameter: {}
	observed: output: status: state: "Open"
	expect: {healthy: true, message: "Open: nothing allocated"}
}

"the job counts an older Volcano reports are in the details": test.#ComponentStatus & _queue & {
	parameter: {}
	observed: output: status: {state: "Open", running: 2, pending: 1, inqueue: 3, completed: 7}
	expect: details: {state: "Open", running: "2", inqueue: "3", pending: "1", completed: "7"} @exact()
}

"not healthy while closed": test.#ComponentStatus & _queue & {
	parameter: {}
	observed: output: status: {state: "Closed", allocated: cpu: "0"}
	expect: {healthy: false, message: "Closed: 0 CPU allocated"}
}

"not healthy before Volcano opens it": test.#ComponentStatus & _queue & {
	parameter: {}
	expect: {healthy: false, message: "Waiting for Volcano"}
}
