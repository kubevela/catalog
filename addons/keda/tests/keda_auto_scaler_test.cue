import "vela/test"

// keda-auto-scaler ships as released, with conflictsWith and a status message; it reports no health, as before.
_kas: {
	definition: "../definitions/keda-scaler"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop"}
}

"renders the ScaledObject as 2.x did": test.#TraitRender & _kas & {
	parameter: triggers: [{type: "cron", metadata: {timezone: "Europe/Dublin", start: "0 8 * * *", end: "0 20 * * *", desiredReplicas: "3"}}]
	expect: outputs: scaler: {
		apiVersion: "keda.sh/v1alpha1"
		kind:       "ScaledObject"
		metadata: name: "shop"
		spec: {
			scaleTargetRef: {apiVersion: "apps/v1", kind: "Deployment", envSourceContainerName: "", name: "shop"}
			pollingInterval:  30
			cooldownPeriod:   60
			idleReplicaCount: 0
			minReplicaCount:  1
			maxReplicaCount:  100
			fallback: {failureThreshold: 3, replicas: 1}
			triggers: [{type: "cron", metadata: {timezone: "Europe/Dublin", start: "0 8 * * *", end: "0 20 * * *", desiredReplicas: "3"}}]
		} @exact()
	}
}

"fallback replicas follow minReplicaCount, and a partial fallback keeps the other default": test.#TraitRender & _kas & {
	parameter: {
		triggers: [{type: "cpu", metadata: value: "70"}]
		minReplicaCount: 2
		fallback: failureThreshold: 5
	}
	expect: outputs: scaler: spec: fallback: {failureThreshold: 5, replicas: 2} @exact()
}

"says what KEDA reports, active": test.#TraitStatus & _kas & {
	parameter: triggers: [{type: "cpu", metadata: value: "70"}]
	observed: outputs: scaler: status: conditions: [{type: "Ready", status: "True"}, {type: "Active", status: "True"}]
	expect: {healthy: true, message: "Active"}
}

"says why KEDA can't scale it, still reporting no health as before": test.#TraitStatus & _kas & {
	parameter: triggers: [{type: "cpu", metadata: value: "70"}]
	observed: outputs: scaler: status: conditions: [{type: "Ready", status: "False", message: "ScaledObject doesn't have correct triggers specification"}]
	expect: {healthy: true, message: "Not ready: ScaledObject doesn't have correct triggers specification"}
}

"waits for KEDA": test.#TraitStatus & _kas & {
	parameter: triggers: [{type: "cpu", metadata: value: "70"}]
	observed: outputs: scaler: status: {}
	expect: message: "Waiting for KEDA"
}
