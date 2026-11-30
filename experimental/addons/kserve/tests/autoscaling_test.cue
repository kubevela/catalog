import "vela/test"

_scale: {
	definition: "../definitions/kserve-v1alpha1-autoscaling"
	context: {name: "sklearn-iris", namespace: "ml-demo"}
	workload: {
		apiVersion: "serving.kserve.io/v1beta1"
		kind:       "InferenceService"
		metadata: name: "sklearn-iris"
		spec: predictor: {
			minReplicas: 1
			maxReplicas: 1
			model: {modelFormat: name: "sklearn", storageUri: "gs://kfserving-examples/models/sklearn/1.0/model"}
		}
	}
}

"scales the predictor between its bounds on a metric, over the component's replicas": test.#TraitRender & _scale & {
	parameter: {minReplicas: 1, maxReplicas: 3, metric: "cpu", target: 70}
	expect: output: spec: predictor: {
		minReplicas: 1
		maxReplicas: 3
		scaleMetric: "cpu"
		scaleTarget: 70
		model: modelFormat: name: "sklearn"
	}
}

"cpu is the default metric, and the target is KServe's unless set": test.#TraitRender & _scale & {
	parameter: maxReplicas: 4
	expect: output: spec: predictor: {minReplicas: 1, maxReplicas: 4, scaleMetric: "cpu", scaleTarget?: _|_}
}

"scale to zero on Knative, by concurrency": test.#TraitRender & _scale & {
	parameter: {minReplicas: 0, maxReplicas: 5, metric: "concurrency", target: 10}
	expect: output: spec: predictor: {minReplicas: 0, maxReplicas: 5, scaleMetric: "concurrency", scaleTarget: 10}
}

"refuses a minimum above the maximum": test.#TraitRender & _scale & {
	parameter: {minReplicas: 4, maxReplicas: 2}
	expect: error: =~"minReplicas 4 is more than maxReplicas 2"
}

"refuses a metric KServe does not scale on": test.#TraitRender & _scale & {
	parameter: {maxReplicas: 2, metric: "gpu"}
	expect: error: =~"parameter.metric: .*empty disjunction"
}

"refuses a maximum of zero": test.#TraitRender & _scale & {
	parameter: maxReplicas: 0
	expect: error:          =~"parameter.maxReplicas: invalid value 0"
}

"refuses a component that is not a kserve inference service": test.#TraitRender & {
	definition: "../definitions/kserve-v1alpha1-autoscaling"
	context: name: "sklearn-iris"
	workload: {apiVersion: "serving.kserve.io/v1alpha2", kind: "LLMInferenceService", metadata: name: "sklearn-iris", spec: {}}
	parameter: maxReplicas: 3
	expect: error: =~"kserve/v1alpha1/autoscaling scales a kserve/v1alpha1/inference-service component, and this one renders a LLMInferenceService"
}

// A trait's status is read with the component it is attached to.
_served: {
	definition: "../definitions/kserve-v1alpha1-inference-service"
	context: {name: "sklearn-iris", namespace: "ml-demo"}
	parameter: {modelFormat: "sklearn", storageUri: "gs://kfserving-examples/models/sklearn/1.0/model"}
}

"names the bounds and the metric": test.#ComponentStatus & _served & {
	traits: [{definition: "../definitions/kserve-v1alpha1-autoscaling", parameter: {maxReplicas: 3, target: 70}}]
	expect: traits: "kserve-v1alpha1-autoscaling": {
		message: "Scales between 1 and 3 replicas on cpu, target 70"
		details: {minReplicas: "1", maxReplicas: "3", metric: "cpu", target: "70"}
	}
}

"leaves the target out when KServe's default applies": test.#ComponentStatus & _served & {
	traits: [{definition: "../definitions/kserve-v1alpha1-autoscaling", parameter: {minReplicas: 0, maxReplicas: 5, metric: "concurrency"}}]
	expect: traits: "kserve-v1alpha1-autoscaling": {
		message: "Scales between 0 and 5 replicas on concurrency"
		details: target?: _|_
	}
}
