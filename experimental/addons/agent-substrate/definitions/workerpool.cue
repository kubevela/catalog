// A Substrate WorkerPool (ate.dev/v1, checked against the substrate 1.0.0 CRD and
// controller): a Deployment of worker pods in this namespace that run sandboxed actors.
// A pool runs one sandbox class. Agents of a namespace can only use a pool in that
// namespace, so every namespace with agents needs one.
"workerpool": {
	type:        "component"
	description: "A Substrate WorkerPool: worker pods in this namespace that run sandboxed actors."
	labels: "definition.oam.dev/provides": "sandbox-workers"
	attributes: {
		// Autodetect: the CRD comes from a chart installed after the definitions, and
		// a fixed workload type is rejected at admission until the CRD exists.
		workload: type: "autodetects.core.oam.dev"
		// The status has no observedGeneration. Healthy once the sandbox class resolved
		// to a SandboxConfig and the wanted number of workers is ready.
		status: {
			healthPolicy: #"""
				_want:    *context.output.spec.replicas | 0
				_ready:   *context.output.status.readyReplicas | 0
				_classes: *context.output.status.sandboxClasses | []
				_resolved: [for c in _classes if c.conditions != _|_ for cond in c.conditions if cond.type == "Resolved" && cond.status == "True" {c.name}]
				isHealth: len(_classes) > 0 && len(_resolved) == len(_classes) && _ready >= _want
				"""#
			customStatus: #"""
				_want:    *context.output.spec.replicas | 0
				_ready:   *context.output.status.readyReplicas | 0
				_classes: *context.output.status.sandboxClasses | []
				_problems: [for c in _classes if c.conditions != _|_ for cond in c.conditions if cond.type == "Resolved" && cond.status != "True" {[if cond.reason != _|_ {"sandbox class \(c.name) is not resolved: \(cond.reason)"}, "sandbox class \(c.name) is not resolved"][0]}]
				message: [for p in _problems {p}, "\(_ready)/\(_want) workers ready"][0]
				"""#
		}
	}
}

template: {
	_image:   *parameter.workerImage | "ghcr.io/kagent-dev/substrate/ateworker-\(parameter.sandboxClass):v1.0.0"
	_other:   [if parameter.sandboxClass == "gvisor" {"microvm"}, "gvisor"][0]
	_podKeys: [for k, _ in *parameter.podLabels | {} {k}] + [for k, _ in *parameter.podAnnotations | {} {k}]
	_fail:    {}
	_checks: [
		if len(context.name) > 63 {_fail["a WorkerPool name is at most 63 characters (worker pods carry it as a label value)"]},
		if _image =~ "ateworker-\(_other)" {_fail["workerImage is an ateworker-\(_other) image, but sandboxClass is \(parameter.sandboxClass)"]},
		for k in _podKeys if k =~ "^(.*\\.)?ate\\.dev/" {_fail["pod label and annotation keys in ate.dev are reserved for Substrate"]},
		for k in _podKeys if k !~ "^([a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*/)?[A-Za-z0-9]([-A-Za-z0-9_.]{0,61}[A-Za-z0-9])?$" {_fail["pod label and annotation key \(k) is not a Kubernetes qualified name: an optional DNS subdomain prefix and /, then at most 63 alphanumerics, '-', '_' or '.'"]},
		if parameter.tolerations != _|_ if len(parameter.tolerations) > 16 {_fail["a WorkerPool takes at most 16 tolerations"]},
	]

	_template: {
		if parameter.podLabels != _|_ {labels: parameter.podLabels}
		if parameter.podAnnotations != _|_ {annotations: parameter.podAnnotations}
		if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
		if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
		if parameter.priorityClassName != _|_ {priorityClassName: parameter.priorityClassName}
		if parameter.nodeAffinity != _|_ {nodeAffinity: parameter.nodeAffinity}
		if parameter.resources != _|_ {resources: parameter.resources}
		if parameter.serviceAccount != _|_ {serviceAccountName: parameter.serviceAccount}
	}

	output: {
		apiVersion: "ate.dev/v1"
		kind:       "WorkerPool"
		metadata: {
			name: context.name
			if len(_checks) > 0 {annotations: _checks[0]}
		}
		spec: {
			replicas:    parameter.replicas
			workerImage: _image
			sandboxClasses: [{
				name: parameter.sandboxClass
				if parameter.sandboxConfig != _|_ {configRef: name: parameter.sandboxConfig}
			}]
			if len(_template) > 0 {template: _template}
		}
	}

	#Quantities: [string]: string | number

	parameter: close({
		// +usage=Number of worker pods.
		replicas: *1 | int & >=0
		// +usage=Sandbox runtime family: gvisor, or microvm (needs KVM-capable nodes and a microvm SandboxConfig). Cannot change after creation.
		sandboxClass: *"gvisor" | "microvm"
		// +usage=Cluster SandboxConfig to use. Omitted: the newest SandboxConfig of the class annotated sandboxconfig.ate.dev/is-class-default.
		sandboxConfig?: string & !=""
		// +usage=Worker image. Defaults to ghcr.io/kagent-dev/substrate/ateworker-<sandboxClass>:v1.0.0, the Substrate version this addon installs by default. Set it for a mirror, or when chartVersion is changed.
		workerImage?: string & !=""
		// +usage=Labels on the worker Deployment and pods, not on the WorkerPool. Keys in ate.dev are reserved.
		podLabels?: [string]: string & =~"^(([A-Za-z0-9][-A-Za-z0-9_.]{0,61})?[A-Za-z0-9])?$"
		// +usage=Annotations on the worker Deployment and pods. Keys in ate.dev are reserved.
		podAnnotations?: [string]: string
		// +usage=CPU and memory for each worker pod.
		resources?: close({
			requests?: #Quantities
			limits?:   #Quantities
		})
		// +usage=Node labels the worker pods need.
		nodeSelector?: [string]: string
		// +usage=Taints the worker pods tolerate (at most 16).
		tolerations?: [...close({
			key?:               string
			operator?:          "Exists" | "Equal"
			value?:             string
			effect?:            "NoSchedule" | "PreferNoSchedule" | "NoExecute"
			tolerationSeconds?: int
		})]
		// +usage=A Kubernetes NodeAffinity, passed through to the worker pods.
		nodeAffinity?: {...}
		// +usage=PriorityClass of the worker pods.
		priorityClassName?: string & !=""
		// +usage=Existing ServiceAccount in this namespace for the worker pods. Omitted: Substrate creates and uses ateworker.
		serviceAccount?: string & !=""
	})
}
