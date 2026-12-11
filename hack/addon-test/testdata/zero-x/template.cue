package main

// One 0.x chart: the shared install's version checks treat each 0.x minor as a major.
_install: {
	name:      "zero"
	namespace: "zero"
	chart: {
		source:     "zero"
		repoURL:    "https://charts.example.com"
		version:    parameter.version
		minVersion: "0.10.0"
		majors: [0]
	}
	values: {}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}]
	}
}
