// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"http-addon": {
		label:       "The HTTP add-on"
		description: "KEDA's HTTP add-on scales HTTP services on their traffic, down to zero and back, with the http-autoscaler trait"
		when:        parameter.chartInstall && parameter.httpAddon
		example: parameter: httpAddon: true
	}
	// KEDA's support matrix gives each minor its own Kubernetes floor. A range is read by the minor it starts at.
	"keda-2-21": {
		hidden:    true
		qualifier: "when the addon installs KEDA 2.21 or later"
		when:      parameter.chartInstall && parameter.version !~ "^[~^>= ]*v?2\\.20(\\.|$| )"
		example: parameter: version: "2.21.1"
	}
	"keda-2-20": {
		hidden:    true
		qualifier: "when the addon installs KEDA 2.20"
		when:      parameter.chartInstall && parameter.version =~ "^[~^>= ]*v?2\\.20(\\.|$| )"
		example: parameter: version: "2.20.2"
	}
}

requirements: [
	{kubernetes: ">=1.34.0", scenario: "keda-2-21"},
	{kubernetes: ">=1.33.0", scenario: "keda-2-20"},
]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

upgrades: {
	version: parameter.version
	chart: {repo: "https://kedacore.github.io/charts", name: "keda"}
	defaults: {major: "deny", downgrade: "deny", patchDowngrade: "deny"}
	breaking: [{
		name:    "token-audiences-2-21"
		from:    "<2.21.0"
		to:      ">=2.21.0"
		message: "KEDA 2.21 enforces service account token audiences: a TriggerAuthentication using Vault's Kubernetes auth or boundServiceAccountToken needs an audience KEDA approves. See https://keda.sh/docs/2.21/migration/#service-account-token-audiences"
	}]
}
