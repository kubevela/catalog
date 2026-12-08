// What installs when. Read by the planner, VelaUX and the docs.
scenarios: {
	"cert-manager": {
		label:       "Certificates from the cert-manager addon"
		description: "The cert-manager addon, enabled with this one, issues Kargo's TLS certificates"
		when:        parameter.chartInstall && parameter.certificates == "cert-manager-addon"
		example: parameter: certificates: "cert-manager-addon"
	}
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"external-secrets": {
		label: "Credentials from External Secrets"
		when:  parameter.secretSource == "external-secrets"
		example: parameter: {secretSource: "external-secrets", secretStore: name: "platform", adminCredentials: key: "kargo/admin"}
	}
	"kargo-chart": {
		hidden:    true
		qualifier: "when the addon installs Kargo"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// The release Kargo's install guide is tested on; the definitions alone have no floor.
requirements: [{kubernetes: ">=1.29.0", scenario: "kargo-chart"}]

// cert-manager 3.0.0 is the first installed by helmchart, with its CRDs kept. fluxcd 4.0.0 is the first to run Flux 2.3 or later
// (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or later (OCI sources, server-side apply), external-secrets
// 1.0.0 the first to run External Secrets 2 (external-secrets.io/v1).
dependencies: [
	{name: "cert-manager", version: ">=3.0.0", scenario: "cert-manager"},
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "external-secrets", version: ">=1.0.0", scenario: "external-secrets"},
]
