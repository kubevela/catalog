import (
	"list"
	"strings"
)

"hami-v1alpha1-gpu-share": {
	type:        "trait"
	description: "Gives a container a share of NVIDIA GPUs through HAMi: a number of vGPUs, each with a slice of a card's memory and compute."
	annotations: "definition.oam.dev/crate-full-name": "hami-v1alpha1-gpu-share"
	labels: {
		"definition.oam.dev/crate":             "hami"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "gpu-share"
	}
	attributes: {
		crate:      "hami"
		apiVersion: "v1alpha1"
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "jobs.batch", "cronjobs.batch"]
		podDisruptive: true
		status: {
			customStatus: #"""
				_n: *parameter.gpus | 1
				_memory: [
					if parameter.memory != _|_ {"\(parameter.memory) MiB"},
					if parameter.memoryPercent != _|_ {"\(parameter.memoryPercent)% of memory"},
					"",
				][0]
				_cores: [if parameter.cores != _|_ {"\(parameter.cores)% of cores"}, ""][0]
				_what: [
					if _memory != "" if _cores != "" {"\(_memory), \(_cores)"},
					if _memory != "" {_memory},
					if _cores != "" {_cores},
					"HAMi's default memory and cores",
				][0]
				message: "\(_n) vGPU\([if _n > 1 {"s"}, ""][0]): \(_what)"
				"""#
			details: #"""
				gpus: "\(*parameter.gpus | 1)"
				if parameter.memory != _|_ {memory: "\(parameter.memory) MiB"}
				if parameter.memoryPercent != _|_ {memory: "\(parameter.memoryPercent)%"}
				if parameter.cores != _|_ {cores: "\(parameter.cores)%"}
				container: *parameter.container | context.name
				"""#
		}
	}
}

template: {
	_cronJob: context.output.spec.jobTemplate != _|_
	_pod: [if _cronJob {context.output.spec.jobTemplate.spec.template}, context.output.spec.template][0]
	// A concrete name, not a default: the patch matches containers by it before defaults are chosen.
	_name: [if parameter.container != _|_ {parameter.container}, context.name][0]
	_names: [for c in _pod.spec.containers {c.name}]

	errs: [
		if parameter.memory != _|_ if parameter.memoryPercent != _|_ {"give memory or memoryPercent, not both"},
		if !list.Contains(_names, _name) {"the workload has no container named \(_name): it has \(strings.Join(_names, ", "))"},
	]

	_limits: {
		"nvidia.com/gpu": parameter.gpus
		if parameter.memory != _|_ {"nvidia.com/gpumem": parameter.memory}
		if parameter.memoryPercent != _|_ {"nvidia.com/gpumem-percentage": parameter.memoryPercent}
		if parameter.cores != _|_ {"nvidia.com/gpucores": parameter.cores}
	}
	_annotations: {
		if parameter.gpuTypes != _|_ {"nvidia.com/use-gputype": strings.Join(parameter.gpuTypes, ",")}
		if parameter.excludeGpuTypes != _|_ {"nvidia.com/nouse-gputype": strings.Join(parameter.excludeGpuTypes, ",")}
		if parameter.nodePolicy != _|_ {"hami.io/node-scheduler-policy": parameter.nodePolicy}
		if parameter.gpuPolicy != _|_ {"hami.io/gpu-scheduler-policy": parameter.gpuPolicy}
		if parameter.mode != _|_ {"nvidia.com/vgpu-mode": parameter.mode}
	}
	patch: {
		if _cronJob {
			spec: jobTemplate: spec: template: {
				if len(_annotations) > 0 {metadata: annotations: _annotations}
				spec: {
					// +patchKey=name
					containers: [{name: _name, resources: limits: _limits}]
				}
			}
		}
		if !_cronJob {
			spec: template: {
				if len(_annotations) > 0 {metadata: annotations: _annotations}
				spec: {
					// +patchKey=name
					containers: [{name: _name, resources: limits: _limits}]
				}
			}
		}
	}

	parameter: {
		// +usage=vGPUs the container gets, each on a different card
		// +ui:label=GPUs
		gpus: *1 | int & >=1
		// +usage=MiB of each card's memory the container gets. Default: HAMi's defaultMemory, the whole card unless the addon sets less
		// +ui:label=Memory (MiB)
		memory?: int & >=1
		// +usage=Percent of each card's memory the container gets, instead of memory in MiB
		// +ui:label=Memory (%)
		// +ui:advanced
		memoryPercent?: int & >=1 & <=100
		// +usage=Percent of each card's compute the container gets. Default: HAMi's defaultCores, unlimited unless the addon sets one
		// +ui:label=Cores (%)
		cores?: int & >=1 & <=100
		// +usage=Container to give the GPUs to. Default: the one named after the component
		// +ui:label=Container
		// +ui:advanced
		container?: string
		// +usage=Card models the container may run on, such as A100; a card matches when its model contains one
		// +ui:label=GPU Types
		// +ui:advanced
		gpuTypes?: [...string]
		// +usage=Card models the container must not run on
		// +ui:label=Exclude GPU Types
		// +ui:advanced
		excludeGpuTypes?: [...string]
		// +usage=How this pod's node is chosen, instead of the addon's nodePolicy: binpack or spread
		// +ui:label=Node Policy
		// +ui:advanced
		nodePolicy?: "binpack" | "spread"
		// +usage=How this pod's cards are chosen, instead of the addon's gpuPolicy: binpack, spread or topology-aware
		// +ui:label=GPU Policy
		// +ui:advanced
		gpuPolicy?: "binpack" | "spread" | "topology-aware"
		// +usage=How the card is shared: hami-core (HAMi's own limits), mps or mig, where the node supports it
		// +ui:label=Mode
		// +ui:advanced
		mode?: "hami-core" | "mps" | "mig"
	}
}
