// What installs when. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"cert-manager": {
		label: "Webhook certificates from cert-manager"
		when:  parameter.chartInstall && parameter.certificates == "cert-manager"
		example: parameter: {certificates: "cert-manager", issuer: name: "selfsigned"}
	}
	"eso-chart": {
		hidden:    true
		qualifier: "when the addon installs External Secrets"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// ESO tests one Kubernetes version per minor; 1.34 is the oldest any 2.x release was tested on. The definitions alone
// need none beyond KubeVela's.
requirements: [{kubernetes: ">=1.34.0", scenario: "eso-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later, cert-manager 3.0.0 the first in the revamped shape.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "cert-manager", version: ">=3.0.0", scenario: "cert-manager"},
]
