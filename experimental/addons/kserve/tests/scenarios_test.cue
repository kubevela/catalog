import "vela/test"

"installed with Flux, it needs fluxcd 4.0.0 or later, the first with HelmRelease v2": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: plan: {
		scenarios: {flux: true, argo: false}
		dependencies: [{name: "cert-manager"}, {name: "fluxcd", version: ">=4.0.0", scenarios: ["flux"]}]
	}
}

"installed with Argo CD, it needs argocd 1.0.0 or later, the first with OCI sources and server-side apply": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: plan: {
		scenarios: {flux: false, argo: true}
		dependencies: [{name: "cert-manager"}, {name: "argocd", version: ">=1.0.0", scenarios: ["argo"]}]
	}
}

"by default it needs only cert-manager, 3.0.0 or later, the first installed with helmchart": test.#AddonRender & {
	addon: ".."
	expect: plan: dependencies: [{name: "cert-manager", version: ">=3.0.0", from: "metadata.yaml"}]
}

"llm by default needs the envoy-gateway addon, 1.0.0 or later, the first installed with helmchart": test.#AddonRender & {
	addon: ".."
	parameter: {llm: true, installWith: "flux"}
	expect: plan: {
		scenarios: {llm: true, "llm-envoy-gateway": true}
		dependencies: [{name: "cert-manager"}, {name: "fluxcd"}, {name: "envoy-gateway", version: ">=1.0.0", scenarios: ["llm-envoy-gateway"]}]
		definitions: "kserve/v1alpha1/llm-inference-service": true
	}
}

"llm with gatewayAPI=existing uses the cluster's own Gateway API": test.#AddonRender & {
	addon: ".."
	parameter: {llm: true, installWith: "flux", gatewayAPI: "existing"}
	expect: plan: {
		scenarios: {llm: true, "llm-envoy-gateway": false}
		dependencies: [{name: "cert-manager"}, {name: "fluxcd"}]
	}
}

"without llm, the LLM definition isn't installed": test.#AddonRender & {
	addon: ".."
	expect: plan: {
		scenarios: llm: false
		definitions: "kserve/v1alpha1/llm-inference-service": false
	}
}
