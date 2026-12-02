// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: gitops: {
	label:       "Kustomize and image automation"
	description: "The kustomize, notification and image controllers, and the definitions that need them"
	when:        !parameter.onlyHelmComponents
	example: parameter: onlyHelmComponents: false
}

// Applications name the crate's definitions as fluxcd/v1alpha1/<name>; a plain definition by its object name.
definitions: [
	{name: "fluxcd/v1alpha1/kustomization", scenario: "gitops"},
	{name: "fluxcd/v1alpha1/image-repository", scenario: "gitops"},
	{name: "fluxcd/v1alpha1/image-policy", scenario: "gitops"},
	{name: "fluxcd/v1alpha1/image-update-automation", scenario: "gitops"},
	{name: "kustomize", scenario: "gitops"},
	{name: "kustomize-patch", scenario: "gitops"},
	{name: "kustomize-json-patch", scenario: "gitops"},
	{name: "kustomize-strategy-merge", scenario: "gitops"},
]

upgrades: {
	version: parameter.version
	chart: {repo: "https://fluxcd-community.github.io/helm-charts", name: "flux2"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
