// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	agent: {
		label:       "Datadog Agent"
		description: "A DatadogAgent made from the addon's parameters, which the operator runs as the node agent and the Cluster Agent"
		when:        parameter.chartInstall && parameter.agent
		example: parameter: agent: true
	}
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"operator-chart": {
		hidden:    true
		qualifier: "when the addon installs the Datadog Operator"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// The operator's own floor; the definitions alone have none.
requirements: [{kubernetes: ">=1.20.0", scenario: "operator-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// Datadog publishes a minor every few weeks, so skipping minors is allowed.
upgrades: {
	version: parameter.version
	chart: {repo: "https://helm.datadoghq.com", name: "datadog-operator"}
	defaults: {major: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
