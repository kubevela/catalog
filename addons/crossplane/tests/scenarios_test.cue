import "vela/test"

"installed with Flux, it needs the fluxcd addon": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: plan: {
		scenarios: {flux: true, argo: false}
		dependencies: [{name: "fluxcd", scenarios: ["flux"]}]
	}
}

"installed with Argo CD, it needs the argocd addon": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: plan: {
		scenarios: {flux: false, argo: true}
		dependencies: [{name: "argocd", scenarios: ["argo"]}]
	}
}

"by default it needs no other addon": test.#AddonRender & {
	addon: ".."
	expect: plan: dependencies?: _|_
}

"the Crossplane 2 chart is refused below Kubernetes 1.31": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.30.4"}
	expect: error: =~"Kubernetes >=1.31.0; the cluster is v1.30.4"
}

"Crossplane 1 installs below Kubernetes 1.31": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.20.15"
	facts: {vela: "v1.12.0", kubernetes: "v1.30.4"}
	expect: plan: crates: crossplane: lines: v1alpha1: true
}

"the crossplane/v2alpha1 line alone, with no chart, installs below Kubernetes 1.31": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	facts: {vela: "v1.12.0", kubernetes: "v1.30.4"}
	expect: plan: {
		scenarios: {"crossplane-2": true, "crossplane-2-chart": false}
		crates: crossplane: lines: v2alpha1: true
	}
}
