import "vela/test"

_share: {
	definition: "../definitions/hami-v1alpha1-gpu-share"
	context: name: "serve"
}

_deployment: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	metadata: name: "serve"
	spec: template: spec: containers: [{name: "serve", image: "serve:1.4", resources: limits: {cpu: "2", memory: "8Gi"}}]
}

"a share of one GPU on the component's container": test.#TraitRender & _share & {
	workload: _deployment
	parameter: {memory: 8192, cores: 50}
	expect: {
		output: spec: template: {
			metadata?: _|_
			spec: containers: [{
				name:  "serve"
				image: "serve:1.4"
				resources: {
					limits: {
						cpu:                   "2"
						memory:                "8Gi"
						"nvidia.com/gpu":      1
						"nvidia.com/gpumem":   8192
						"nvidia.com/gpucores": 50
					} @exact()
				}
			}]
		}
		outputs: {} @exact()
	}
}

"a Job's container": test.#TraitRender & _share & {
	workload: {
		apiVersion: "batch/v1"
		kind:       "Job"
		metadata: name: "serve"
		spec: template: spec: containers: [{name: "serve", image: "trainer:1.4"}]
	}
	parameter: {gpus: 2, memory: 16384}
	expect: output: spec: template: spec: containers: [{name: "serve", resources: limits: {"nvidia.com/gpu": 2, "nvidia.com/gpumem": 16384}}]
}

"a CronJob's container, through its job template": test.#TraitRender & _share & {
	workload: {
		apiVersion: "batch/v1"
		kind:       "CronJob"
		metadata: name: "serve"
		spec: {
			schedule: "0 2 * * *"
			jobTemplate: spec: template: spec: containers: [{name: "serve", image: "trainer:1.4"}]
		}
	}
	parameter: memoryPercent: 25
	expect: output: spec: {
		template?: _|_
		jobTemplate: spec: template: spec: containers: [{name: "serve", resources: limits: {"nvidia.com/gpu": 1, "nvidia.com/gpumem-percentage": 25}}]
	}
}

"the named container, leaving the others alone": test.#TraitRender & _share & {
	workload: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: "serve"
		spec: template: spec: containers: [{name: "proxy", image: "envoy:1.30"}, {name: "model", image: "serve:1.4"}]
	}
	parameter: {container: "model", cores: 30}
	expect: output: spec: template: spec: containers: [
		{name: "proxy", resources?: _|_},
		{name: "model", resources: limits: {"nvidia.com/gpu": 1, "nvidia.com/gpucores": 30}},
	]
}

"gpus alone takes whole cards' slots, as HAMi defaults them": test.#TraitRender & _share & {
	workload: _deployment
	parameter: gpus: 1
	expect: output: spec: template: spec: containers: [{resources: limits: {
		"nvidia.com/gpu":                1
		"nvidia.com/gpumem"?:            _|_
		"nvidia.com/gpumem-percentage"?: _|_
		"nvidia.com/gpucores"?:          _|_
	}}]
}

"card types, policies and mode are pod annotations": test.#TraitRender & _share & {
	workload: _deployment
	parameter: {
		memory: 4096
		gpuTypes: ["A100", "H100"]
		excludeGpuTypes: ["T4"]
		nodePolicy: "spread"
		gpuPolicy:  "binpack"
		mode:       "mps"
	}
	expect: output: spec: template: metadata: {
		annotations: {
			"nvidia.com/use-gputype":        "A100,H100"
			"nvidia.com/nouse-gputype":      "T4"
			"hami.io/node-scheduler-policy": "spread"
			"hami.io/gpu-scheduler-policy":  "binpack"
			"nvidia.com/vgpu-mode":          "mps"
		} @exact()
	}
}

"refuses memory in MiB and as a percentage together": test.#TraitRender & _share & {
	workload: _deployment
	parameter: {memory: 4096, memoryPercent: 50}
	expect: error: =~"give memory or memoryPercent, not both"
}

"refuses a container the workload does not have": test.#TraitRender & _share & {
	workload: _deployment
	parameter: {container: "sidecar", memory: 4096}
	expect: error: =~"no container named sidecar"
}

"refuses cores over 100": test.#TraitRender & _share & {
	workload: _deployment
	parameter: cores: 150
	expect: error:    =~"cores"
}

"refuses no GPUs": test.#TraitRender & _share & {
	workload: _deployment
	parameter: gpus: 0
	expect: error:   =~"gpus"
}

// #TraitStatus needs a trait that renders outputs, so the status goes through a component carrying the trait.
_carrying: {
	definition: "fixtures/web"
	context: name: "serve"
}

"healthy, saying what it asked for": test.#ComponentStatus & _carrying & {
	traits: [{definition: "../definitions/hami-v1alpha1-gpu-share", parameter: {memory: 8192, cores: 50}}]
	expect: traits: "hami-v1alpha1-gpu-share": {
		healthy: true
		message: "1 vGPU: 8192 MiB, 50% of cores"
		details: {gpus: "1", memory: "8192 MiB", cores: "50%", container: "serve"}
	}
}

"two vGPUs at a share of each card's memory": test.#ComponentStatus & _carrying & {
	traits: [{definition: "../definitions/hami-v1alpha1-gpu-share", parameter: {gpus: 2, memoryPercent: 50}}]
	expect: traits: "hami-v1alpha1-gpu-share": {healthy: true, message: "2 vGPUs: 50% of memory", details: {gpus: "2", memory: "50%"}}
}

"a slot with HAMi's defaults": test.#ComponentStatus & _carrying & {
	traits: [{definition: "../definitions/hami-v1alpha1-gpu-share", parameter: {}}]
	expect: traits: "hami-v1alpha1-gpu-share": {healthy: true, message: "1 vGPU: HAMi's default memory and cores"}
}
