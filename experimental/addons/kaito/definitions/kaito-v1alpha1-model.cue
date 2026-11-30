"kaito-v1alpha1-model": {
	type:        "component"
	description: "A model served by KAITO behind an OpenAI-compatible API: a KAITO preset or a Hugging Face model id on GPU nodes, or a model server's container image."
	annotations: "definition.oam.dev/crate-full-name": "kaito-v1alpha1-model"
	labels: {
		"definition.oam.dev/crate":             "kaito"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "model"
	}
	attributes: {
		crate:      "kaito"
		apiVersion: "v1alpha1"
		// Not workspaces.kaito.sh: the CLI applies an addon's definitions before its chart installs KAITO's CRDs, and the
		// definition webhook refuses a workload type it can't resolve.
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				isHealth: len([for c in _conditions if c.type == "WorkspaceSucceeded" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				// KAITO's own order of what blocks what: nodes, then the model, then serving it.
				_order: ["ResourceReady", "NodeClaimReady", "NodesReady", "ModelConfigReady", "ModelMirrorReady", "InferenceReady", "BenchmarkCompleted", "WorkspaceSucceeded"]
				_down: [for t in _order for c in _conditions if c.type == t && c.status == "False" {c}]
				_ns: [if context.output.metadata.namespace != _|_ {context.output.metadata.namespace}, ""][0]
				_model: [
					if context.output.inference.preset != _|_ {context.output.inference.preset.name},
					if context.output.inference.template != _|_ {context.output.inference.template.spec.containers[0].image},
					"the model",
				][0]
				message: [
					for c in _conditions if c.type == "WorkspaceSucceeded" && c.status == "True" {
						"Serving \(_model) at http://\(context.name).\(_ns).svc/v1"
					},
					for c in _down {[if c.message != _|_ if c.message != "" {"\(c.type): \(c.message)"}, "\(c.type): \(c.reason)"][0]},
					"Waiting for KAITO",
				][0]
				"""#
			details: #"""
				import "strings"

				// The Service KAITO makes for the model, named after it.
				endpoint: "http://\(context.name).\([if context.output.metadata.namespace != _|_ {context.output.metadata.namespace}, ""][0]).svc/v1"
				if context.output.status.state != _|_ {state: context.output.status.state}
				model: [
					if context.output.inference.preset != _|_ {context.output.inference.preset.name},
					if context.output.inference.template != _|_ {context.output.inference.template.spec.containers[0].image},
					"",
				][0]
				if context.output.resource.instanceType != _|_ {instanceType: context.output.resource.instanceType}
				if context.output.status.workerNodes != _|_ {nodes: strings.Join(context.output.status.workerNodes, ", ")}
				if context.output.status.maxModelLen != _|_ {maxModelLen: "\(context.output.status.maxModelLen)"}
				if context.output.status.performance.metrics.peakTokensPerMinute != _|_ {
					throughput: "\(context.output.status.performance.metrics.peakTokensPerMinute.value) \(*context.output.status.performance.metrics.peakTokensPerMinute.unit | "tokens/min")"
				}
				"""#
		}
	}
}

template: {
	_preset: parameter.model != _|_
	_image:  parameter.image != _|_

	errs: [
		if !_preset && !_image {"give model, a KAITO preset or Hugging Face model id, or image, a model server's container image"},
		if _preset && _image {"give model or image, not both"},
		if len(context.name) > 52 {"KAITO limits a Workspace name to 52 characters: \(context.name) has \(len(context.name))"},
		if parameter.gpuPartition != _|_ if parameter.gpuPartition.mode == "mig" if parameter.gpuPartition.count != _|_ {
			"gpuPartition count applies to mode accelerator: a MIG slice is one slice of one GPU"
		},
		if parameter.gpuPartition != _|_ if parameter.gpuPartition.mode == "mig" if parameter.gpuPartition.profile == _|_ {
			"gpuPartition mode mig needs a profile, such as 1g.10gb"
		},
		if parameter.gpuPartition != _|_ if parameter.gpuPartition.mode == "accelerator" if parameter.gpuPartition.profile != _|_ {
			"gpuPartition profile applies to mode mig"
		},
		if parameter.gpuPartition != _|_ if parameter.gpuPartition.mode == "accelerator" if parameter.gpuPartition.count == _|_ {
			"gpuPartition mode accelerator needs a count of whole GPUs"
		},
		if _image for k in ["accessSecret", "privateImage", "performanceMode"] if parameter[k] != _|_ {
			"\(k) applies to a model given by model, not by image"
		},
		if _image if parameter.runtime != "vllm" {"runtime applies to a model given by model, not by image"},
		if _preset for k in ["args", "env", "resources", "gpus"] if parameter[k] != _|_ {
			"\(k) applies to a model given by image, not by model"
		},
	]

	_annotations: [
		if _preset if parameter.runtime != "vllm" {{k: "kaito.sh/runtime", v: parameter.runtime}},
		if parameter.performanceMode != _|_ {{k: "kaito.sh/performance-mode", v: parameter.performanceMode}},
		if parameter.speculativeDecoding != _|_ {{k: "kaito.sh/enable-speculative-decoding", v: "\(parameter.speculativeDecoding)"}},
		if _preset if !parameter.benchmark {{k: "kaito.sh/disable-benchmark", v: "true"}},
		if parameter.capacityType != _|_ {{k: "kaito.sh/capacity-type", v: parameter.capacityType}},
		if parameter.nodeClass != _|_ {{k: "kaito.sh/node-class-name", v: parameter.nodeClass}},
	]

	output: {
		apiVersion: "kaito.sh/v1beta1"
		kind:       "Workspace"
		metadata: {
			name: context.name
			if len(_annotations) > 0 {annotations: {for a in _annotations {"\(a.k)": a.v}}}
		}
		resource: {
			if parameter.instanceType != _|_ {instanceType: parameter.instanceType}
			if parameter.nodeSelector != _|_ {labelSelector: matchLabels: parameter.nodeSelector}
			if parameter.gpuPartition != _|_ {partition: parameter.gpuPartition}
		}
		inference: {
			if _preset {
				preset: {
					name: parameter.model
					if parameter.privateImage != _|_ {accessMode: "private"}
					if parameter.accessSecret != _|_ || parameter.privateImage != _|_ {
						presetOptions: {
							if parameter.accessSecret != _|_ {modelAccessSecret: parameter.accessSecret}
							if parameter.privateImage != _|_ {
								image: parameter.privateImage.image
								if parameter.privateImage.pullSecrets != _|_ {imagePullSecrets: parameter.privateImage.pullSecrets}
							}
						}
					}
				}
			}
			if _image {
				template: spec: containers: [{
					name:  context.name
					image: parameter.image
					if parameter.args != _|_ {args: parameter.args}
					if parameter.env != _|_ {env: parameter.env}
					if parameter.resources != _|_ || parameter.gpus != _|_ {
						resources: {
							if parameter.resources.requests != _|_ {requests: parameter.resources.requests}
							if parameter.resources.limits != _|_ || parameter.gpus != _|_ {
								limits: {
									if parameter.resources.limits != _|_ {parameter.resources.limits}
									if parameter.gpus != _|_ {"nvidia.com/gpu": parameter.gpus}
								}
							}
						}
					}

					// KAITO's Service sends the model's traffic to port 5000.
					ports: [{containerPort: 5000, name: "http", protocol: "TCP"}]
				}]
			}
			if parameter.config != _|_ {config: parameter.config}
		}
	}

	#Quantities: {
		// +usage=CPU, in cores (0.5) or millicores (500m)
		// +ui:label=CPU
		// +ui:placeholder=2
		cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
		// +usage=Memory, in bytes or with a suffix such as Mi or Gi
		// +ui:label=Memory
		// +ui:placeholder=4Gi
		memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
	}

	parameter: {
		// +usage=The model to serve: a KAITO preset such as phi-4-mini-instruct, or a Hugging Face model id that vLLM supports. Give this or image
		// +ui:label=Model
		// +ui:placeholder=microsoft/Phi-4-mini-instruct
		// +immutable
		model?: string
		// +usage=Machine size of the GPU nodes, such as Standard_NC24ads_A100_v4. Needed when KAITO provisions the nodes; with your own nodes, it narrows them to that node.kubernetes.io/instance-type
		// +ui:label=Instance Type
		// +ui:placeholder=Standard_NC24ads_A100_v4
		// +immutable
		instanceType?: string
		// +usage=Labels of the nodes to serve the model on. With your own GPU nodes and no labels, KAITO picks nodes by their GPUs
		// +ui:label=Node Selector
		// +immutable
		nodeSelector?: [string]: string
		// +usage=Secret holding a Hugging Face token under the key HF_TOKEN, for a gated model
		// +ui:label=Access Secret
		// +immutable
		accessSecret?: string

		// +usage=Container image of a model server listening on port 5000 with an OpenAI-compatible API, such as an AIKit model, instead of a preset. Runs on CPU unless it asks for GPUs
		// +ui:advanced
		// +ui:section=Image
		// +ui:label=Image
		// +ui:placeholder=ghcr.io/kaito-project/aikit/llama3.2:1b
		image?: string
		// +usage=Arguments for the image's container, such as run and --address=:5000 for AIKit
		// +ui:advanced
		// +ui:section=Image
		// +ui:label=Args
		args?: [...string]
		// +usage=Environment variables for the image's container
		// +ui:advanced
		// +ui:section=Image
		// +ui:label=Env
		// +ui:rowKey=name
		// +ui:itemLabel=name
		env?: [...{
			// +usage=Variable name
			name: string
			// +usage=Its value
			value: string
		}]
		// +usage=CPU and memory for the image's container. Check the model's memory needs: a 1B to 3B model takes 2Gi to 4Gi
		// +ui:advanced
		// +ui:section=Image
		// +ui:label=Resources
		resources?: {
			// +usage=What the container is guaranteed
			// +ui:label=Requests
			requests?: #Quantities
			// +usage=The most the container may use
			// +ui:label=Limits
			limits?: #Quantities
		}
		// +usage=NVIDIA GPUs the image's container needs, for an image built for GPUs
		// +ui:advanced
		// +ui:section=Image
		// +ui:label=GPUs
		gpus?: int & >=1

		// +usage=Split a GPU or take several: mig for one MIG slice of a GPU, accelerator for a number of whole GPUs. Needs your own GPU nodes, and the enableMIG or enableAccelerator feature gate
		// +ui:advanced
		// +ui:label=GPU Partition
		// +immutable
		gpuPartition?: {
			// +usage=mig for one MIG slice, accelerator for whole GPUs
			// +ui:label=Mode
			mode: "mig" | "accelerator"
			// +usage=MIG profile of the slice, with mode mig
			// +ui:label=Profile
			// +ui:placeholder=1g.10gb
			profile?: string
			// +usage=Whole GPUs, with mode accelerator
			// +ui:label=Count
			count?: int & >=1
		}
		// +usage=Pull the preset's image from your own registry instead of KAITO's
		// +ui:advanced
		// +ui:label=Private Image
		// +immutable
		privateImage?: {
			// +usage=The preset's image in your registry
			// +ui:label=Image
			// +ui:placeholder=registry.example.com/kaito/phi-4-mini-instruct:0.2.0
			image: string
			// +usage=Secrets holding the credentials to pull it
			// +ui:label=Pull Secrets
			pullSecrets?: [...string]
		}
		// +usage=ConfigMap with vLLM settings for the model, under the key inference_config.yaml
		// +ui:advanced
		// +ui:label=Config
		config?: string
		// +usage=Runtime that serves a preset: vllm, or transformers for Hugging Face Transformers
		// +ui:advanced
		// +ui:label=Runtime
		runtime: *"vllm" | "transformers"
		// +usage=How vLLM trades latency against throughput: interactivity, throughput, or balanced between the two. Default: balanced
		// +ui:advanced
		// +ui:label=Performance Mode
		performanceMode?: "balanced" | "interactivity" | "throughput"
		// +usage=Turn on the preset's speculative decoding, where it has one
		// +ui:advanced
		// +ui:label=Speculative Decoding
		speculativeDecoding?: bool
		// +usage=Run KAITO's benchmark when a preset starts, and report its throughput. The model is healthy once it finishes; set false to be healthy as soon as it serves
		// +ui:advanced
		// +ui:label=Benchmark
		benchmark: *true | bool
		// +usage=With Karpenter, on-demand or spot capacity for the GPU nodes. Default: on-demand
		// +ui:advanced
		// +ui:label=Capacity Type
		// +immutable
		capacityType?: "on-demand" | "spot"
		// +usage=With Karpenter, which of the addon's node classes the GPU nodes use, such as image-family-azure-linux on Azure
		// +ui:advanced
		// +ui:label=Node Class
		nodeClass?: string
	}
}
