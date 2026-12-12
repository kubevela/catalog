// What installs when. Read by the planner, VelaUX and the docs.
scenarios: {
	chart: {hidden: true, qualifier: "when the addon installs Envoy Gateway", when: parameter.chartInstall, example: parameter: chartInstall: true}
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"ai-gateway": {label: "With Agent Router", when: parameter.aiGateway, example: parameter: aiGateway: true}
	"ai-gateway-argo": {
		hidden:    true
		qualifier: "when Argo CD installs Agent Router"
		when:      parameter.chartInstall && parameter.aiGateway && parameter.installWith == "argo"
		example: parameter: {aiGateway: true, installWith: "argo"}
	}
}

// gateway-api applies the Gateway API CRDs Envoy Gateway serves, and holds the Gateway and route definitions; 1.0.0 is
// its first release. fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to
// run Argo CD 3.1 or later (OCI sources, server-side apply). Argo CD renders charts without Helm's lookup, so cert-manager issues Agent
// Router's webhook certificate there; cert-manager 3.0.0 is the first in the shape this addon's installers expect.
dependencies: [
	{name: "gateway-api", version: ">=1.0.0", scenario: "chart"},
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "cert-manager", version: ">=3.0.0", scenario: "ai-gateway-argo"},
]

// Agent Router's definitions, a crate of their own, installed with it.
crates: "agent-router": lines: v1alpha1: scenario: "ai-gateway"
