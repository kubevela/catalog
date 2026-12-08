// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"dapr-chart": {
		hidden:    true
		qualifier: "when the addon installs Dapr"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// Dapr 1.19's end-to-end tests run on Kubernetes 1.35 to 1.37. The definitions alone need nothing of it.
requirements: [{kubernetes: ">=1.35.0", scenario: "dapr-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// Dapr upgrades one minor at a time: a move that skips one is refused.
upgrades: {
	version: parameter.version
	chart: {repo: "https://dapr.github.io/helm-charts", name: "dapr"}
	defaults: {skipMinor: "deny", major: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
