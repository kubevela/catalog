import "vela/test"

_gpuIsvc: {
	definition: "../definitions/kserve-v1alpha1-accelerator"
	context: {name: "qwen", namespace: "ml-demo"}
	workload: {
		apiVersion: "serving.kserve.io/v1beta1"
		kind:       "InferenceService"
		metadata: name: "qwen"
		spec: predictor: {
			minReplicas: 1
			maxReplicas: 1
			model: {
				modelFormat: name: "huggingface"
				storageUri: "hf://Qwen/Qwen2.5-0.5B-Instruct"
				resources: {requests: {cpu: "1", memory: "4Gi"}, limits: {cpu: "2", memory: "6Gi"}}
			}
		}
	}
}

_gpuLlm: {
	definition: "../definitions/kserve-v1alpha1-accelerator"
	context: {name: "qwen", namespace: "ml-demo"}
	workload: {
		apiVersion: "serving.kserve.io/v1alpha2"
		kind:       "LLMInferenceService"
		metadata: name: "qwen"
		spec: {
			model: uri: "hf://Qwen/Qwen2.5-0.5B-Instruct"
			replicas: 1
			template: containers: [{name: "main", resources: limits: memory: "6Gi"}]
		}
	}
}

"one NVIDIA GPU on the model's container, as a request and a limit": test.#TraitRender & _gpuIsvc & {
	parameter: {}
	expect: output: spec: predictor: model: resources: {
		requests: {cpu: "1", memory: "4Gi", "nvidia.com/gpu": 1}
		limits: {cpu: "2", memory: "6Gi", "nvidia.com/gpu": 1}
	}
}

"another vendor's devices, with the nodes and taints that carry them": test.#TraitRender & _gpuIsvc & {
	parameter: {
		count:    2
		resource: "amd.com/gpu"
		nodeSelector: "node.kubernetes.io/instance-type": "mi300x"
		tolerations: [{key: "amd.com/gpu", operator: "Exists", effect: "NoSchedule"}]
	}
	expect: output: spec: predictor: {
		model: resources: {requests: "amd.com/gpu": 2, limits: "amd.com/gpu": 2}
		nodeSelector: "node.kubernetes.io/instance-type": "mi300x"
		tolerations: [{key: "amd.com/gpu", operator: "Exists", effect: "NoSchedule"}]
	}
}

"on an LLMInferenceService, the main container gets the devices": test.#TraitRender & _gpuLlm & {
	parameter: tolerations: [{key: "nvidia.com/gpu", operator: "Exists"}]
	expect: output: spec: template: {
		containers: [{
			name: "main"
			resources: {requests: "nvidia.com/gpu": 1, limits: {memory: "6Gi", "nvidia.com/gpu": 1}}
		}]
		tolerations: [{key: "nvidia.com/gpu", operator: "Exists"}]
	}
}

"on an LLMInferenceService with no container of its own, the main one is added": test.#TraitRender & {
	definition: "../definitions/kserve-v1alpha1-accelerator"
	context: {name: "qwen", namespace: "ml-demo"}
	workload: {
		apiVersion: "serving.kserve.io/v1alpha2"
		kind:       "LLMInferenceService"
		metadata: name: "qwen"
		spec: {model: uri: "hf://Qwen/Qwen2.5-0.5B-Instruct", replicas: 1}
	}
	parameter: {}
	expect: output: spec: template: containers: [{name: "main", resources: limits: "nvidia.com/gpu": 1}]
}

"refuses no devices": test.#TraitRender & _gpuIsvc & {
	parameter: count: 0
	expect: error:    =~"parameter.count: invalid value 0"
}

"refuses a resource name that is not vendor/name": test.#TraitRender & _gpuIsvc & {
	parameter: resource: "gpu"
	expect: error:       =~#"invalid value "gpu""#
}

"tolerations join the model's own, by key": test.#TraitRender & {
	definition: "../definitions/kserve-v1alpha1-accelerator"
	context: {name: "qwen", namespace: "ml-demo"}
	workload: {
		apiVersion: "serving.kserve.io/v1beta1"
		kind:       "InferenceService"
		metadata: name: "qwen"
		spec: predictor: {
			tolerations: [{key: "ml", operator: "Exists"}]
			model: {modelFormat: name: "huggingface", storageUri: "hf://Qwen/Qwen2.5-0.5B-Instruct"}
		}
	}
	parameter: tolerations: [{key: "nvidia.com/gpu", operator: "Exists", effect: "NoSchedule"}]
	expect: output: spec: predictor: tolerations: [
		{key: "ml", operator: "Exists"},
		{key: "nvidia.com/gpu", operator: "Exists", effect: "NoSchedule"},
	]
}

"refuses a component that is not a kserve model": test.#TraitRender & {
	definition: "../definitions/kserve-v1alpha1-accelerator"
	context: name: "web"
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "web", spec: {}}
	expect: error: =~"kserve/v1alpha1/accelerator gives devices to a kserve/v1alpha1/inference-service or kserve/v1alpha1/llm-inference-service component, and this one renders a Deployment"
}

// A trait's status is read with the component it is attached to.
_served: {
	definition: "../definitions/kserve-v1alpha1-inference-service"
	context: {name: "qwen", namespace: "ml-demo"}
	parameter: {modelFormat: "huggingface", storageUri: "hf://Qwen/Qwen2.5-0.5B-Instruct"}
}

"names the devices it gives the model": test.#ComponentStatus & _served & {
	traits: [{definition: "../definitions/kserve-v1alpha1-accelerator", parameter: {count: 2, resource: "amd.com/gpu"}}]
	expect: traits: "kserve-v1alpha1-accelerator": {message: "2 amd.com/gpu per replica", details: {resource: "amd.com/gpu", count: "2"}}
}

"names one NVIDIA GPU by default": test.#ComponentStatus & _served & {
	traits: [{definition: "../definitions/kserve-v1alpha1-accelerator", parameter: {}}]
	expect: traits: "kserve-v1alpha1-accelerator": {message: "1 nvidia.com/gpu per replica", details: {resource: "nvidia.com/gpu", count: "1"}}
}
