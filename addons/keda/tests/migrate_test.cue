import "vela/test"

// An upgrade from 2.8.3, the last 2.x, which installed KEDA through the fluxcd addon as release kedacore in
// kube-system, taking that release over as the docs give it.
_from2x: {
	addon:           ".."
	previousVersion: "2.8.3"
	previousParameters: upgradeCRD: false
	parameter: {namespace: "kube-system", migration: enabled: true}
}

"a fresh install runs no migrations, and the chart takes the addon's own release": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"keda-migrate-access"?: _|_
			"keda-migrations"?:     _|_
			"keda-migrate"?:        _|_
			keda: {
				properties: release: name: "keda"
				inputs?: _|_
			}
		}
		application: spec: workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"an upgrade within 3.x runs no migrations, and the chart keeps reading its release from the record": test.#AddonRender & {
	addon:           ".."
	previousVersion: "3.0.0"
	expect: {
		components: {
			"keda-migrations"?: _|_
			"keda-migrate": properties: objects: [{kind: "ConfigMap", metadata: name: "keda-migrate", data: release: "keda"}]
			keda: inputs: [{from: "keda-release", parameterKey: "release.name"}]
		}
		application: spec: workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"with the HTTP add-on, KEDA's chart still reads its release from the record": test.#AddonRender & {
	addon:           ".."
	previousVersion: "3.0.0"
	parameter: httpAddon: true
	expect: components: {
		keda: inputs: [{from: "keda-release", parameterKey: "release.name"}]
		"keda-add-ons-http": {
			properties: release: name: "keda-add-ons-http"
			inputs?: _|_
		}
	}
}

"an upgrade from 2.x into another namespace is refused, naming kube-system and the migration switch": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.8.3"
	expect: error: =~"upgrading from keda 2.x: its release kedacore lives in kube-system.*Set namespace=kube-system and migration.enabled=true"
}

"the namespace refusal comes first, even with migrations on": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.8.3"
	parameter: {namespace: "keda", migration: enabled: true}
	expect: error: =~"its release kedacore lives in kube-system"
}

"an upgrade from 2.x in kube-system without migration.enabled is refused, naming the HelmRelease and release": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.8.3"
	parameter: namespace: "kube-system"
	expect: error: =~"upgrading from keda 2.x: its HelmRelease kube-system/kedacore still manages the release kedacore.*Set migration.enabled=true.*releaseName=kedacore"
}

"an upgrade from 2.x naming the release it took over itself is not refused, and its checks still run": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.8.3"
	parameter: {namespace: "kube-system", releaseName: "kedacore"}
	expect: {
		components: keda: {
			properties: release: {name: "kedacore", namespace: "kube-system"}
			inputs?: _|_
		}
		application: spec: workflow: steps: [{name: "migrate-pre"}] @contains()
	}
}

"an upgrade from 2.x with no chart to install is not refused and runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.8.3"
	parameter: chartInstall: false
	expect: {
		components: "keda-migrations"?: _|_
		application: spec: workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"an upgrade from 2.x runs the checks and the takeover around the chart, which reads its release from their record": _from2x & test.#AddonRender & {
	expect: {
		components: {
			"keda-migrations": properties: objects: [{
				kind: "ConfigMap"
				data: {
					"detect-2x":             =~"kind: detect"
					"release-managed-by-2x": =~"kind: guard"
					"removed-settings-2x":   =~"kind: guard"
					"takeover-2x":           =~"kind: migration"
				}
			}]
			keda: {
				properties: release: namespace: "kube-system"
				inputs: [{from: "keda-release", parameterKey: "release.name"}]
			}
		}
		application: spec: workflow: steps: [
			{name: "migrate-pre", properties: policies: ["deploy-keda", "keda-migrate-pre"]},
			{name: "deploy", properties: policies: ["deploy-keda", "keda-install"]},
			{name: "migrate-post", properties: policies: ["deploy-keda", "keda-migrate-post"]},
			{name: "crate-keda", type: "apply-component"},
		]
	}
}

"the removed-settings check runs for a move from before 2.21 to 2.21 or later": _from2x & test.#AddonRender & {
	expect: components: "keda-migrations": properties: objects: [{data: "removed-settings-2x": =~"from:\\s*\\{major: 2, minor: \"<21\"\\}"}]
}

"the migrations may read the 2.x HelmRelease and list KEDA's objects, and nothing more": _from2x & test.#AddonRender & {
	expect: components: "keda-migrate-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [{
			apiGroups: ["helm.toolkit.fluxcd.io"]
			resources: ["helmreleases"]
			resourceNames: ["kedacore"]
			verbs: ["get", "patch"]
		}, {
			apiGroups: ["keda.sh"]
			resources: ["scaledobjects", "scaledjobs", "triggerauthentications", "clustertriggerauthentications"]
			verbs: ["list"]
		}]
	}] @contains()
}

"with the HTTP add-on, the takeover still renames KEDA's chart alone": _from2x & test.#AddonRender & {
	parameter: httpAddon: true
	expect: components: {
		keda: inputs: [{from: "keda-release", parameterKey: "release.name"}]
		"keda-add-ons-http": inputs?: _|_
	}
}

"the takeover upgrades the 2.x release in kube-system, not a new one in keda": _from2x & test.#AddonRender & {
	expect: application: spec: components: [{
		name: =~"^keda-migrate-pre-"
		properties: cmd: [_, _, _, _, _, _, "2.21.1", _, _, _, _, _, _, "-context", =~#""namespace":"kube-system""#, _, _]
	}] @contains()
}
