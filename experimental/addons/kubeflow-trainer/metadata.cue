// What installs when. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	volcano: {
		label: "Gang scheduling with Volcano"
		when:  parameter.chartInstall && parameter.gangScheduling == "volcano"
		example: parameter: gangScheduling: "volcano"
	}
	"trainer-chart": {
		hidden:    true
		qualifier: "when the addon installs Kubeflow Trainer"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// Trainer's floor, from its chart's README. The definitions alone need none beyond KubeVela's.
requirements: [{kubernetes: ">=1.31.0", scenario: "trainer-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply), and volcano 2.0.0 the first to run Volcano 1.14 or later, which Trainer's
// PodGroups need. A dependency installs first, so Trainer finds Volcano's CRDs as it starts.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "volcano", version: ">=2.0.0", scenario: "volcano"},
]
