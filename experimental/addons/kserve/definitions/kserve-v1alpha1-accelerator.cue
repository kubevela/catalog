"kserve-v1alpha1-accelerator": {
	type:        "trait"
	description: "Gives a KServe model GPUs or other accelerators: the device as a request and limit on the model's container, with the node selector and tolerations of the nodes that have them."
	annotations: "definition.oam.dev/crate-full-name": "kserve-v1alpha1-accelerator"
	labels: {
		"definition.oam.dev/crate":             "kserve"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "accelerator"
	}
	attributes: {
		crate:      "kserve"
		apiVersion: "v1alpha1"
		// The type kserve/v1alpha1/inference-service and kserve/v1alpha1/llm-inference-service declare (see
		// kserve-v1alpha1-inference-service.cue); the template refuses any other workload.
		appliesToWorkloads: ["autodetects.core.oam.dev"]
		podDisruptive: true
		// A trait's status sees only its own outputs, not the model it patches, so the model's health is on its component.
		status: {
			// The status sees the parameters as given, without the template's defaults.
			customStatus: #"""
				message: "\(*parameter.count | 1) \(*parameter.resource | "nvidia.com/gpu") per replica"
				"""#
			details: #"""
				resource: *parameter.resource | "nvidia.com/gpu"
				count:    "\(*parameter.count | 1)"
				"""#
		}
	}
}

template: {
	_devices: {(parameter.resource): parameter.count}

	errs: [
		if context.output.kind != "InferenceService" && context.output.kind != "LLMInferenceService" {
			"kserve/v1alpha1/accelerator gives devices to a kserve/v1alpha1/inference-service or kserve/v1alpha1/llm-inference-service component, and this one renders a \(context.output.kind)"
		},
	]

	// The model's container sits in a different place in each kind, so the condition stays inside patch: the
	// definition webhook refuses a top-level one reading context.
	patch: {
		if context.output.kind == "InferenceService" {
			spec: predictor: {
				model: resources: {requests: _devices, limits: _devices}
				if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
				if parameter.tolerations != _|_ {
					// +patchKey=key
					tolerations: parameter.tolerations
				}
			}
		}
		if context.output.kind == "LLMInferenceService" {
			spec: template: {
				// +patchKey=name
				containers: [{name: "main", resources: {requests: _devices, limits: _devices}}]
				if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
				if parameter.tolerations != _|_ {
					// +patchKey=key
					tolerations: parameter.tolerations
				}
			}
		}
	}

	parameter: {
		// +usage=How many devices the model gets
		// +ui:label=Count
		count: *1 | int & >=1
		// +usage=Extended resource name of the device, from the vendor's device plugin: nvidia.com/gpu, amd.com/gpu, gpu.intel.com/i915, or a MIG profile such as nvidia.com/mig-1g.10gb
		// +ui:label=Resource
		// +ui:placeholder=nvidia.com/gpu
		resource: *"nvidia.com/gpu" | =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?/[A-Za-z0-9]([-A-Za-z0-9_.]*[A-Za-z0-9])?$"
		// +usage=Run the model only on nodes with these labels, such as the accelerator's instance type
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=Taints the model's pods tolerate, such as the accelerator node pool's
		// +ui:label=Tolerations
		tolerations?: [...{
			// +usage=Taint key; leave empty with operator Exists to tolerate every taint
			key?: string
			// +usage=Equal matches the taint's value; Exists matches any value
			operator: *"Equal" | "Exists"
			// +usage=Taint value, with operator Equal
			value?: string
			// +usage=Taint effect to tolerate; leave empty for every effect
			effect?: "NoSchedule" | "PreferNoSchedule" | "NoExecute"
			// +usage=With effect NoExecute, how long the pod stays on a node after the taint appears
			// +ui:label=Toleration Seconds
			tolerationSeconds?: int
		}]
	}
}
