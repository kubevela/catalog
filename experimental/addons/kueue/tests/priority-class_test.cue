import "vela/test"

_class: {
	definition: "../crates/kueue/v1alpha1/definitions/priority-class"
	context: {name: "high", namespace: "platform"}
}

"a WorkloadPriorityClass named for the component": test.#ComponentRender & _class & {
	parameter: {value: 1000, description: "Interactive inference, ahead of training"}
	expect: {
		output: {
			apiVersion: "kueue.x-k8s.io/v1beta2"
			kind:       "WorkloadPriorityClass"
			metadata: name: "high"
			value:       1000
			description: "Interactive inference, ahead of training"
		}
		outputs: {} @exact()
	}
}

"name sets the class's, and the description is optional": test.#ComponentRender & _class & {
	parameter: {name: "batch-low", value: -10}
	expect: output: {metadata: name: "batch-low", value: -10, description?: _|_}
}

"refuses a class with no value": test.#ComponentRender & _class & {
	parameter: {}
	expect: error: =~"value"
}

"healthy once created, saying its value": test.#ComponentStatus & _class & {
	parameter: value: 1000
	expect: {healthy: true, message: "Priority 1000"}
}

"namespaces keeps the class to them, with an admission policy refusing its label elsewhere": test.#ComponentRender & _class & {
	parameter: {value: 1000, namespaces: ["team-a", "team-b"]}
	expect: outputs: {
		policy: {
			apiVersion: "admissionregistration.k8s.io/v1"
			kind:       "ValidatingAdmissionPolicy"
			metadata: name: "kueue-priority-class-high"
			spec: {
				failurePolicy: "Fail"
				matchConstraints: resourceRules: [
					{apiGroups: ["batch"], apiVersions: ["*"], resources: ["jobs", "cronjobs"], operations: ["CREATE", "UPDATE"]},
					{apiGroups: [""], resources: ["pods"]},
					{apiGroups: ["apps"], resources: ["deployments", "statefulsets"]},
					{apiGroups: ["jobset.x-k8s.io"], resources: ["jobsets"]},
					{apiGroups: ["kubeflow.org"], resources: ["mpijobs", "pytorchjobs", "tfjobs", "paddlejobs", "xgboostjobs", "jaxjobs"]},
					{apiGroups: ["trainer.kubeflow.org"], resources: ["trainjobs"]},
					{apiGroups: ["ray.io"], resources: ["rayjobs", "rayclusters", "rayservices"]},
					{apiGroups: ["workload.codeflare.dev"], resources: ["appwrappers"]},
					{apiGroups: ["leaderworkerset.x-k8s.io"], resources: ["leaderworkersets"]},
					{apiGroups: ["disaggregatedset.x-k8s.io"], resources: ["disaggregatedsets"]},
					{apiGroups: ["sparkoperator.k8s.io"], resources: ["sparkapplications"]},
				] @exact()
				matchConditions: [{name: "names-the-class", expression: =~"object.metadata.labels\\['kueue.x-k8s.io/priority-class'\\] == 'high'" & =~"object.spec.jobTemplate.metadata.labels\\['kueue.x-k8s.io/priority-class'\\] == 'high'"}]
				validations: [{expression: "false", message: "priority class high is for team-a, team-b, not this namespace"}] @exact()
			}
		}
		binding: {
			kind: "ValidatingAdmissionPolicyBinding"
			metadata: name: "kueue-priority-class-high"
			spec: {
				policyName: "kueue-priority-class-high"
				validationActions: ["Deny"]
				matchResources: namespaceSelector: matchExpressions: [{key: "kubernetes.io/metadata.name", operator: "NotIn", values: ["team-a", "team-b"]}] @exact()
			}
		}
	} @exact()
}

"the policy follows the class's name": test.#ComponentRender & _class & {
	parameter: {name: "urgent", value: 1000, namespaces: ["team-a"]}
	expect: outputs: policy: {
		metadata: name: "kueue-priority-class-urgent"
		spec: matchConditions: [{expression: =~"== 'urgent'"}]
	}
}

"refuses an empty namespaces list, which would keep the class from everyone": test.#ComponentRender & _class & {
	parameter: {value: 1000, namespaces: []}
	expect: error: =~"namespaces is empty, which would keep the class from every namespace"
}
