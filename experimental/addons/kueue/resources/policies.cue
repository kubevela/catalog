package main

// The addon's admission policies, failing closed. Each is a definition of its own, so the runner's tests evaluate the
// CEL. The messages go inside CEL strings in single quotes, so they hold none themselves.
//
//   kueue-in-use-<kind>             the marker ConfigMap can't be deleted while a ClusterQueue, ResourceFlavor,
//                                   AdmissionCheck or Topology exists: only Kueue's controller removes their finalizers
//   kueue-multikueue-credentials    a MultiKueueCluster can't read a kubeconfig from a Secret or a path, a long-lived
//                                   worker credential on the manager: only a ClusterProfile reaches a worker

// #InUse guards the marker in namespace: one policy per kind, with every object of that kind as a parameter, so it
// fails once per object found and passes when there are none. The kinds are cluster scoped: an admission policy reads
// its parameters from one namespace, and every admitted Workload belongs to a ClusterQueue.
#InUse: {
	namespace: string
	marker:    *"kueue-in-use" | string
	kinds: *[
		{kind: "ClusterQueue", plural: "clusterqueues"},
		{kind: "ResourceFlavor", plural: "resourceflavors"},
		{kind: "AdmissionCheck", plural: "admissionchecks"},
		{kind: "Topology", plural: "topologies"},
	] | [...{kind: string, plural: string}]
	let Why = "the kueue addon is still needed: only its controller removes the finalizers on Kueue objects, and the Jobs it suspended stay suspended without it. Delete the queues, flavours and admission checks first (their Applications, or kubectl delete), then disable again"
	objects: [for g in kinds for o in [{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicy"
		metadata: name: "\(marker)-\(g.plural)"
		spec: {
			failurePolicy: "Fail"
			paramKind: {apiVersion: "kueue.x-k8s.io/v1beta2", kind: g.kind}
			matchConstraints: resourceRules: [{
				apiGroups: [""]
				apiVersions: ["v1"]
				resources: ["configmaps"]
				operations: ["DELETE"]
				resourceNames: [marker]
			}]
			validations: [{expression: "false", messageExpression: "'\(g.kind) ' + params.metadata.name + ' exists: \(Why)'"}]
		}
	}, {
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicyBinding"
		metadata: name: "\(marker)-\(g.plural)"
		spec: {
			policyName: "\(marker)-\(g.plural)"
			validationActions: ["Deny"]
			paramRef: {selector: {}, parameterNotFoundAction: "Allow"}
			matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": namespace
		}
	}] {o}]
}

// #Credentials refuses a MultiKueueCluster reading a kubeconfig; one naming a ClusterProfile gets a credential from an
// access provider each time it connects. It reads every request as v1beta2, converting 0.20's v1beta1.
#Credentials: objects: [{
	apiVersion: "admissionregistration.k8s.io/v1"
	kind:       "ValidatingAdmissionPolicy"
	metadata: name: "kueue-multikueue-credentials"
	spec: {
		failurePolicy: "Fail"
		matchConstraints: {
			matchPolicy: "Equivalent"
			resourceRules: [{
				apiGroups: ["kueue.x-k8s.io"]
				apiVersions: ["v1beta2"]
				resources: ["multikueueclusters"]
				operations: ["CREATE", "UPDATE"]
			}]
		}
		validations: [{
			expression:        "!has(object.spec.clusterSource) || !has(object.spec.clusterSource.kubeConfig)"
			messageExpression: "'MultiKueueCluster ' + object.metadata.name + ' reads a kubeconfig (locationType ' + (has(object.spec.clusterSource.kubeConfig.locationType) ? object.spec.clusterSource.kubeConfig.locationType : 'Secret') + '), which keeps a long-lived worker credential on the manager: set clusterSource.clusterProfileRef to a ClusterProfile instead, or enable the kueue addon with multiKueueCredentials=any'"
		}]
	}
}, {
	apiVersion: "admissionregistration.k8s.io/v1"
	kind:       "ValidatingAdmissionPolicyBinding"
	metadata: name: "kueue-multikueue-credentials"
	spec: {
		policyName: "kueue-multikueue-credentials"
		validationActions: ["Deny"]
	}
}]
