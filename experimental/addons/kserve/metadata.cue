// What installs when. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	llm: {
		label:       "LLM serving"
		description: "LLMInferenceService for Hugging Face LLMs, behind the Gateway API"
		when:        parameter.llm
		example:     {parameter: {llm: true, installWith: "flux"}, apis: gateway: true}
	}
	"llm-without-gateway": {
		hidden:  true
		label:   "if the cluster has no Gateway API"
		when:    parameter.llm && !system.apis.gateway
		example: {parameter: {llm: true, installWith: "flux"}, apis: gateway: false}
	}
}

system: apis: gateway: {group: "gateway.networking.k8s.io", kind: "Gateway"}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply), envoy-gateway 1.0.0 the first to install with helmchart, on every cluster.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "envoy-gateway", version: ">=1.0.0", scenario: "llm-without-gateway"},
]

definitions: [{name: "kserve/v1alpha1/llm-inference-service", scenario: "llm"}]
