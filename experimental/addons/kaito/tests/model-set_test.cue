import "vela/test"

_set: {definition: "../crates/kaito/v1alpha1/definitions/model-set", context: {name: "phi4-pool", namespace: "ai"}}

"an InferenceSet of a preset model": test.#ComponentRender & _set & {
	parameter: {
		model:        "microsoft/Phi-4-mini-instruct"
		replicas:     3
		instanceType: "Standard_NC24ads_A100_v4"
		nodeSelector: apps: "phi4"
	}
	expect: output: {
		apiVersion: "kaito.sh/v1beta1"
		kind:       "InferenceSet"
		metadata: name: "phi4-pool"
		spec: {
			replicas: 3
			labelSelector: matchLabels: "kaito-model-set": "phi4-pool"
			nodeCountLimit?: _|_
			autoUpgrade?:    _|_
			template: {
				metadata: labels: "kaito-model-set": "phi4-pool"
				resource: {
					instanceType: "Standard_NC24ads_A100_v4"
					labelSelector: matchLabels: apps: "phi4"
				}
				inference: preset: name: "microsoft/Phi-4-mini-instruct"
			}
		}
	}
}

"one replica by default": test.#ComponentRender & _set & {
	parameter: model: "phi-4-mini-instruct"
	expect: output: spec: replicas: 1
}

"an InferenceSet of an image model": test.#ComponentRender & _set & {
	parameter: {image: "ghcr.io/kaito-project/aikit/llama3.2:1b", args: ["run", "--address=:5000"], replicas: 2}
	expect: output: spec: template: inference: template: spec: containers: [{
		name:  "phi4-pool"
		image: "ghcr.io/kaito-project/aikit/llama3.2:1b"
		args: ["run", "--address=:5000"]
	}]
}

"nodeCountLimit caps the GPU nodes across replicas": test.#ComponentRender & _set & {
	parameter: {model: "phi-4-mini-instruct", nodeCountLimit: 4}
	expect: output: spec: nodeCountLimit: 4
}

"autoUpgrade turns on base image upgrades, in a window": test.#ComponentRender & _set & {
	parameter: {model: "phi-4-mini-instruct", autoUpgrade: {schedule: "0 2 * * 6", duration: "4h"}}
	expect: output: spec: autoUpgrade: {
		enabled:  true
		strategy: "Surge"
		maintenanceWindow: {schedule: "0 2 * * 6", duration: "4h"}
	}
}

"autoUpgrade with no window upgrades whenever KAITO ships": test.#ComponentRender & _set & {
	parameter: {model: "phi-4-mini-instruct", autoUpgrade: strategy: "InPlace"}
	expect: output: spec: autoUpgrade: {enabled: true, strategy: "InPlace", maintenanceWindow?: _|_}
}

"refuses a window duration without a schedule": test.#ComponentRender & _set & {
	parameter: {model: "phi-4-mini-instruct", autoUpgrade: duration: "4h"}
	expect: error: =~"autoUpgrade duration needs a schedule"
}

"the model's annotations go on the template, for each replica": test.#ComponentRender & _set & {
	parameter: {model: "phi-4-mini-instruct", benchmark: false, performanceMode: "interactivity"}
	expect: output: spec: template: metadata: annotations: {
		"kaito.sh/disable-benchmark": "true"
		"kaito.sh/performance-mode":  "interactivity"
	}
}

"refuses a model given both ways": test.#ComponentRender & _set & {
	parameter: {model: "phi-4-mini-instruct", image: "ghcr.io/kaito-project/aikit/llama3.2:1b"}
	expect: error: =~"give model or image, not both"
}

"refuses a model given neither way": test.#ComponentRender & _set & {
	parameter: replicas: 2
	expect: error:       =~"give model, a KAITO preset or Hugging Face model id, or image"
}

"refuses a negative replica count": test.#ComponentRender & _set & {
	parameter: {model: "phi-4-mini-instruct", replicas: -1}
	expect: error: =~"parameter.replicas"
}

"refuses a MIG slice with a GPU count": test.#ComponentRender & _set & {
	parameter: {model: "phi-4-mini-instruct", gpuPartition: {mode: "mig", profile: "1g.10gb", count: 2}}
	expect: error: =~"gpuPartition count applies to mode accelerator"
}

"waiting before KAITO reports anything": test.#ComponentStatus & _set & {
	parameter: model: "phi-4-mini-instruct"
	expect: {healthy: false, message: "Waiting for KAITO"}
}

"not healthy with replicas still starting": test.#ComponentStatus & _set & {
	parameter: {model: "phi-4-mini-instruct", replicas: 3}
	observed: output: status: {
		replicas:      3
		readyReplicas: 2
		conditions: [{type: "InferenceSetReady", status: "False", reason: "InferenceSetNotReady", message: "2 of 3 workspaces ready"}]
	}
	expect: {healthy: false, message: "InferenceSetReady: 2 of 3 workspaces ready"}
}

"healthy once every replica serves": test.#ComponentStatus & _set & {
	parameter: {model: "phi-4-mini-instruct", replicas: 2}
	observed: output: status: {
		replicas:      2
		readyReplicas: 2
		maxModelLen:   131072
		selector:      "kaito-model-set=phi4-pool"
		conditions: [{type: "InferenceSetReady", status: "True", reason: "InferenceSetReady", message: "all ready"}]
	}
	expect: {
		healthy: true
		message: "2 of 2 replicas serving phi-4-mini-instruct"
		details: {replicas: "2", ready: "2", model: "phi-4-mini-instruct", maxModelLen: "131072", selector: "kaito-model-set=phi4-pool"}
	}
}

"not healthy while ready but short of replicas": test.#ComponentStatus & _set & {
	parameter: {model: "phi-4-mini-instruct", replicas: 3}
	observed: output: status: {
		replicas:      3
		readyReplicas: 2
		conditions: [{type: "InferenceSetReady", status: "True", reason: "InferenceSetReady", message: "ready"}]
	}
	expect: {healthy: false, message: "2 of 3 replicas serving phi-4-mini-instruct"}
}
