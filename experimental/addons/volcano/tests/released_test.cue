import "vela/test"

// 1.0.0's three components ship as released: free-form fields, each null unless set, rendered as 1.0.0 did.

"volcano-job renders a Volcano Job as 1.0.0 did": test.#ComponentRender & {
	definition: "../definitions/volcano-job"
	context: {name: "job-1", namespace: "default"}
	parameter: {
		minAvailable:  1
		schedulerName: "volcano"
		queue:         "test"
		policies: [{event: "PodEvicted", action: "RestartJob"}]
		tasks: [{replicas: 1, name: "nginx", template: spec: containers: [{name: "nginx", image: "nginx"}]}]
	}
	expect: output: {
		apiVersion: "batch.volcano.sh/v1alpha1"
		kind:       "Job"
		metadata: name: "job-1"
		spec: {
			schedulerName: "volcano"
			minAvailable:  1
			volumes:       null
			tasks: [{replicas: 1, name: "nginx", template: spec: containers: [{name: "nginx", image: "nginx"}]}]
			policies: [{event: "PodEvicted", action: "RestartJob"}]
			plugins:           null
			queue:             "test"
			maxRetry:          null
			priorityClassName: null
		} @exact()
	}
}

"volcano-queue renders a Queue as 1.0.0 did": test.#ComponentRender & {
	definition: "../definitions/volcano-queue"
	context: name: "test"
	parameter: {weight: 1, reclaimable: false, capability: cpu: 1}
	expect: output: {
		apiVersion: "scheduling.volcano.sh/v1beta1"
		kind:       "Queue"
		metadata: name: "test"
		spec: {reclaimable: false, weight: 1, capability: cpu: 1} @exact()
	}
}

"volcano-pod-group renders a PodGroup as 1.0.0 did": test.#ComponentRender & {
	definition: "../definitions/volcano-pod-group"
	context: {name: "pg", namespace: "default"}
	parameter: {queue: "test", minMember: 2}
	expect: output: {
		apiVersion: "scheduling.volcano.sh/v1beta1"
		kind:       "PodGroup"
		metadata: name: "pg"
		spec: {queue: "test", minMember: 2, minResources: null, priorityClassName: null} @exact()
	}
}

"volcano-job says what Volcano reports, as the crate's job does": test.#ComponentStatus & {
	definition: "../definitions/volcano-job"
	context: name: "job-1"
	parameter: {}
	observed: output: status: {state: phase: "Running", running: 1}
	expect: {healthy: true, message: "Running: 1 running, 0 pending, 0 succeeded, 0 failed"}
}

"volcano-queue says what Volcano reports": test.#ComponentStatus & {
	definition: "../definitions/volcano-queue"
	context: name: "test"
	parameter: {}
	observed: output: status: {state: "Open", running: 1}
	expect: {healthy: true, message: "Open: 1 running, 0 inqueue, 0 pending"}
}

"volcano-pod-group says what Volcano reports": test.#ComponentStatus & {
	definition: "../definitions/volcano-pod-group"
	context: {name: "pg", namespace: "default"}
	parameter: {}
	observed: output: status: {phase: "Running", running: 2}
	expect: {healthy: true, message: "Running: 2 running, 0 succeeded, 0 failed"}
}
