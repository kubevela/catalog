import "vela/test"

_def: definition: "../crates/kaito/v1alpha1/definitions/tuning"

_base: _def & {
	context: {name: "phi3-support", namespace: "ai"}
	parameter: {
		model:        "phi-3-mini-128k-instruct"
		instanceType: "Standard_NC24ads_A100_v4"
	}
}

_tune: _base & {
	parameter: {
		input: urls: ["https://example.com/support.parquet"]
		output: image: {name: "registry.example.com/adapters/support-tone:0.1.0", pushSecret: "registry-push"}
	}
}

"a QLoRA tuning job from URLs to an image": test.#ComponentRender & _tune & {
	expect: output: {
		apiVersion: "kaito.sh/v1beta1"
		kind:       "Workspace"
		metadata: name:         "phi3-support"
		resource: instanceType: "Standard_NC24ads_A100_v4"
		inference?: _|_
		tuning: {
			preset: name: "phi-3-mini-128k-instruct"
			method: "qlora"
			input: urls: ["https://example.com/support.parquet"]
			output: {image: "registry.example.com/adapters/support-tone:0.1.0", imagePushSecret: "registry-push"}
			config?: _|_
		}
	}
}

"training data from an image": test.#ComponentRender & _base & {
	parameter: {
		input: image: {name: "registry.example.com/data/support:1", pullSecrets: ["registry"]}
		output: volume: claimName: "adapters"
	}
	expect: output: tuning: input: {image: "registry.example.com/data/support:1", imagePullSecrets: ["registry"], urls?: _|_}
}

"training data from a volume, and the adapter to one": test.#ComponentRender & {
	definition: "../crates/kaito/v1alpha1/definitions/tuning"
	context: {name: "phi3-support", namespace: "ai"}
	parameter: {
		model:  "phi-3-mini-128k-instruct"
		method: "lora"
		input: volume: claimName:  "training-data"
		output: volume: claimName: "adapters"
		config:       "tuning-settings"
		accessSecret: "hf-token"
		nodeSelector: apps: "tuning"
	}
	expect: output: {
		resource: labelSelector: matchLabels: apps: "tuning"
		tuning: {
			method: "lora"
			preset: {name: "phi-3-mini-128k-instruct", presetOptions: modelAccessSecret: "hf-token"}
			input: volumeSource: persistentVolumeClaim: claimName:  "training-data"
			output: volumeSource: persistentVolumeClaim: claimName: "adapters"
			config: "tuning-settings"
		}
	}
}

"refuses two inputs": test.#ComponentRender & _tune & {
	parameter: input: volume: claimName: "training-data"
	expect: error: =~"input is exactly one of urls, image or volume"
}

"refuses no input": test.#ComponentRender & {
	definition: "../crates/kaito/v1alpha1/definitions/tuning"
	context: name: "phi3-support"
	parameter: {model: "phi-3-mini-128k-instruct", input: {}, output: volume: claimName: "adapters"}
	expect: error: =~"input is exactly one of urls, image or volume"
}

"refuses two outputs": test.#ComponentRender & _tune & {
	parameter: output: volume: claimName: "adapters"
	expect: error: =~"output is exactly one of image or volume"
}

"refuses an image output without a push secret": test.#ComponentRender & {
	definition: "../crates/kaito/v1alpha1/definitions/tuning"
	context: name: "phi3-support"
	parameter: {model: "phi-3-mini-128k-instruct", input: urls: ["https://example.com/a"], output: image: name: "registry.example.com/a:1"}
	expect: error: =~"parameter.output.image.pushSecret"
}

"refuses a name KAITO cannot use": test.#ComponentRender & _def & {
	context: name: "a-tuning-job-name-that-runs-on-well-past-the-kaito-limit"
	parameter: {model: "phi-3-mini-128k-instruct", input: urls: ["https://example.com/a"], output: volume: claimName: "adapters"}
	expect: error: =~"KAITO limits a Workspace name to 52 characters"
}

"waiting before KAITO reports anything": test.#ComponentStatus & _tune & {
	expect: {healthy: false, message: "Waiting for KAITO"}
}

