import "vela/test"

"by default it needs no other addon and installs no global policy": test.#AddonRender & {
	addon: ".."
	expect: plan: {
		scenarios: {flux: false, argo: false, "namespace-issuers": false}
		dependencies?: _|_
	}
}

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
