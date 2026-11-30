"kserve-v1alpha1-autoscaling": {
	type:        "trait"
	description: "Scales a KServe model between a minimum and a maximum number of replicas on a metric: cpu or memory in Standard mode, concurrency or requests per second, and down to zero, in Knative mode."
	annotations: "definition.oam.dev/crate-full-name": "kserve-v1alpha1-autoscaling"
	labels: {
		"definition.oam.dev/crate":             "kserve"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "autoscaling"
	}
	attributes: {
		crate:      "kserve"
		apiVersion: "v1alpha1"
		// The type kserve/v1alpha1/inference-service declares (see kserve-v1alpha1-inference-service.cue); the template
		// refuses any other workload.
		appliesToWorkloads: ["autodetects.core.oam.dev"]
		podDisruptive: false
		// A trait's status sees only its own outputs, not the model it scales, so the replicas running are on its component.
		status: {
			customStatus: #"""
				// The status sees the parameters as given, without the template's defaults.
				_min: *parameter.minReplicas | 1
				_metric: *parameter.metric | "cpu"
				_target: [if parameter.target != _|_ {", target \(parameter.target)"}, ""][0]
				message: "Scales between \(_min) and \(parameter.maxReplicas) replicas on \(_metric)\(_target)"
				"""#
			details: #"""
				minReplicas: "\(*parameter.minReplicas | 1)"
				maxReplicas: "\(parameter.maxReplicas)"
				metric:      *parameter.metric | "cpu"
				if parameter.target != _|_ {target: "\(parameter.target)"}
				"""#
		}
	}
}

template: {
	errs: [
		if context.output.kind != "InferenceService" {
			"kserve/v1alpha1/autoscaling scales a kserve/v1alpha1/inference-service component, and this one renders a \(context.output.kind)"
		},
		if parameter.minReplicas > parameter.maxReplicas {
			"minReplicas \(parameter.minReplicas) is more than maxReplicas \(parameter.maxReplicas)"
		},
	]

	// retainKeys replaces the component's own replicas with these bounds, rather than unifying with them.
	patch: spec: predictor: {
		// +patchStrategy=retainKeys
		minReplicas: parameter.minReplicas
		// +patchStrategy=retainKeys
		maxReplicas: parameter.maxReplicas
		// +patchStrategy=retainKeys
		scaleMetric: parameter.metric
		if parameter.target != _|_ {
			// +patchStrategy=retainKeys
			scaleTarget: parameter.target
		}
	}

	parameter: {
		// +usage=Fewest replicas. 0 scales the model to zero when idle, in Knative mode only: Standard mode keeps at least 1. Default: 1
		// +ui:label=Min Replicas
		minReplicas: *1 | int & >=0
		// +usage=Most replicas
		// +ui:label=Max Replicas
		maxReplicas: int & >=1
		// +usage=What to scale on. Standard mode scales on cpu or memory, with a HorizontalPodAutoscaler; Knative mode on concurrency or rps (requests per second). KServe reports a metric its mode cannot use in the model's status
		// +ui:label=Metric
		metric: *"cpu" | "memory" | "concurrency" | "rps"
		// +usage=Target per replica: percent utilisation for cpu and memory, in-flight requests for concurrency, requests per second for rps. Leave empty for KServe's default
		// +ui:label=Target
		target?: int & >=1
	}
}
