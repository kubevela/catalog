import "vela/test"

"the Trainer chart is refused below Kubernetes 1.31": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.30.4"}
	expect: error: =~"Kubernetes >=1\\.31\\.0; the cluster is v1\\.30\\.4"
}

"the Trainer chart installs on Kubernetes 1.31": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.31.0"}
	expect: plan: scenarios: "trainer-chart": true
}

"chartInstall false installs the definitions alone below Kubernetes 1.31": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	facts: {vela: "v1.12.0", kubernetes: "v1.30.4"}
	expect: {
		plan: scenarios: "trainer-chart": false
		components: "crate-kubeflow-trainer": properties: objects: [{metadata: name: "crate-kubeflow-trainer"}]
	}
}
