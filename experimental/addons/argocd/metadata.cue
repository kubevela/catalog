// How upgrades may move. Read by the planner, VelaUX and the docs.
upgrades: {
	version: parameter.version
	chart: {repo: "https://argoproj.github.io/argo-helm", name: "argo-cd"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
