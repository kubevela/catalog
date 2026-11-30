import "vela/test"

"runs the migrations before and after the chart, which reads its release from their record in the install step only": test.#AddonRender & {
	addon: ".."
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
			"crossplane-migrate": outputs?: _|_
			"crossplane-migrate-release": outputs: [{name: "crossplane-release", valueFrom: "output.data.release"}]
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
			properties: selector: ["crossplane", "crossplane-migrate-release"]
		}, {
			type: "read-only"
			properties: rules: [{selector: componentNames: ["crossplane-migrate-release"]}]
		}] @contains()
	}
}

"each phase's Job runs the runner on the target, with the migration parameter, the context and the release default": test.#AddonRender & {
	addon: ".."
	parameter: version: "^2"
	expect: application: spec: {
		components: [{
			name: =~"^crossplane-migrate-pre-[0-9a-f]{10}$"
			type: "task"
			properties: {
				image: "ghcr.io/kubevela/addon-migrate:latest"
				cmd: ["/migrate", "-addon", "crossplane", "-phase", "pre", "-target", "^2",
					"-repo", "https://charts.crossplane.io/stable", "-chart", "crossplane",
					"-params", #"{"enabled":false}"#,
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

"a release the user names is the chart's and the record's default, and nothing is read back": test.#AddonRender & {
	addon: ".."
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

"replacing a Job deletes its pods, whichever revision named it": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{
		name: "crossplane-migrate-clean-up"
		properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]
	}] @contains()
}

"a Job runs as non-root, retrying in its own pod": test.#AddonRender & {
	addon: ".."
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
