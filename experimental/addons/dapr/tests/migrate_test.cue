import "vela/test"

"a fresh install runs no migrations": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"dapr-migrate-access"?: _|_
			"dapr-migrations"?:     _|_
			"dapr-migrate"?:        _|_
			dapr: properties: release: name: "dapr"
		}
		application: spec: workflow: {
			steps: [{name: =~"^migrate-"}] @contains() @not()
		}
	}
}

"an upgrade within 2.x runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.0.0"
	expect: {
		components: "dapr-migrations"?: _|_
		application: spec: workflow: {
			steps: [{name: =~"^migrate-"}] @contains() @not()
		}
	}
}

"an upgrade from 1.0.0 runs the guard ahead of the chart, which refuses while 1.0.0's HelmRelease is there": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	expect: {
		components: "dapr-migrations": properties: objects: [{
			kind: "ConfigMap"
			data: {
				"detect-1x":             =~"kind: detect"
				"release-managed-by-1x": =~"kind: guard[\\s\\S]*HelmRelease vela-system/dapr still runs Dapr 1\\.6"
			} @exact()
		}]
		application: spec: workflow: steps: [
			{name: "migrate-pre", properties: policies: ["deploy-dapr", "dapr-migrate-pre"]},
			{name: "deploy"},
			{name: "migrate-post"},
			...,
		]
	}
}

"the guard may read 1.0.0's HelmRelease, and nothing more": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	expect: components: "dapr-migrate-access": properties: {
		objects: [{
			kind: "ClusterRole"
			rules: [{
				apiGroups: ["helm.toolkit.fluxcd.io"]
				resources: ["helmreleases"]
				resourceNames: ["dapr"]
				verbs: ["get"]
			}, ...]
		}] @contains()
	}
}

"an upgrade from 1.0.0 without the chart is refused, as dropping 1.0.0's HelmRelease would uninstall Dapr": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	parameter: chartInstall: false
	expect: error:           =~"upgrading from dapr 1\\.0\\.0 with chartInstall=false would remove 1\\.0\\.0's HelmRelease"
}
