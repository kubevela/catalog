// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// Gitea migrates its database on start and refuses one a newer Gitea wrote, so no move may lower the chart, and with it
// Gitea. Chart 13 rewrites the values the addon maps, so it needs an addon of its own.
upgrades: {
	version: parameter.version
	chart: {repo: "https://dl.gitea.com/charts", name: "gitea"}
	defaults: {downgrade: "deny", patchDowngrade: "deny", major: "deny"}
}
