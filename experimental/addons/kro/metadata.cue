// What installs when. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"kro-chart": {
		hidden:    true
		qualifier: "when the addon installs kro"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// kro states no Kubernetes floor: its chart gets the oldest minor upstream still supports. The definitions alone need
// none beyond KubeVela's.
requirements: [{kubernetes: ">=1.35.0", scenario: "kro-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]
