package main

// An addon with no chart: an operator from objects of its own, its CRDs from the shared CRDs Job, a guard that refuses
// an operator someone else installed, ahead of everything on every install, and a check after the deploy.
_crdJob: #CRDJob & {
	name: "gadget"
	urls: ["https://gadgets.example.com/releases/v2.0.0/crds.yaml"]
}

_migrate: {
	chartless: true
	install: {name: "gadget", namespace: "gadget-system", on: parameter.installOperator}
	topology: "deploy-gadget"
	access: []
	if parameter.guard {
		guard: {
			access: [{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["gadget-operator"], verbs: ["get"]}]
			context: operator: "gadget-operator"
		}
	}
	if parameter.verify {
		verify: access: [{apiGroups: [""], resources: ["nodes"], verbs: ["list"]}]
	}
}

_operator: {
	name: "gadget-operator"
	type: "k8s-objects"
	dependsOn: [_crdJob.job.name]
	properties: objects: [{
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: {name: "gadget-operator", namespace: "gadget-system"}
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			if parameter.installOperator for c in _crdJob.components {c},
			if parameter.installOperator {_operator},
			for c in _migrate.components {c},
		]
		policies: [{
			type: "topology"
			name: "deploy-gadget"
			properties: clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
		}, {
			type: "override"
			name: "gadget-components"
			properties: selector: [if parameter.installOperator for c in _crdJob.components {c.name}, if parameter.installOperator {_operator.name}]
		}, if parameter.installOperator for p in _crdJob.policies {p}, for p in _migrate.policies {p}]
		workflow: steps: [for s in _migrate.guardSteps {s}, {
			name: "deploy"
			type: "deploy"
			properties: policies: ["deploy-gadget", "gadget-components"]
		}, for s in _migrate.verifySteps {s}]
	}
}
