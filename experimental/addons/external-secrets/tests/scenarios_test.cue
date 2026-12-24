import "vela/test"

"the ESO chart is refused below Kubernetes 1.34": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.33.4"}
	expect: error: =~"Kubernetes >=1\\.34\\.0; the cluster is v1\\.33\\.4"
}

"the ESO chart installs on Kubernetes 1.34": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.34.0"}
	expect: plan: scenarios: {"eso-chart": true, "cert-manager": false, flux: false, argo: false}
}

"chartInstall false installs the definitions alone below Kubernetes 1.34": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	facts: {vela: "v1.12.0", kubernetes: "v1.33.4"}
	expect: {
		plan: scenarios: "eso-chart": false
		components: "crate-external-secrets": properties: objects: [{metadata: name: "crate-external-secrets"}]
	}
}

"cert-manager certificates need the chart: chartInstall false takes no cert-manager": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, certificates: "cert-manager", issuer: name: "platform-ca"}
	expect: plan: {
		scenarios: "cert-manager": false
		dependencies?: _|_
	}
}
