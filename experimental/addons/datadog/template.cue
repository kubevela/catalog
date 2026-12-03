package main

// Nothing runs in the cluster: the addon ships definitions, the crate and a config template.
output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: components: []
}
