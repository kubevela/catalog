import "vela/test"

_autoscaler: {
	definition: "datadog-operator/v1alpha1/autoscaler"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop"}
}

"scales the component's workload between its replica bounds, on CPU by default as Datadog does": test.#TraitRender & _autoscaler & {
	parameter: maxReplicas: 10
	expect: outputs: autoscaler: {
		apiVersion: "datadoghq.com/v1alpha2"
		kind:       "DatadogPodAutoscaler"
		metadata: name: "shop"
		spec: {
			owner: "Local"
			targetRef: {apiVersion: "apps/v1", kind: "Deployment", name: "shop"}
			constraints: {minReplicas: 1, maxReplicas: 10}
			applyPolicy: mode: "Apply"
		} @exact()
	}
}

"objectives per resource, for the pod or one container": test.#TraitRender & _autoscaler & {
	parameter: {
		minReplicas: 2
		maxReplicas: 8
		objectives: [{resource: "cpu", utilization: 70}, {resource: "memory", utilization: 80, container: "app"}]
	}
	expect: outputs: autoscaler: spec: {
		constraints: {minReplicas: 2, maxReplicas: 8}
		objectives: [
			{type: "PodResource", podResource: {name: "cpu", value: {type: "Utilization", utilization: 70}}},
			{type: "ContainerResource", containerResource: {name: "memory", container: "app", value: {type: "Utilization", utilization: 80}}},
		]
	}
}

"Preview recommends without applying, and the scaling rules pass through": test.#TraitRender & _autoscaler & {
	parameter: {
		maxReplicas: 4
		mode:        "Preview"
		scaleUp: {strategy: "Max", stabilizationWindowSeconds: 60, rules: [{type: "Percent", value: 100, periodSeconds: 60}]}
		scaleDown: {strategy: "Disabled"}
	}
	expect: outputs: autoscaler: spec: applyPolicy: {
		mode: "Preview"
		scaleUp: {strategy: "Max", stabilizationWindowSeconds: 60, rules: [{type: "Percent", value: 100, periodSeconds: 60}]}
		scaleDown: strategy: "Disabled"
	}
}

"a StatefulSet as the target": test.#TraitRender & {
	definition: "datadog-operator/v1alpha1/autoscaler"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: name: "shop"}
	parameter: maxReplicas: 3
	expect: outputs: autoscaler: spec: targetRef: {apiVersion: "apps/v1", kind: "StatefulSet", name: "shop"}
}

"refuses a maximum below the minimum": test.#TraitRender & _autoscaler & {
	parameter: {minReplicas: 5, maxReplicas: 3}
	expect: error: =~"maxReplicas 3 is below minReplicas 5"
}

"refuses a utilisation over 100": test.#TraitRender & _autoscaler & {
	parameter: {maxReplicas: 3, objectives: [{resource: "cpu", utilization: 120}]}
	expect: error: =~"invalid value 120"
}

"active, with the replicas and requests it recommends": test.#TraitStatus & _autoscaler & {
	parameter: maxReplicas: 10
	observed: outputs: autoscaler: status: {
		conditions: [{type: "Active", status: "True"}, {type: "Error", status: "False"}]
		currentReplicas: 3
		horizontal: target: {desiredReplicas: 4, source: "Autoscaling"}
		vertical: target: {podCPURequest: "250m", podMemoryRequest: "256Mi", desiredResources: [], source: "Autoscaling", version: "1"}
	}
	expect: {
		healthy: true
		message: "Active: 3 replicas, 4 recommended"
		details: {currentReplicas: "3", desiredReplicas: "4", cpuRequest: "250m", memoryRequest: "256Mi"}
	}
}

"not healthy in error, saying why": test.#TraitStatus & _autoscaler & {
	parameter: maxReplicas: 10
	observed: outputs: autoscaler: status: conditions: [{type: "Active", status: "True"}, {type: "Error", status: "True", message: "workload autoscaling is not enabled"}]
	expect: {healthy: false, message: "Error: workload autoscaling is not enabled"}
}

"waiting for the Cluster Agent before it reports": test.#TraitStatus & _autoscaler & {
	parameter: maxReplicas: 10
	observed: outputs: autoscaler: status: {}
	expect: {healthy: false, message: "Waiting for the Datadog Cluster Agent: workload autoscaling is on with the addon's features.autoscaling"}
}
