worker: {
	type:        "component"
	description: "A worker on the v1alpha1 line."
	labels: "definition.oam.dev/deprecated": "true"
	attributes: workload: type: "deployments.apps"
}
template: {
	output: {apiVersion: "apps/v1", kind: "Deployment"}
	parameter: image: string
}
