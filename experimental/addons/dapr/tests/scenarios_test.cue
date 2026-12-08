import "vela/test"

"the Dapr chart is refused below Kubernetes 1.35": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.34.2"}
	expect: error: =~"Kubernetes >=1\\.35\\.0; the cluster is v1\\.34\\.2"
}

"the Dapr chart installs on Kubernetes 1.35": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.35.0"}
	expect: plan: scenarios: "dapr-chart": true
}

"chartInstall false installs the definitions alone below Kubernetes 1.35": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	facts: {vela: "v1.12.0", kubernetes: "v1.34.2"}
	expect: {
		plan: scenarios: "dapr-chart": false
		components: "crate-dapr": properties: objects: [{metadata: name: "crate-dapr"}]
	}
}
