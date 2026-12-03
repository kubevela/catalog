import "vela/test"

// An upgrade from 1.0.0 that takes over its objects, as the docs give it.
_from1x: {
	addon:           ".."
	previousVersion: "1.0.0"
	parameter: migration: enabled: true
}

"a fresh install runs no migrations": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"volcano-migrate-access"?: _|_
			"volcano-migrations"?:     _|_
			"volcano-migrate"?:        _|_
		}
		application: spec: {
			components: [{name: =~"^volcano-migrate"}] @contains() @not()
			workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
		}
	}
}

"an upgrade within 2.x runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.0.0"
	previousParameters: version: "1.16.1"
	expect: {
		components: "volcano-migrations"?: _|_
		application: spec: workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"an upgrade within 2.x may not move Volcano back": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.0.0"
	previousParameters: version: "1.16.1"
	parameter: version:          "1.15.4"
	expect: error:               =~"1.16.1.*1.15.4|1.15.4.*1.16.1"
}

"an upgrade from 1.0.0 without migration.enabled is refused, naming it and why": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	expect: error:   =~"upgrading from volcano 1.0.0, which applied Volcano's manifests itself: the chart can't install over them.*Set migration.enabled=true"
}

"an upgrade from 1.0.0 into another namespace is refused": _from1x & test.#AddonRender & {
	parameter: namespace: "batch-system"
	expect: error:        =~"volcano 1.0.0 ran Volcano in volcano-system, and an upgrade takes it over there: leave namespace unset"
}

"an upgrade from 1.0.0 under another release name is refused": _from1x & test.#AddonRender & {
	parameter: releaseName: "batch"
	expect: error:          =~"the chart names Volcano's objects after the release, and 1.0.0's are named for volcano: leave releaseName unset"
}

"an upgrade from 1.0.0 with no chart to install is not refused and runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	parameter: chartInstall: false
	expect: {
		components: "volcano-migrations"?: _|_
		application: spec: workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"an upgrade from 1.0.0 drops its webhooks and takes over before the chart, and cleans up after it": _from1x & test.#AddonRender & {
	expect: {
		components: "volcano-migrations": properties: objects: [{
			kind: "ConfigMap"
			data: {
				"detect-1x":       =~"kind: detect"
				"installed-by-1x": =~"kind: guard"
				"admission-1x":    =~"kind: migration"
				"takeover-1x":     =~"\\nafter: admission-1x\\n"
				"clean-up-1x":     =~"\\nphase: post\\n"
			}
		}]
		application: spec: workflow: steps: [
			{name: "install-owners"},
			{name: "migrate-pre", properties: policies: ["deploy-volcano", "volcano-migrate-pre"]},
			{name: "deploy", properties: policies: ["deploy-volcano", "volcano-install"]},
			{name: "migrate-post", properties: policies: ["deploy-volcano", "volcano-migrate-post"]},
		] @contains()
	}
}

// Volcano's chart versions are 1.x too, so the entries match the addon's own 1.0 alone, never a chart recorded later.
"the entries run from the addon's 1.0 only, not from Volcano 1.x": _from1x & test.#AddonRender & {
	expect: components: "volcano-migrations": properties: objects: [{
		data: {
			"installed-by-1x": =~"\\nfrom: \\{major: 1, minor: 0\\}\\n"
			"admission-1x":    =~"\\nfrom: \\{major: 1, minor: 0\\}\\n"
			"takeover-1x":     =~"\\nfrom: \\{major: 1, minor: 0\\}\\n"
			"clean-up-1x":     =~"\\nfrom: \\{major: 1, minor: 0\\}\\n"
		}
	}]
}

"an upgrade from a 1.1 that never shipped runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.1.0"
	expect: components: "volcano-migrations"?: _|_
}

"the takeover's access names the objects it reads, stamps and deletes": _from1x & test.#AddonRender & {
	expect: components: "volcano-migrate-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [
			{apiGroups: ["admissionregistration.k8s.io"], resources: ["mutatingwebhookconfigurations"], resourceNames: ["volcano-admission-service-jobs-mutate", "volcano-admission-service-podgroups-mutate", "volcano-admission-service-pods-mutate", "volcano-admission-service-queues-mutate"], verbs: ["get", "delete"]},
			{apiGroups: ["admissionregistration.k8s.io"], resources: ["validatingwebhookconfigurations"], resourceNames: ["volcano-admission-service-jobs-validate", "volcano-admission-service-pods-validate", "volcano-admission-service-queues-validate"], verbs: ["get", "delete"]},
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: ["commands.bus.volcano.sh", "jobs.batch.volcano.sh", "numatopologies.nodeinfo.volcano.sh", "podgroups.scheduling.volcano.sh", "queues.scheduling.volcano.sh"], verbs: ["get", "patch"]},
			{apiGroups: [""], resources: ["configmaps"], resourceNames: ["volcano-admission-configmap", "volcano-scheduler-configmap"], verbs: ["get", "patch"]},
			{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: ["volcano-admission", "volcano-controllers", "volcano-scheduler"], verbs: ["get", "patch"]},
			{apiGroups: [""], resources: ["services"], resourceNames: ["volcano-admission-service", "volcano-scheduler-service"], verbs: ["get", "patch"]},
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["volcano-admission", "volcano-controllers", "volcano-scheduler"], verbs: ["get", "patch"]},
			{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: ["volcano-admission", "volcano-controllers", "volcano-scheduler"], verbs: ["get", "patch"]},
			{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterrolebindings"], resourceNames: ["volcano-admission-role", "volcano-controllers-role", "volcano-scheduler-role"], verbs: ["get", "patch"]},
			{apiGroups: ["batch"], resources: ["jobs"], resourceNames: ["volcano-admission-init"], verbs: ["get", "delete"]},
			{apiGroups: [""], resources: ["namespaces"], resourceNames: ["volcano-monitoring"], verbs: ["get", "delete"]},
		] @contains()
	}] @contains()
}

"1.0.0's components are orphaned, never deleted, whichever version runs": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{
		type: "garbage-collect"
		name: "volcano-keep-1x"
		properties: rules: [{
			selector: componentNames: ["volcano-resources", "ns-volcano-system"]
			propagation: "orphan"
		}]
	}] @contains()
}
