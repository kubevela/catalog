import "vela/test"

_llm: {
	definition: "../crates/kserve/v1alpha1/definitions/llm-inference-service"
	context: {name: "qwen", namespace: "ml-demo"}
}

_qwen: model: uri: "hf://Qwen/Qwen2.5-0.5B-Instruct"

"an LLMInferenceService with the managed gateway, route and scheduler": test.#ComponentRender & _llm & {
	parameter: _qwen
	expect: output: {
		apiVersion: "serving.kserve.io/v1alpha2"
		kind:       "LLMInferenceService"
		metadata: name: "qwen"
		spec: {
			model: {uri: "hf://Qwen/Qwen2.5-0.5B-Instruct", name?: _|_}
			replicas: 1
			router: {gateway: {}, route: {}, scheduler: {}}
			template?:    _|_
			baseRefs?:    _|_
			parallelism?: _|_
			prefill?:     _|_
		}
	}
}

"the model's served name, replicas and its main container": test.#ComponentRender & _llm & {
	parameter: {
		model: {uri: "hf://Qwen/Qwen2.5-0.5B-Instruct", name: "qwen"}
		replicas: 2
		image:    "ghcr.io/llm-d/llm-d-inference-sim:v0.5.1"
		args: ["--model", "qwen"]
		env: [{name: "HF_TOKEN", secretRef: {name: "hf-token", key: "token"}}]
		resources: {requests: {cpu: "1", memory: "4Gi"}, limits: memory: "6Gi"}
	}
	expect: output: spec: {
		model: name: "qwen"
		replicas: 2
		template: containers: [{
			name:  "main"
			image: "ghcr.io/llm-d/llm-d-inference-sim:v0.5.1"
			args: ["--model", "qwen"]
			env: [{name: "HF_TOKEN", valueFrom: secretKeyRef: {name: "hf-token", key: "token"}}]
			resources: {requests: {cpu: "1", memory: "4Gi"}, limits: memory: "6Gi"}
		}]
	}
}

"router parts can be left out": test.#ComponentRender & _llm & {
	parameter: _qwen & {router: {gateway: false, route: false, scheduler: false}}
	expect: output: spec: router: {gateway?: _|_, route?: _|_, scheduler?: _|_}
}

"a gateway of your own": test.#ComponentRender & _llm & {
	parameter: _qwen & {gatewayRef: {name: "inference", namespace: "envoy-gateway-system"}}
	expect: output: spec: router: gateway: refs: [{name: "inference", namespace: "envoy-gateway-system"}]
}

"refuses a gateway of your own without the gateway part": test.#ComponentRender & _llm & {
	parameter: _qwen & {router: gateway: false, gatewayRef: {name: "inference", namespace: "envoy-gateway-system"}}
	expect: error: =~"gatewayRef needs router.gateway: leave it on, or drop gatewayRef"
}

"presets name the configs to build on": test.#ComponentRender & _llm & {
	parameter: _qwen & {presets: ["kserve-config-llm-template", "kserve-config-llm-scheduler"]}
	expect: output: spec: baseRefs: [{name: "kserve-config-llm-template"}, {name: "kserve-config-llm-scheduler"}]
}

"parallelism passes through": test.#ComponentRender & _llm & {
	parameter: _qwen & {parallelism: {tensor: 2, pipeline: 1}}
	expect: output: spec: parallelism: {tensor: 2, pipeline: 1, data?: _|_}
}

"prefill splits off its own pods, with their resources": test.#ComponentRender & _llm & {
	parameter: _qwen & {prefill: {replicas: 2, resources: limits: memory: "8Gi"}}
	expect: output: spec: prefill: {
		replicas: 2
		template: containers: [{name: "main", resources: limits: memory: "8Gi"}]
	}
}

"refuses a model URI KServe cannot read": test.#ComponentRender & _llm & {
	parameter: model: uri: "ftp://models.example.com/qwen"
	expect: error: =~#"invalid value "ftp://models.example.com/qwen""#
}

"refuses parallelism of zero": test.#ComponentRender & _llm & {
	parameter: _qwen & {parallelism: tensor: 0}
	expect: error: =~"parameter.parallelism.tensor: invalid value 0"
}

// Status.

"healthy once ready, with its URL and the presets it took": test.#ComponentStatus & _llm & {
	parameter: _qwen & {model: name: "qwen"}
	observed: output: status: {
		conditions: [
			{type: "MainWorkloadReady", status: "True"},
			{type: "RouterReady", status: "True"},
			{type: "Ready", status: "True"},
		]
		url: "http://kserve-gateway.example.com/ml-demo/qwen"
		addresses: [{url: "http://kserve-gateway.example.com/ml-demo/qwen"}, {url: "http://10.0.0.5/ml-demo/qwen"}]
		appliedConfigs: [{name: "kserve-config-llm-template"}, {name: "kserve-config-llm-router-route"}]
	}
	expect: {
		healthy: true
		message: "Ready"
		details: {
			url:       "http://kserve-gateway.example.com/ml-demo/qwen"
			addresses: "http://kserve-gateway.example.com/ml-demo/qwen, http://10.0.0.5/ml-demo/qwen"
			model:     "qwen"
			presets:   "kserve-config-llm-template, kserve-config-llm-router-route"
		}
	}
}

"not ready names the first part that is not, with its reason and message": test.#ComponentStatus & _llm & {
	parameter: _qwen
	observed: output: status: conditions: [
		{type: "MainWorkloadReady", status: "True"},
		{type: "RouterReady", status: "False", reason: "GatewayNotFound", message: "Gateway kserve/kserve-ingress-gateway not found"},
		{type: "InferencePoolReady", status: "False", reason: "NotReady"},
		{type: "Ready", status: "False"},
	]
	expect: {healthy: false, message: "RouterReady: GatewayNotFound: Gateway kserve/kserve-ingress-gateway not found"}
}

"not ready with only a reason gives the reason": test.#ComponentStatus & _llm & {
	parameter: _qwen
	observed: output: status: conditions: [{type: "MainWorkloadReady", status: "False", reason: "MinimumReplicasUnavailable"}, {type: "Ready", status: "False"}]
	expect: {healthy: false, message: "MainWorkloadReady: MinimumReplicasUnavailable"}
}

"waiting before KServe reports anything": test.#ComponentStatus & _llm & {
	parameter: _qwen
	observed: output: {}
	expect: {healthy: false, message: "Waiting for KServe", details: {url?: _|_, model: "hf://Qwen/Qwen2.5-0.5B-Instruct"}}
}
