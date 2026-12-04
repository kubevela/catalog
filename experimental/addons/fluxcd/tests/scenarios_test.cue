import "vela/test"

"the flux2 chart is refused below Kubernetes 1.35.2": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.35.1"}
	expect: error: =~"Kubernetes >=1\\.35\\.2; the cluster is v1\\.35\\.1"
}

"the flux2 chart installs on Kubernetes 1.35.2": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.35.2"}
	expect: plan: scenarios: "flux-chart": true
}

"the Flux Operator is refused below Kubernetes 1.35.2": test.#AddonRender & {
	addon: ".."
	parameter: operator: true
	facts: {vela: "v1.12.0", kubernetes: "v1.35.1"}
	expect: error: =~"Kubernetes >=1\\.35\\.2; the cluster is v1\\.35\\.1"
}

"chartInstall false installs the definitions alone below Kubernetes 1.35.2": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	facts: {vela: "v1.12.0", kubernetes: "v1.33.0"}
	expect: {
		plan: scenarios: "flux-chart": false
		components: "crate-fluxcd": properties: objects: [{metadata: name: "crate-fluxcd"}]
	}
}
