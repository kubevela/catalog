worker: {
	type:        "component"
	description: "A worker on the v2alpha1 line."
	labels: "definition.oam.dev/deprecated": "false"
	attributes: workload: type: "deployments.apps"
}
template: {
	output: {apiVersion: "apps/v1", kind: "Deployment"}
	parameter: image: string
}