"not healthy while the GPU node comes up": test.#ComponentStatus & _tune & {
	observed: output: status: {
		state: "Pending"
		conditions: [
			{type: "ResourceReady", status: "False", reason: "NodeClaimNotReady", message: "waiting for nodeclaim"},
			{type: "JobStarted", status: "False", reason: "WorkspaceTuningJobStatusPending", message: "Tuning job has not started"},
		]
	}
	expect: {healthy: false, message: "ResourceReady: waiting for nodeclaim"}
}

"not healthy while the job runs": test.#ComponentStatus & _tune & {
	observed: output: status: {
		state: "Running"
		conditions: [
			{type: "ResourceReady", status: "True", reason: "x", message: "ok"},
			{type: "JobStarted", status: "True", reason: "WorkspaceTuningJobStatusStarted", message: "Tuning job has started"},
			{type: "WorkspaceSucceeded", status: "False", reason: "workspacePending", message: "workspace has not completed yet, tuning job is running"},
		]
	}
	expect: {healthy: false, message: "Tuning phi-3-mini-128k-instruct with qlora: running"}
}

"healthy once tuned, naming where the adapter went": test.#ComponentStatus & _tune & {
	observed: output: status: {
		state: "Succeeded"
		workerNodes: ["aks-ws67890-0"]
		conditions: [
			{type: "JobStarted", status: "True", reason: "WorkspaceTuningJobStatusStarted", message: "Tuning job has started"},
			{type: "WorkspaceSucceeded", status: "True", reason: "workspaceSucceeded", message: "workspace succeeds"},
		]
	}
	expect: {
		healthy: true
		message: "Tuned: pushed to registry.example.com/adapters/support-tone:0.1.0"
		details: {
			state:  "Succeeded"
			model:  "phi-3-mini-128k-instruct"
			method: "qlora"
			output: "registry.example.com/adapters/support-tone:0.1.0"
			nodes:  "aks-ws67890-0"
		}
	}
}

"a volume output names its claim": test.#ComponentStatus & {
	definition: "../crates/kaito/v1alpha1/definitions/tuning"
	context: {name: "phi3-support", namespace: "ai"}
	parameter: {model: "phi-3-mini-128k-instruct", input: urls: ["https://example.com/a"], output: volume: claimName: "adapters"}
	observed: output: status: {
		state: "Succeeded"
		conditions: [{type: "WorkspaceSucceeded", status: "True", reason: "workspaceSucceeded", message: "workspace succeeds"}]
	}
	expect: {healthy: true, message: "Tuned: written to the volume claim adapters", details: output: "volume claim adapters"}
}

"not healthy when the job fails": test.#ComponentStatus & _tune & {
	observed: output: status: {
		state: "Failed"
		conditions: [
			{type: "JobStarted", status: "False", reason: "WorkspaceTuningJobStatusFailed", message: "tuning job failed"},
			{type: "WorkspaceSucceeded", status: "False", reason: "workspaceFailed", message: "tuning job failed"},
		]
	}
	expect: {healthy: false, message: "Tuning failed: tuning job failed"}
}

"not healthy while the job waits to start, with KAITO's reason": test.#ComponentStatus & _tune & {
	observed: output: status: {
		state: "Pending"
		conditions: [
			{type: "NodesReady", status: "True", reason: "NodesReady", message: "Enough Nodes are ready"},
			{type: "ResourceReady", status: "True", reason: "workspaceResourceStatusSuccess", message: "workspace resource is ready"},
			{type: "JobStarted", status: "False", reason: "WorkspaceTuningJobStatusPending", message: "Tuning job has not started (last reconcile error: no ready GPU nodes present for BYO node selection; scale the cluster to add a GPU node)"},
			{type: "WorkspaceSucceeded", status: "False", reason: "workspacePending", message: "workspace is initializing, tuning job has not started"},
		]
	}
	expect: {healthy: false, message: "JobStarted: Tuning job has not started (last reconcile error: no ready GPU nodes present for BYO node selection; scale the cluster to add a GPU node)"}
}
