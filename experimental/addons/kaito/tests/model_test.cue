import "vela/test"

_def: definition: "../crates/kaito/v1alpha1/definitions/model"
_model: _def & {context: {name: "phi4-mini", namespace: "ai"}}

_aikit: _def & {
	context: {name: "llama", namespace: "ai"}
	parameter: {
		image: "ghcr.io/kaito-project/aikit/llama3.2:1b"
		args: ["run", "--address=:5000"]
		resources: requests: memory: "4Gi"
	}
}

"a preset model": test.#ComponentRender & _model & {
	parameter: {
		model:        "microsoft/Phi-4-mini-instruct"
		instanceType: "Standard_NC24ads_A100_v4"
		nodeSelector: apps: "phi4-mini"
	}
	expect: output: {
		apiVersion: "kaito.sh/v1beta1"
		kind:       "Workspace"
		metadata: {
			name: "phi4-mini"
			annotations: {} @exact()
		}
		resource: {
			instanceType: "Standard_NC24ads_A100_v4"
			labelSelector: matchLabels: apps: "phi4-mini"
			partition?: _|_
		}
		inference: {
			preset: {name: "microsoft/Phi-4-mini-instruct", accessMode?: _|_, presetOptions?: _|_}
			template?: _|_
			config?:   _|_
		}
		spec?: _|_
	}
}

"a preset model with nothing but its name lets KAITO pick the nodes": test.#ComponentRender & _model & {
	parameter: model: "phi-4-mini-instruct"
	expect: output: {
		resource: {instanceType?: _|_, labelSelector?: _|_}
		inference: preset: name: "phi-4-mini-instruct"
	}
}

"a model from a container image, for a server such as AIKit on CPU": test.#ComponentRender & _aikit & {
	parameter: {
		env: [{name: "DEBUG", value: "true"}]
		nodeSelector: apps: "llama"
	}
	expect: output: {
		metadata: name: "llama"
		resource: labelSelector: matchLabels: apps: "llama"
		inference: {
			preset?: _|_
			template: spec: containers: [{
				name:  "llama"
				image: "ghcr.io/kaito-project/aikit/llama3.2:1b"
				args: ["run", "--address=:5000"]
				env: [{name: "DEBUG", value: "true"}]
				resources: requests: memory: "4Gi"
				ports: [{containerPort: 5000, name: "http", protocol: "TCP"}]
			}]
		}
	}
}

"an image model takes no args, env or resources unless given": test.#ComponentRender & _model & {
	parameter: image: "ghcr.io/kaito-project/aikit/llama3.2:1b"
	expect: output: inference: template: spec: containers: [{
		image:      "ghcr.io/kaito-project/aikit/llama3.2:1b"
		args?:      _|_
		env?:       _|_
		resources?: _|_
	}]
}

"a gated model reads its token from a Secret": test.#ComponentRender & _model & {
	parameter: {model: "meta-llama/Llama-3.1-8B-Instruct", accessSecret: "hf-token"}
	expect: output: inference: preset: presetOptions: modelAccessSecret: "hf-token"
}

"a preset's image from a private registry": test.#ComponentRender & _model & {
	parameter: {
		model: "phi-4-mini-instruct"
		privateImage: {image: "registry.example.com/kaito/phi-4-mini-instruct:0.2.0", pullSecrets: ["registry"]}
	}
	expect: output: inference: preset: {
		accessMode: "private"
		presetOptions: {
			image: "registry.example.com/kaito/phi-4-mini-instruct:0.2.0"
			imagePullSecrets: ["registry"]
		}
	}
}

"vLLM settings come from a ConfigMap": test.#ComponentRender & _model & {
	parameter: {model: "phi-4-mini-instruct", config: "phi-settings"}
	expect: output: inference: config: "phi-settings"
}

"the runtime, performance mode and speculative decoding are annotations": test.#ComponentRender & _model & {
	parameter: {
		model:               "phi-4-mini-instruct"
		runtime:             "transformers"
		performanceMode:     "throughput"
		speculativeDecoding: true
	}
	expect: output: metadata: annotations: {
		"kaito.sh/runtime":                     "transformers"
		"kaito.sh/performance-mode":            "throughput"
		"kaito.sh/enable-speculative-decoding": "true"
	}
}

"benchmark false turns off the startup benchmark": test.#ComponentRender & _model & {
	parameter: {model: "phi-4-mini-instruct", benchmark: false}
	expect: output: metadata: annotations: "kaito.sh/disable-benchmark": "true"
}

"capacityType and nodeClass go to Karpenter as annotations": test.#ComponentRender & _model & {
	parameter: {model: "phi-4-mini-instruct", instanceType: "Standard_NC24ads_A100_v4", capacityType: "spot", nodeClass: "image-family-azure-linux"}
	expect: output: metadata: annotations: {
		"kaito.sh/capacity-type":   "spot"
		"kaito.sh/node-class-name": "image-family-azure-linux"
	}
}

