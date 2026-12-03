// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: flux: {
	label: "Installed with Flux"
	when:  parameter.chartInstall && parameter.installWith == "flux"
	example: parameter: installWith: "flux"
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2).
dependencies: [{name: "fluxcd", version: ">=4.0.0", scenario: "flux"}]

upgrades: {
	version: parameter.version
	chart: {repo: "https://argoproj.github.io/argo-helm", name: "argo-cd"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
