import "vela/test"

// No earlier version of the addon exists, so no migrations: guards ahead of the deploy and a check after it, on
// every install.

"ships the four checks and nothing that changes the cluster": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "kueue-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "kueue-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "kueue"}
			data: {
				"existing-install": =~"phase: guard"
				"stored-versions":  =~"phase: guard"
				"cluster-profiles": =~"phase: guard"
				"kueue-ready":      =~"phase: verify"
			} @exact()
		}]
		application: spec: components: [{name: =~"^migrate-"}] @contains() @not()
	}
}

_crds: ["admissionchecks.kueue.x-k8s.io", "clusterqueues.kueue.x-k8s.io", "cohorts.kueue.x-k8s.io", "localqueues.kueue.x-k8s.io", "multikueueclusters.kueue.x-k8s.io", "multikueueconfigs.kueue.x-k8s.io", "provisioningrequestconfigs.kueue.x-k8s.io", "resourceflavors.kueue.x-k8s.io", "topologies.kueue.x-k8s.io", "workloadpriorityclasses.kueue.x-k8s.io", "workloads.kueue.x-k8s.io"]

"the guards may list Deployments and get Kueue's CRDs and the ClusterProfile CRD by name, and nothing else": test.#AddonRender & {
	addon: ".."
	expect: components: "kueue-guard-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "kueue-guard"
		rules: [
			{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]},
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: [for n in _crds {n}, "clusterprofiles.multicluster.x-k8s.io"], verbs: ["get"]},
		] @exact()
	}] @contains()
}

"the guards are told whether MultiKueue is set": test.#AddonRender & {
	addon: ".."
	parameter: multiKueue: accessProviders: [{name: "google", command: "/usr/local/bin/plugin"}]
	expect: application: spec: components: [{
		name: =~"^guard-"
		properties: cmd: [_, _, _, _, _, _, =~#""multiKueue":true"#]
	}] @contains()
}

"without MultiKueue the guards are told so": test.#AddonRender & {
	addon: ".."
	expect: application: spec: components: [{
		name: =~"^guard-"
		properties: cmd: [_, _, _, _, _, _, =~#""multiKueue":false"#]
	}] @contains()
}

"the check may get the controller, the CRDs, the visibility API and the webhook's endpoints, by name": test.#AddonRender & {
	addon: ".."
	expect: components: "kueue-verify-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "kueue-verify"
		rules: [
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["kueue-controller-manager"], verbs: ["get"]},
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: _crds, verbs: ["get"]},
			{apiGroups: ["apiregistration.k8s.io"], resources: ["apiservices"], resourceNames: ["v1beta2.visibility.kueue.x-k8s.io"], verbs: ["get"]},
			{apiGroups: [""], resources: ["endpoints"], resourceNames: ["kueue-webhook-service"], verbs: ["get"]},
		] @exact()
	}] @contains()
}

"the guards know the release and the minor": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "batch"
	expect: application: spec: components: [{
		name: =~"^guard-[0-9a-f]{10}$"
		type: "task"
		properties: cmd: ["/migrate", "-addon", "kueue", "-phase", "guard", "-context", =~#""release":"batch""# & =~#""minor":"21""#] @exact()
	}] @contains()
}

"on 0.20 the guards are told so, and stored-versions passes": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.20.11"
	expect: application: spec: components: [{
		name: =~"^guard-"
		properties: cmd: [_, _, _, _, _, _, =~#""minor":"20""#]
	}] @contains()
}

"no checks with chartInstall false": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: application: spec: components: [{name: =~"^(guard|verify)-"}] @contains() @not()
}