"a MIG slice of one GPU": test.#ComponentRender & _model & {
	parameter: {model: "phi-4-mini-instruct", gpuPartition: {mode: "mig", profile: "1g.10gb"}}
	expect: output: resource: partition: {mode: "mig", profile: "1g.10gb", count?: _|_}
}

"several whole GPUs": test.#ComponentRender & _model & {
	parameter: {model: "phi-4-mini-instruct", gpuPartition: {mode: "accelerator", count: 2}}
	expect: output: resource: partition: {mode: "accelerator", count: 2, profile?: _|_}
}

"refuses a model given neither way": test.#ComponentRender & _model & {
	parameter: {}
	expect: error: =~"give model, a KAITO preset or Hugging Face model id, or image, a model server's container image"
}

"refuses a model given both ways": test.#ComponentRender & _model & {
	parameter: {model: "phi-4-mini-instruct", image: "ghcr.io/kaito-project/aikit/llama3.2:1b"}
	expect: error: =~"give model or image, not both"
}

"refuses a MIG slice with a GPU count": test.#ComponentRender & _model & {
	parameter: {model: "phi-4-mini-instruct", gpuPartition: {mode: "mig", profile: "1g.10gb", count: 2}}
	expect: error: =~"gpuPartition count applies to mode accelerator"
}

"refuses a MIG slice with no profile": test.#ComponentRender & _model & {
	parameter: {model: "phi-4-mini-instruct", gpuPartition: mode: "mig"}
	expect: error: =~"gpuPartition mode mig needs a profile, such as 1g.10gb"
}

"refuses whole GPUs with a profile": test.#ComponentRender & _model & {
	parameter: {model: "phi-4-mini-instruct", gpuPartition: {mode: "accelerator", count: 2, profile: "1g.10gb"}}
	expect: error: =~"gpuPartition profile applies to mode mig"
}

"refuses whole GPUs with no count": test.#ComponentRender & _model & {
	parameter: {model: "phi-4-mini-instruct", gpuPartition: mode: "accelerator"}
	expect: error: =~"gpuPartition mode accelerator needs a count"
}

"refuses a name KAITO cannot use": test.#ComponentRender & _def & {
	context: name:    "a-model-name-that-runs-on-well-past-the-limit-kaito-has"
	parameter: model: "phi-4-mini-instruct"
	expect: error:    =~"KAITO limits a Workspace name to 52 characters"
}

"refuses preset settings on an image model": test.#ComponentRender & _aikit & {
	parameter: accessSecret: "hf-token"
	expect: error:           =~"accessSecret applies to a model given by model, not by image"
}

"refuses a private preset image on an image model": test.#ComponentRender & _aikit & {
	parameter: privateImage: image: "registry.example.com/x:1"
	expect: error: =~"privateImage applies to a model given by model, not by image"
}

"refuses another runtime on an image model": test.#ComponentRender & _aikit & {
	parameter: runtime: "transformers"
	expect: error:      =~"runtime applies to a model given by model, not by image"
}

"refuses a performance mode on an image model": test.#ComponentRender & _aikit & {
	parameter: performanceMode: "throughput"
	expect: error:              =~"performanceMode applies to a model given by model, not by image"
}

"refuses container settings on a preset model": test.#ComponentRender & _model & {
	parameter: {model: "phi-4-mini-instruct", args: ["--debug"]}
	expect: error: =~"args applies to a model given by image, not by model"
}

"refuses a strength-style typo in the performance mode": test.#ComponentRender & _model & {
	parameter: {model: "phi-4-mini-instruct", performanceMode: "fast"}
	expect: error: =~"parameter.performanceMode"
}

// Status, in the order KAITO's own root cause reads the conditions.

"waiting before KAITO reports anything": test.#ComponentStatus & _model & {
	parameter: model: "phi-4-mini-instruct"
	expect: {healthy: false, message: "Waiting for KAITO"}
}

"not healthy while the GPU node is provisioned, with KAITO's message": test.#ComponentStatus & _model & {
	parameter: {model: "phi-4-mini-instruct", instanceType: "Standard_NC24ads_A100_v4"}
	observed: output: status: conditions: [
		{type: "ResourceReady", status: "False", reason: "NodeClaimNotReady", message: "waiting for nodeclaim"},
		{type: "NodeClaimReady", status: "False", reason: "NodeClaimNotReady", message: "nodeClaim ws12345 is not ready: provisioning Standard_NC24ads_A100_v4"},
		{type: "InferenceReady", status: "False", reason: "InferencePending", message: "Inference workload is not ready"},
		{type: "WorkspaceSucceeded", status: "False", reason: "workspacePending", message: "workspace is waiting for inference workload readiness"},
	]
	expect: {healthy: false, message: "ResourceReady: waiting for nodeclaim"}
}

"a node that is ready moves the message on to the next condition": test.#ComponentStatus & _model & {
	parameter: model: "phi-4-mini-instruct"
	observed: output: status: conditions: [
		{type: "ResourceReady", status: "True", reason: "x", message: "ok"},
		{type: "NodeClaimReady", status: "True", reason: "x", message: "ok"},
		{type: "NodesReady", status: "False", reason: "NodeNotReady", message: "no node matches the label selector"},
	]
	expect: {healthy: false, message: "NodesReady: no node matches the label selector"}
}

