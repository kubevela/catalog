import "vela/test"

// An upgrade from 2.x that takes over the 2.x release, as the docs give it.
_from2x: {
	addon:           ".."
	previousVersion: "2.2.0"
	parameter: migration: enabled: true
}

"a fresh install runs no migrations, and the chart takes the addon's own release": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"cert-manager-migrate-access"?: _|_
			"cert-manager-migrations"?:     _|_
			"cert-manager-migrate"?:        _|_
			"cert-manager": {
				properties: release: name: "cert-manager"
				inputs?: _|_
			}
		}
		application: spec: {
			components: [{name: =~"^cert-manager-migrate"}] @contains() @not()
			workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
			policies: [{name: =~"^cert-manager-(migrate|install$)"}] @contains() @not()
		}
	}
}

"an upgrade within 3.x runs no migrations, and the chart keeps reading its release from the record": test.#AddonRender & {
	addon:           ".."
	previousVersion: "3.0.0"
	expect: {
		components: {
			"cert-manager-migrate-access"?: _|_
			"cert-manager-migrations"?:     _|_
			"cert-manager-migrate": {
				properties: objects: [{kind: "ConfigMap", metadata: name: "cert-manager-migrate", data: release: "cert-manager"}]
				outputs: [{name: "cert-manager-release", valueFrom: "output.data.release"}]
			}
			"cert-manager": inputs: [{from: "cert-manager-release", parameterKey: "release.name"}]
		}
		application: spec: {
			components: [{name: =~"^cert-manager-migrate-(pre|post)-"}] @contains() @not()
			workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
			policies: [{name: =~"^cert-manager-(migrate-(pre|post)|install)$"}] @contains() @not()
		}
	}
}

"the record keeps the release a takeover wrote, and a removed Job takes its pods with it": test.#AddonRender & {
	addon:           ".."
	previousVersion: "3.0.0"
	expect: application: spec: policies: [{
		name: "cert-manager-migrate-record"
		type: "apply-once"
		properties: {
			enable: true
			rules: [{selector: componentNames: ["cert-manager-migrate"], strategy: {path: ["data.release"], affect: "always"}}]
		}
	}, {
		name: "cert-manager-migrate-clean-up"
		properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]
	}] @contains()
}

"an upgrade from 2.x without migration.enabled is refused, naming it and why": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.2.0"
	expect: error: =~"upgrading from cert-manager 2.x: its HelmRelease cert-manager/cert-manager still manages the release cert-manager-cert-manager.*Set migration.enabled=true.*or suspend the HelmRelease yourself and set releaseName=cert-manager-cert-manager"
}

"the refusal names the 2.x namespace's HelmRelease and release": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.1.0"
	parameter: namespace: "certs"
	expect: error: =~"HelmRelease certs/cert-manager still manages the release certs-cert-manager"
}

"an upgrade from 2.x naming the release it took over itself is not refused, and its checks still run": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.2.0"
	parameter: releaseName: "cert-manager-cert-manager"
	expect: {
		components: "cert-manager": {
			properties: release: name: "cert-manager-cert-manager"
			inputs?: _|_
		}
		application: spec: workflow: steps: [{name: "migrate-pre"}] @contains()
	}
}

"an upgrade from 2.x with no chart to install is not refused and runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.2.0"
	parameter: chartInstall: false
	expect: {
		components: "cert-manager-migrations"?: _|_
		components: "cert-manager-migrate"?:    _|_
		application: spec: workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"an upgrade from 2.x runs the migrations before and after the chart, which reads its release from their record": _from2x & test.#AddonRender & {
	expect: {
		components: {
			"cert-manager-migrations": properties: objects: [{
				kind: "ConfigMap"
				data: {
					"detect-2x":             =~"kind: detect"
					"release-managed-by-2x": =~"kind: guard"
					"takeover-2x":           =~"kind: migration"
				}
			}]
			"cert-manager": inputs: [{from: "cert-manager-release", parameterKey: "release.name"}]
		}
		application: spec: workflow: steps: [
			{name: "migrate-record"},
			{name: "migrate-pre", properties: policies: ["deploy-cert-manager", "cert-manager-migrate-pre"]},
			{name: "deploy", properties: policies: ["deploy-cert-manager", "cert-manager-install"]},
			{name: "migrate-post", properties: policies: ["deploy-cert-manager", "cert-manager-migrate-post"]},
			// The crate's definitions, once the chart serves their kinds.
			{name: "crate-cert-manager", type: "apply-component"},
		]
	}
}

"your own migrations run on a fresh install too": test.#AddonRender & {
	addon: ".."
	parameter: migration: attach: ["team-checks"]
	expect: {
		components: "cert-manager-migrations": type: "k8s-objects"
		components: "cert-manager-migrate-access": properties: objects: [{
			kind: "Role"
			rules: [{resourceNames: ["cert-manager-migrations", "team-checks"]}, _]
		}] @contains()
		application: spec: workflow: steps: [{name: "migrate-pre"}] @contains()
	}
}

"a migration switched off is passed to the Jobs as off, and they leave it out": _from2x & test.#AddonRender & {
	parameter: migration: "takeover-2x": false
	expect: application: spec: {
		components: [{
			name: =~"^cert-manager-migrate-pre-"
			properties: cmd: [_, _, _, _, _, _, _, _, _, _, _, "-params", =~#""takeover-2x":false"#, _, _, _, _]
		}] @contains()
	}
}

"the migrations read the 2.x HelmRelease in the addon's namespace": _from2x & test.#AddonRender & {
	parameter: namespace: "certs"
	expect: application: spec: {
		components: [{
			name: =~"^cert-manager-migrate-pre-"
			properties: cmd: [_, _, _, _, _, _, "v1.21.3", _, _, _, _, _, _, "-context", =~#""namespace":"certs""#, _, _]
		}] @contains()
	}
}

"the install deploy step leaves the migration Jobs out": _from2x & test.#AddonRender & {
	expect: application: spec: {
		policies: [{
			name: "cert-manager-install"
			properties: selector: ["cert-manager", "cert-manager-migrate"]
		}] @contains()
	}
}

"from 2.x the record starts empty, for the takeover or the pre phase's Job to write the release, which the pre phase waits on": _from2x & test.#AddonRender & {
	expect: {
		components: {
			"cert-manager-migrate": {
				type: "k8s-objects"
				properties: objects: [{kind: "ConfigMap", metadata: {name: "cert-manager-migrate", namespace: "vela-system"}, data?: _|_}]
				outputs: [{name: "cert-manager-release", valueFrom: "output.data.release"}]
			}
			"cert-manager-migrate-release"?: _|_
		}
		application: spec: policies: [{
			name: "cert-manager-migrate-pre"
			properties: selector: ["cert-manager-migrate-access", "cert-manager-migrations", "cert-manager-migrate", =~"^cert-manager-migrate-pre-"]
		}] @contains()
		application: spec: policies: [{type: =~"^(read-only|apply-once)$"}] @contains() @not()
	}
}
