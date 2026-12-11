package main

// One 0.x chart: the shared install's version checks treat each 0.x minor as a major. It may run a step once the
// chart is up, or place the chart's wait itself.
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
	if parameter.afterReady {
		ready: after: [{name: "zero-up", type: "suspend", properties: duration: "1s"}]
	}
	if parameter.placeWait {
		ready: wait: false
		deploySteps: [{name: "deploy-zero", type: "deploy", properties: policies: ["zero-here"]},
			for s in (ready.waitOn & {name: "ready-zero", policies: ["zero-here"]}).steps {
				s
				if: "status[\"deploy-zero\"].succeeded"
			}]
	}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}]
	}
}
