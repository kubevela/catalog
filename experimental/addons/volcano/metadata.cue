// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"volcano-chart": {
		hidden:    true
		qualifier: "when the addon installs Volcano"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// Volcano 1.14 to 1.16 support Kubernetes 1.24 and later. The definitions alone need nothing of it.
requirements: [{kubernetes: ">=1.24.0", scenario: "volcano-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

upgrades: {
	version: parameter.version
	chart: {repo: "https://volcano-sh.github.io/helm-charts", name: "volcano"}
	defaults: {major: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
