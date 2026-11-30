import "vela/test"

"runs the migrations before and after the chart on every cluster, and the chart takes its release from their record": test.#AddonRender & {
	addon: ".."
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
			{name: "migrate-pre", properties: policies: ["deploy-cert-manager", "cert-manager-migrate-pre"]},
			{name: "deploy", properties: policies: ["deploy-cert-manager", "cert-manager-install"]},
			{name: "migrate-post", properties: policies: ["deploy-cert-manager", "cert-manager-migrate-post"]},
			// The crate's definitions, once the chart serves their kinds.
			{name: "crate-cert-manager", type: "apply-component"},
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
			properties: selector: ["cert-manager", "cert-manager-migrate-release"]
		}] @contains()
	}
}

"the chart reads its release from the record only in the install step, so a pre phase not yet run or refused waits on its Job": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"cert-manager-migrate": outputs?: _|_
			"cert-manager-migrate-release": {
				type: "k8s-objects"
				properties: objects: [{kind: "ConfigMap", metadata: {name: "cert-manager-migrate", namespace: "vela-system"}}]
				outputs: [{name: "cert-manager-release", valueFrom: "output.data.release"}]
			}
		}
		application: spec: policies: [{
			name: "cert-manager-migrate-pre"
			properties: selector: ["cert-manager-migrate-access", "cert-manager-migrations", "cert-manager-migrate", =~"^cert-manager-migrate-pre-"]
		}, {
			name: "cert-manager-install"
			properties: selector: ["cert-manager", "cert-manager-migrate-release"]
		}, {
			type: "read-only"
			properties: rules: [{selector: componentNames: ["cert-manager-migrate-release"]}]
		}] @contains()
	}
}
