// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: gitops: {
	label:       "Kustomize and image automation"
	description: "The kustomize, notification and image controllers, and the definitions that need them"
	when:        !parameter.onlyHelmComponents
	example: parameter: onlyHelmComponents: false
}
scenarios: notifications: {
	label:       "Notifications"
	description: "The notification controller's providers, alerts and webhook receivers"
	when:        !parameter.onlyHelmComponents && parameter.notifications
	example: parameter: {onlyHelmComponents: false, notifications: true}
}
scenarios: "source-watcher": {
	label:       "Source watcher"
	description: "The source watcher, and the definition for the artifacts it composes"
	when:        parameter.sourceWatcher
	example: parameter: sourceWatcher: true
}
scenarios: argo: {
	label: "Installed with Argo CD"
	when:  parameter.chartInstall && parameter.installWith == "argo"
	example: parameter: installWith: "argo"
}
scenarios: "flux-chart": {
	hidden:    true
	qualifier: "when the addon installs Flux"
	when:      parameter.chartInstall
	example: parameter: chartInstall: true
}

// The oldest Kubernetes Flux 2.10 supports, from its release notes; the definitions alone need none beyond KubeVela's.
requirements: [{kubernetes: ">=1.35.2", scenario: "flux-chart"}]

// argocd 1.0.0 is the first to run Argo CD 3.1 or later (OCI sources, server-side apply).
dependencies: [{name: "argocd", version: ">=1.0.0", scenario: "argo"}]

// Applications name the crate's definitions as fluxcd/v1alpha1/<name>; a plain definition by its object name.
definitions: [
	{name: "fluxcd/v1alpha1/kustomization", scenario: "gitops"},
	{name: "fluxcd/v1alpha1/image-repository", scenario: "gitops"},
	{name: "fluxcd/v1alpha1/image-policy", scenario: "gitops"},
	{name: "fluxcd/v1alpha1/image-update-automation", scenario: "gitops"},
	{name: "fluxcd/v1alpha1/provider", scenario: "notifications"},
	{name: "fluxcd/v1alpha1/alert", scenario: "notifications"},
	{name: "fluxcd/v1alpha1/receiver", scenario: "notifications"},
	{name: "fluxcd/v1alpha1/artifact-generator", scenario: "source-watcher"},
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
