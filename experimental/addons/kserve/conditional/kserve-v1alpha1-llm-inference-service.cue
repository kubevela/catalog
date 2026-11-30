// +if parameter.llm
// +if-label=LLM serving
// +if-text=llm=true
"kserve-v1alpha1-llm-inference-service": {
	type:        "component"
	description: "A large language model served by KServe's LLMInferenceService on llm-d, with an OpenAI-compatible endpoint behind a Gateway API gateway and inference-aware routing. The v1alpha2 API is alpha upstream."
	annotations: "definition.oam.dev/crate-full-name": "kserve-v1alpha1-llm-inference-service"
	labels: {
		"definition.oam.dev/crate":             "kserve"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "llm-inference-service"
	}
	attributes: {
		crate:      "kserve"
		apiVersion: "v1alpha1"
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				isHealth: len([for c in _conditions if c.type == "Ready" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_parts: ["MainWorkloadReady", "WorkloadsReady", "PresetsCombined", "RouterReady", "HTTPRoutesReady", "InferencePoolReady", "SchedulerWorkloadReady"]
				_down: [for p in _parts for c in _conditions if c.type == p && c.status == "False" {c}]
				message: [
					for c in _down if c.reason != _|_ if c.message != _|_ if c.message != "" {"\(c.type): \(c.reason): \(c.message)"},
					for c in _down if c.message != _|_ if c.message != "" {"\(c.type): \(c.message)"},
					for c in _down if c.reason != _|_ {"\(c.type): \(c.reason)"},
					for c in _conditions if c.type == "Ready" && c.status == "True" {"Ready"},
					"Waiting for KServe",
				][0]
				"""#
			details: #"""
				import "strings"

				if context.output.status.url != _|_ {url: context.output.status.url}
				if context.output.status.addresses != _|_ if len(context.output.status.addresses) > 0 {
					addresses: strings.Join([for a in context.output.status.addresses if a.url != _|_ {a.url}], ", ")
				}
				model: *context.output.spec.model.name | context.output.spec.model.uri
				if context.output.status.appliedConfigs != _|_ if len(context.output.status.appliedConfigs) > 0 {
					presets: strings.Join([for p in context.output.status.appliedConfigs {p.name}], ", ")
				}
				"""#
		}
	}
}

template: {
	errs: [
		if parameter.gatewayRef != _|_ if !parameter.router.gateway {"gatewayRef needs router.gateway: leave it on, or drop gatewayRef"},
		if parameter.env != _|_ for e in parameter.env if e.value != _|_ && e.secretRef != _|_ {
			"env \(e.name) takes a value or a secretRef, not both"
		},
		if parameter.env != _|_ for e in parameter.env if e.value == _|_ && e.secretRef == _|_ {
			"env \(e.name) needs a value or a secretRef"
		},
	]

	// The main container, if anything about it is set: otherwise the presets give the whole of it.
	_main: {
		name: "main"
		if parameter.image != _|_ {image: parameter.image}
		if parameter.args != _|_ {args: parameter.args}
		if parameter.env != _|_ {
			env: [for e in parameter.env {
				name: e.name
				if e.value != _|_ {value: e.value}
				if e.secretRef != _|_ {valueFrom: secretKeyRef: {name: e.secretRef.name, key: e.secretRef.key}}
			}]
		}
		if parameter.resources != _|_ {resources: parameter.resources}
	}

	output: {
		apiVersion: "serving.kserve.io/v1alpha2"
		kind:       "LLMInferenceService"
		metadata: name: context.name
		spec: {
			model: {
				uri: parameter.model.uri
				if parameter.model.name != _|_ {name: parameter.model.name}
			}
			replicas: parameter.replicas
			if len(_main) > 1 {template: containers: [_main]}
			if parameter.presets != _|_ {baseRefs: [for p in parameter.presets {name: p}]}

			// An empty part asks KServe to make it, a ref names one of your own.
			router: {
				if parameter.router.gateway {
					gateway: {
						if parameter.gatewayRef != _|_ {refs: [{name: parameter.gatewayRef.name, namespace: parameter.gatewayRef.namespace}]}
					}
				}
				if parameter.router.route {route: {}}
				if parameter.router.scheduler {scheduler: {}}
			}
			if parameter.parallelism != _|_ {parallelism: parameter.parallelism}
			if parameter.prefill != _|_ {
				prefill: {
					replicas: parameter.prefill.replicas
					if parameter.prefill.resources != _|_ {
						template: containers: [{name: "main", resources: parameter.prefill.resources}]
					}
				}
			}
		}
	}

	#Quantities: {
		// +usage=CPU, in cores (0.5) or millicores (500m)
		// +ui:label=CPU
		cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
		// +usage=Memory, in bytes or with a suffix such as Mi or Gi
		// +ui:label=Memory
		memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
	}

	#Resources: {
		// +usage=What each pod is guaranteed
		// +ui:label=Requests
		requests?: #Quantities
		// +usage=The most each pod may use
		// +ui:label=Limits
		limits?: #Quantities
	}

	parameter: {
		// +usage=The model to serve
		// +ui:label=Model
		model: {
			// +usage=Where the model is: hf:// (a Hugging Face model), pvc:// (a claim, then the path in it), oci:// (a model image) or s3://
			// +ui:label=URI
			// +ui:placeholder=hf://Qwen/Qwen2.5-0.5B-Instruct
			uri: =~"^(hf|pvc|oci|s3)://"
			// +usage=Name the model is served under, in the OpenAI API's model field. Leave empty for the component's name
			// +ui:label=Name
			name?: string
		}
		// +usage=Replicas of the model server. Default: 1
		// +ui:label=Replicas
		replicas: *1 | int & >=1
		// +usage=Model server image, if not the preset's vLLM
		// +ui:advanced
		// +ui:label=Image
		image?: string
		// +usage=Extra arguments for the model server
		// +ui:label=Args
		args?: [...string]
		// +usage=Environment variables for the model server, such as HF_TOKEN from a Secret. A secret is given by reference, never by value
		// +ui:label=Env
		// +ui:rowKey=name
		// +ui:itemLabel=name
		env?: [...{
			// +usage=Variable name
			// +ui:label=Name
			name: string
			// +usage=Value, for a variable that is not a secret
			// +ui:label=Value
			value?: string
			// +usage=Key of a Secret in the Application's namespace to read the value from
			// +ui:label=Secret Ref
			secretRef?: {
				// +usage=Name of the Secret
				// +ui:label=Name
				name: string
				// +usage=Key in the Secret that holds the value
				// +ui:label=Key
				key: string
			}
		}]
		// +usage=CPU, memory and GPUs for the model server; the kserve/v1alpha1/accelerator trait adds GPUs
		// +ui:label=Resources
		resources?: #Resources
		// +usage=The parts of the router KServe makes for the model
		// +ui:label=Router
		router: {
			// +usage=Attach to a Gateway API gateway: the one the addon's gateway parameter names, or gatewayRef
			// +ui:label=Gateway
			gateway: *true | bool
			// +usage=Make an HTTPRoute on the gateway
			// +ui:label=Route
			route: *true | bool
			// +usage=Run llm-d's inference scheduler, which routes by prefix cache and load
			// +ui:label=Scheduler
			scheduler: *true | bool
		}
		// +usage=A Gateway API gateway of your own to attach to, instead of the addon's
		// +ui:advanced
		// +ui:label=Gateway Ref
		gatewayRef?: {
			// +usage=Name of the Gateway
			// +ui:label=Name
			name: string
			// +usage=Namespace the Gateway is in
			// +ui:label=Namespace
			namespace: string
		}
		// +usage=LLMInferenceServiceConfig presets to build on, by name, such as kserve-config-llm-template. Leave empty for KServe's defaults
		// +ui:advanced
		// +ui:label=Presets
		presets?: [...string]
		// +usage=How the model is split across GPUs and nodes
		// +ui:advanced
		// +ui:label=Parallelism
		parallelism?: {
			// +usage=Tensor parallel size: GPUs one replica's layers are split across
			// +ui:label=Tensor
			tensor?: int & >=1
			// +usage=Pipeline parallel size: nodes one replica's layers are split across
			// +ui:label=Pipeline
			pipeline?: int & >=1
			// +usage=Data parallel size: copies of the model in one replica
			// +ui:label=Data
			data?: int & >=1
			// +usage=Data parallel copies on each node
			// +ui:label=Data Local
			dataLocal?: int & >=1
		}
		// +usage=Run prefill on pods of its own, apart from decode (disaggregated serving)
		// +ui:advanced
		// +ui:label=Prefill
		prefill?: {
			// +usage=Prefill replicas
			// +ui:label=Replicas
			replicas: *1 | int & >=1
			// +usage=CPU, memory and GPUs for each prefill pod
			// +ui:label=Resources
			resources?: #Resources
		}
	}
}
