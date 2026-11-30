// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"namespace-issuers": {
		label:       "A default issuer per namespace"
		description: "A namespace names its issuer in an annotation, and the certificate trait uses it"
		when:        parameter.namespaceIssuers
		example: parameter: namespaceIssuers: true
	}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// The default issuer is a global Application-scoped policy, which vela-core runs only with both gates on.
system: conditional: [{featureGates: ["EnableApplicationScopedPolicies", "EnableGlobalPolicies"], scenario: "namespace-issuers"}]

// A plain definition is named by its object name.
definitions: [{name: "cert-manager-default-issuer", scenario: "namespace-issuers"}]

upgrades: {
	version: parameter.version
	chart: {repo: "https://charts.jetstack.io", name: "cert-manager"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
