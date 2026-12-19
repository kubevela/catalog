import "strings"

"priority-class": {
	type:        "component"
	description: "A Kueue WorkloadPriorityClass, the priority a queued workload takes for queueing and preemption, apart from its pods' priority, optionally kept to the namespaces named. Cluster scoped, so only an Application in vela-system can use it."
	attributes: {
		workload: {
			definition: {
				apiVersion: "kueue.x-k8s.io/v1beta2"
				kind:       "WorkloadPriorityClass"
			}
			type: "workloadpriorityclasses.kueue.x-k8s.io"
		}
		status: customStatus: #"""
			message: "Priority \(context.output.value)"
			"""#
	}
}

template: {
	_name: [if parameter.name != _|_ {parameter.name}, context.name][0]
	_policy: "kueue-priority-class-\(_name)"
	// Every kind Kueue can queue, as the queue label's kueue/v1alpha1/queued trait puts it: on the object, or on a
	// CronJob's job template.
	_kinds: [
		{group: "batch", resources: ["jobs", "cronjobs"]},
		{group: "", resources: ["pods"]},
		{group: "apps", resources: ["deployments", "statefulsets"]},
		{group: "jobset.x-k8s.io", resources: ["jobsets"]},
		{group: "kubeflow.org", resources: ["mpijobs", "pytorchjobs", "tfjobs", "paddlejobs", "xgboostjobs", "jaxjobs"]},
		{group: "trainer.kubeflow.org", resources: ["trainjobs"]},
		{group: "ray.io", resources: ["rayjobs", "rayclusters", "rayservices"]},
		{group: "workload.codeflare.dev", resources: ["appwrappers"]},
		{group: "leaderworkerset.x-k8s.io", resources: ["leaderworkersets"]},
		{group: "disaggregatedset.x-k8s.io", resources: ["disaggregatedsets"]},
		{group: "sparkoperator.k8s.io", resources: ["sparkapplications"]},
	]
	_label: "kueue.x-k8s.io/priority-class"

	errs: [
		if parameter.namespaces != _|_ if len(parameter.namespaces) == 0 {
			"namespaces is empty, which would keep the class from every namespace: leave it out for every namespace, or name them"
		},
	]

	output: {
		apiVersion: "kueue.x-k8s.io/v1beta2"
		kind:       "WorkloadPriorityClass"
		metadata: name: _name
		value: parameter.value
		if parameter.description != _|_ {description: parameter.description}
	}

	// Kueue takes any class a workload names, so a team could name one meant for another and preempt it. With
	// namespaces, an admission policy refuses the class's label anywhere else.
	if parameter.namespaces != _|_ if len(parameter.namespaces) > 0 {
		outputs: {
			policy: {
				apiVersion: "admissionregistration.k8s.io/v1"
				kind:       "ValidatingAdmissionPolicy"
				metadata: name: _policy
				spec: {
					failurePolicy: "Fail"
					matchConstraints: resourceRules: [for k in _kinds {
						apiGroups: [k.group]
						apiVersions: ["*"]
						resources: k.resources
						operations: ["CREATE", "UPDATE"]
					}]
					matchConditions: [{
						name: "names-the-class"
						expression: "(has(object.metadata.labels) && '\(_label)' in object.metadata.labels && object.metadata.labels['\(_label)'] == '\(_name)') || (has(object.spec) && has(object.spec.jobTemplate) && has(object.spec.jobTemplate.metadata) && has(object.spec.jobTemplate.metadata.labels) && '\(_label)' in object.spec.jobTemplate.metadata.labels && object.spec.jobTemplate.metadata.labels['\(_label)'] == '\(_name)')"
					}]
					validations: [{
						expression: "false"
						message:    "priority class \(_name) is for \(strings.Join(parameter.namespaces, ", ")), not this namespace"
					}]
				}
			}
			binding: {
				apiVersion: "admissionregistration.k8s.io/v1"
				kind:       "ValidatingAdmissionPolicyBinding"
				metadata: name: _policy
				spec: {
					policyName: _policy
					validationActions: ["Deny"]
					matchResources: namespaceSelector: matchExpressions: [{key: "kubernetes.io/metadata.name", operator: "NotIn", values: parameter.namespaces}]
				}
			}
		}
	}

	parameter: {
		// +usage=Name of the class, which the kueue/v1alpha1/queued trait's priorityClass names. Classes are cluster scoped. Default: the component's name
		// +ui:label=Name
		name?: string
		// +usage=Priority: a higher value is admitted first, and may preempt lower ones where the queue allows
		// +ui:label=Value
		value: int
		// +usage=What the class is for
		// +ui:label=Description
		description?: string
		// +usage=Namespaces whose workloads may name the class. An admission policy refuses the class's label on a workload anywhere else. Default: every namespace
		// +ui:label=Namespaces
		namespaces?: [...string]
	}
}
