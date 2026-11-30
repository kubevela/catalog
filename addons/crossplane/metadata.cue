// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"crossplane-1": {
		label:   "Crossplane 1.x"
		when:    parameter.version =~ "^[^0-9]*1([^0-9]|$)"
		example: parameter: version: "1.20.15"
	}
	"crossplane-2": {
		label:   "Crossplane 2.x or later"
		when:    parameter.version =~ "^[^0-9]*[2-9]([^0-9]|$)"
		example: parameter: version: "^2"
	}
	"crossplane-2-chart": {
		hidden:  true
		label:   "when the addon installs Crossplane 2"
		when:    parameter.chartInstall && parameter.version =~ "^[^0-9]*[2-9]([^0-9]|$)"
		example: parameter: {chartInstall: true, version: "^2"}
	}
}

// The Crossplane 2 chart needs Kubernetes 1.31 or later.
system: conditional: [{kubernetes: ">=1.31.0", scenario: "crossplane-2-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// Lines version our definitions' contract, not Crossplane's majors.
crates: crossplane: lines: [
	{apiVersion: "v1alpha1", scenario: "crossplane-1"},
	{apiVersion: "v2alpha1", scenario: "crossplane-2"},
]

upgrades: {
	version: parameter.version
	chart: {repo: "https://charts.crossplane.io/stable", name: "crossplane"}
	defaults: {major: "deny", skipMinor: "deny", downgrade: "deny", patchDowngrade: "deny"}
	allow: [{
		from:   "~1.20.0"
		to:     "~2.0.0"
		reason: "Crossplane 2 upgrades from 1.20, and the crossplane/v1alpha1 definitions keep working"
	}]
}
