import "vela/test"

// An upgrade from 0.0.1 that takes over its release, as the docs give it.
_from001: {
	addon:           ".."
	previousVersion: "0.0.1"
	parameter: {version: "1.20.15", namespace: "vela-system", migration: enabled: true}
}

"a fresh install runs no migrations, and the chart takes the addon's own release": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"crossplane-migrate-access"?: _|_
			"crossplane-migrations"?:     _|_
			"crossplane-migrate"?:        _|_
			crossplane: {
				properties: release: name: "crossplane"
				inputs?: _|_
			}
		}
		application: spec: {
			components: [{name: =~"^crossplane-migrate"}] @contains() @not()
			workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
			policies: [{name: =~"^crossplane-(migrate|install$)"}] @contains() @not()
		}
	}
}

"an upgrade within 1.x runs no migrations, and the chart keeps reading its release from the record": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	expect: {
		components: {
			"crossplane-migrate-access"?: _|_
			"crossplane-migrations"?:     _|_
			"crossplane-migrate": {
				properties: objects: [{kind: "ConfigMap", metadata: name: "crossplane-migrate", data: release: "crossplane"}]
				outputs: [{name: "crossplane-release", valueFrom: "output.data.release"}]
			}
			crossplane: inputs: [{from: "crossplane-release", parameterKey: "release.name"}]
		}
		application: spec: {
			components: [{name: =~"^crossplane-migrate-(pre|post)-"}] @contains() @not()
			workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
			policies: [{name: "crossplane-migrate-record", type: "apply-once"}] @contains()
		}
	}
}

"an upgrade from 0.0.1 without migration.enabled is refused, naming it and why": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.0.1"
	parameter: {version: "1.20.15", namespace: "vela-system"}
	expect: error: =~"upgrading from crossplane 0.0.1: its HelmRelease vela-system/crossplane still manages the release vela-system-crossplane.*Set migration.enabled=true.*or suspend the HelmRelease yourself and set releaseName=vela-system-crossplane"
}

"an upgrade from 0.0.1 naming the release it took over itself is not refused, and its checks still run": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.0.1"
	parameter: {version: "1.20.15", namespace: "vela-system", releaseName: "vela-system-crossplane"}
	expect: application: spec: workflow: steps: [{name: "migrate-pre"}] @contains()
}

"an upgrade from 0.0.1 runs the migrations before and after the chart, which reads its release from their record": _from001 & test.#AddonRender & {
	expect: {
		components: {
			"crossplane-migrate-access": type: "k8s-objects"
			"crossplane-migrations": properties: objects: [{
				kind: "ConfigMap"
				metadata: {
					namespace: "vela-system"
					labels: "addons.oam.dev/migrations-for":         "crossplane"
					annotations: "addons.oam.dev/migrations-format": "v1"
				}
				data: {
					"takeover-001":           =~"kind: migration"
					"detect-001":             =~"kind: detect"
					"release-managed-by-001": =~"template: \\|"
				}
			}]
			"crossplane-migrate": outputs: [{name: "crossplane-release", valueFrom: "output.data.release"}]
			"crossplane-migrate-release"?: _|_
			crossplane: inputs: [{from: "crossplane-release", parameterKey: "release.name"}]
		}
		application: spec: workflow: steps: [
			{name: "migrate-pre", properties: policies: ["deploy-crossplane", "crossplane-migrate-pre"]},
			{name: "deploy", properties: policies: ["deploy-crossplane", "crossplane-install"]},
			{name: "migrate-post", properties: policies: ["deploy-crossplane", "crossplane-migrate-post"]},
			// The crate's definitions, once the chart serves their kinds.
			{name: "crate-crossplane", type: "apply-component"},
		]
		application: spec: policies: [{
			name: "crossplane-install"
			properties: selector: ["crossplane", "crossplane-migrate"]
		}] @contains()
		application: spec: policies: [{type: =~"^(read-only|apply-once)$"}] @contains() @not()
		components: "crossplane-migrate": properties: objects: [{data?: _|_}]
	}
}

"each phase's Job runs the runner on the target, with the migration parameter, the context and the release default": test.#AddonRender & {
	addon: ".."
	parameter: {version: "^2", migration: attach: ["team-a"]}
	expect: application: spec: {
		components: [{
			name: =~"^crossplane-migrate-pre-[0-9a-f]{10}$"
			type: "task"
			properties: {
				image: "ghcr.io/kubevela/addon-migrate:latest"
				cmd: ["/migrate", "-addon", "crossplane", "-phase", "pre", "-target", "^2",
					"-repo", "https://charts.crossplane.io/stable", "-chart", "crossplane",
					"-params", #"{"enabled":false,"attach":["team-a"]}"#,
					"-context", #"{"namespace":"crossplane-system","installWith":"vela","record":{"name":"crossplane-migrate","namespace":"vela-system"}}"#,
					"-defaults", #"{"release":"crossplane"}"#]
			}
			traits: [{type: "service-account", properties: name: "crossplane-migrate"}, {type: "json-patch"}]
		}, {
			name: =~"^crossplane-migrate-post-[0-9a-f]{10}$"
			properties: cmd: [_, _, _, _, "post", ...]
		}] @contains()
	}
}

"a release the user names is the chart's and the record's default, and nothing is read back": _from001 & test.#AddonRender & {
	parameter: releaseName: "vela-system-crossplane"
	expect: components: {
		crossplane: {
			properties: release: name: "vela-system-crossplane"
			inputs?: _|_
		}
	}
	expect: application: spec: {
		components: [{
			name: =~"^crossplane-migrate-pre-"
			properties: cmd: [_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, #"{"release":"vela-system-crossplane"}"#]
		}] @contains()
	}
}

"migration parameters reach the runner, an attached ConfigMap its Role, and an image its Jobs": test.#AddonRender & {
	addon: ".."
	parameter: migration: {
		enabled: true
		attach: ["team-a"]
		image: "registry.example.com/addon-migrate:latest"
		"takeover-001": enabled: false
	}
	expect: components: "crossplane-migrate-access": properties: {
		objects: [{
			kind: "Role"
			rules: [{resourceNames: ["crossplane-migrations", "team-a"], verbs: ["get"]}, {resourceNames: ["crossplane-migrate"]}]
		}] @contains()
	}
	expect: application: spec: {
		components: [{
			name: =~"^crossplane-migrate-pre-"
			properties: {
				image: "registry.example.com/addon-migrate:latest"
				cmd: [_, _, _, _, _, _, _, _, _, _, _, "-params", #"{"enabled":true,"attach":["team-a"],"takeover-001":{"enabled":false}}"#, _, _, _, _]
			}
		}] @contains()
	}
}

"installs no migrations with no chart to move": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crossplane-migrations"?: _|_
		application: spec: workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"replacing a Job deletes its pods, whichever revision named it": _from001 & test.#AddonRender & {
	expect: application: spec: policies: [{
		name: "crossplane-migrate-clean-up"
		properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]
	}] @contains()
}

"a Job runs as non-root, retrying in its own pod": _from001 & test.#AddonRender & {
	expect: application: spec: components: [{
		name: =~"^crossplane-migrate-pre-"
		properties: restart: "OnFailure"
		traits: [_, {properties: operations: [
			{path: "/spec/backoffLimit"},
			{path: "/spec/template/spec/securityContext", value: runAsNonRoot: true},
			{path: "/spec/template/spec/containers/0/securityContext", value: readOnlyRootFilesystem: true},
		]}]
	}] @contains()
}