"not healthy while the weights download and the pods start": test.#ComponentStatus & _model & {
	parameter: model: "phi-4-mini-instruct"
	observed: output: status: conditions: [
		{type: "ResourceReady", status: "True", reason: "x", message: "ok"},
		{type: "NodesReady", status: "True", reason: "x", message: "ok"},
		{type: "InferenceReady", status: "False", reason: "InferencePending", message: "Inference workload is not ready"},
		{type: "WorkspaceSucceeded", status: "False", reason: "workspacePending", message: "workspace is waiting for inference workload readiness"},
	]
	expect: {healthy: false, message: "InferenceReady: Inference workload is not ready"}
}

"not healthy while the startup benchmark runs": test.#ComponentStatus & _model & {
	parameter: model: "phi-4-mini-instruct"
	observed: output: status: conditions: [
		{type: "ResourceReady", status: "True", reason: "x", message: "ok"},
		{type: "InferenceReady", status: "True", reason: "x", message: "Inference has been deployed successfully"},
		{type: "BenchmarkCompleted", status: "False", reason: "BenchmarkRunning", message: "benchmark is running"},
		{type: "WorkspaceSucceeded", status: "False", reason: "workspacePending", message: "workspace is waiting for the benchmark"},
	]
	expect: {healthy: false, message: "BenchmarkCompleted: benchmark is running"}
}

"not healthy when the benchmark fails": test.#ComponentStatus & _model & {
	parameter: model: "phi-4-mini-instruct"
	observed: output: {
		metadata: namespace: "ai"
		status: {
			state: "NotReady"
			conditions: [
				{type: "InferenceReady", status: "True", reason: "x", message: "Inference has been deployed successfully"},
				{type: "WorkspaceSucceeded", status: "False", reason: "BenchmarkFailed", message: "benchmark timed out after 10m"},
			]
		}
	}
	expect: {healthy: false, message: "WorkspaceSucceeded: benchmark timed out after 10m"}
}

"healthy once KAITO says the workspace succeeded, naming the endpoint": test.#ComponentStatus & _model & {
	parameter: model: "microsoft/Phi-4-mini-instruct"
	observed: output: {
		metadata: namespace: "ai"
		status: {
			state: "Ready"
			conditions: [
				{type: "InferenceReady", status: "True", reason: "x", message: "Inference has been deployed successfully"},
				{type: "WorkspaceSucceeded", status: "True", reason: "workspaceSucceeded", message: "workspace succeeds"},
			]
		}
	}
	expect: {healthy: true, message: "Serving microsoft/Phi-4-mini-instruct at http://phi4-mini.ai.svc/v1"}
}

"an image model serves its image": test.#ComponentStatus & _aikit & {
	observed: output: {
		metadata: namespace: "ai"
		status: {
			state: "Ready"
			conditions: [{type: "WorkspaceSucceeded", status: "True", reason: "workspaceSucceeded", message: "workspace succeeds"}]
		}
	}
	expect: {
		healthy: true
		message: "Serving ghcr.io/kaito-project/aikit/llama3.2:1b at http://llama.ai.svc/v1"
		details: {model: "ghcr.io/kaito-project/aikit/llama3.2:1b", endpoint: "http://llama.ai.svc/v1"}
	}
}

"the details name the endpoint, the nodes and the benchmark's throughput": test.#ComponentStatus & _model & {
	parameter: {model: "microsoft/Phi-4-mini-instruct", instanceType: "Standard_NC24ads_A100_v4"}
	observed: output: {
		metadata: namespace: "ai"
		status: {
			state: "Ready"
			workerNodes: ["aks-ws12345-0", "aks-ws12345-1"]
			maxModelLen: 131072
			performance: metrics: peakTokensPerMinute: {description: "stress/high-concurrency", value: "41000", unit: "tokens/min"}
			conditions: [{type: "WorkspaceSucceeded", status: "True", reason: "workspaceSucceeded", message: "workspace succeeds"}]
		}
	}
	expect: details: {
		endpoint:     "http://phi4-mini.ai.svc/v1"
		state:        "Ready"
		model:        "microsoft/Phi-4-mini-instruct"
		instanceType: "Standard_NC24ads_A100_v4"
		nodes:        "aks-ws12345-0, aks-ws12345-1"
		maxModelLen:  "131072"
		throughput:   "41000 tokens/min"
	}
}

"before KAITO reports, the details hold what was asked for": test.#ComponentStatus & _model & {
	parameter: model: "phi-4-mini-instruct"
	observed: output: metadata: namespace: "ai"
	expect: details: {
		endpoint:      "http://phi4-mini.ai.svc/v1"
		model:         "phi-4-mini-instruct"
		state?:        _|_
		nodes?:        _|_
		throughput?:   _|_
		instanceType?: _|_
	}
}
