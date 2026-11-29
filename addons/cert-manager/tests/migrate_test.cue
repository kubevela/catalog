import "vela/test"

"runs the migrations before and after the chart on every cluster, and the chart takes its release from their record": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"cert-manager-migrations": properties: objects: [{
				kind: "ConfigMap"
				data: {
					"detect-2x":             =~"kind: detect"
					"no-downgrade":          =~"kind: guard"
					"release-managed-by-2x": =~"kind: guard"
					"takeover-2x":           =~"kind: migration"
				}
			}]
			"cert-manager": inputs: [{from: "cert-manager-release", parameterKey: "release.name"}]
		}
		application: spec: workflow: steps: [
			{name: "migrate-pre", properties: policies: ["deploy-cert-manager", "cert-manager-migrate-pre"]},
			{name: "deploy", properties: policies: ["deploy-cert-manager", "cert-manager-install"]},
			{name: "migrate-post", properties: policies: ["deploy-cert-manager", "cert-manager-migrate-post"]},
		]
	}
}

"the migrations read the 2.x HelmRelease in the addon's namespace": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "certs"
	expect: application: spec: {
		components: [{
			name: =~"^cert-manager-migrate-pre-"
			properties: cmd: [_, _, _, _, _, _, "v1.21.3", _, _, _, _, _, _, "-context", =~#""namespace":"certs""#, _, _]
		}] @contains()
	}
}

"the install deploy step leaves the migration Jobs out": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{
			name: "cert-manager-install"
			properties: selector: ["cert-manager", "cert-manager-migrate"]
		}] @contains()
	}
}
