import "vela/test"

"by default it needs no other addon and installs no global policy": test.#AddonRender & {
	addon: ".."
	expect: plan: {
		scenarios: {flux: false, argo: false, "namespace-issuers": false}
		dependencies?: _|_
	}
}

"installed with Flux, it needs fluxcd 4.0.0 or later, the first with HelmRelease v2": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: plan: {
		scenarios: {flux: true, argo: false}
		dependencies: [{name: "fluxcd", version: ">=4.0.0", scenarios: ["flux"]}]
	}
}

"installed with Argo CD, it needs argocd 1.0.0 or later, the first with OCI sources and server-side apply": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: plan: {
		scenarios: {flux: false, argo: true}
		dependencies: [{name: "argocd", version: ">=1.0.0", scenarios: ["argo"]}]
	}
}

"namespace issuers need global Application-scoped policies on in vela-core": test.#AddonRender & {
	addon: ".."
	parameter: namespaceIssuers: true
	facts: {vela: "v1.12.0", kubernetes: "v1.33.0", featureGates: {EnableApplicationScopedPolicies: true, EnableGlobalPolicies: false}}
	expect: error: =~"feature gate EnableGlobalPolicies(,| is off).*vela-core"
}

"namespace issuers need Application-scoped policies too": test.#AddonRender & {
	addon: ".."
	parameter: namespaceIssuers: true
	facts: {vela: "v1.12.0", kubernetes: "v1.33.0", featureGates: {EnableApplicationScopedPolicies: false, EnableGlobalPolicies: true}}
	expect: error: =~"feature gate EnableApplicationScopedPolicies(,| is off).*vela-core"
}

"namespace issuers with both gates on": test.#AddonRender & {
	addon: ".."
	parameter: namespaceIssuers: true
	facts: {vela: "v1.12.0", kubernetes: "v1.33.0", featureGates: {EnableApplicationScopedPolicies: true, EnableGlobalPolicies: true}}
	expect: plan: scenarios: "namespace-issuers": true
}

"without namespace issuers the gates may be off": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.33.0", featureGates: {EnableApplicationScopedPolicies: false, EnableGlobalPolicies: false}}
	expect: plan: scenarios: "namespace-issuers": false
}
