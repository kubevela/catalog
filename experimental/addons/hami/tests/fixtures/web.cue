// A minimal Deployment component, for the status of a trait that renders no outputs of its own.
web: {
	type: "component"
	attributes: workload: type: "autodetects.core.oam.dev"
}

template: output: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	spec: template: spec: containers: [{name: context.name, image: "serve:1.4"}]
}
