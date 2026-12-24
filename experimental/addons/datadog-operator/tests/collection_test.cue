import "vela/test"

_base: {
	definition: "datadog-operator/v1alpha1/collection"
	context: {name: "shop", namespace: "shop"}
}

_coll: _base & {
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop", spec: template: spec: containers: [{name: "shop", image: "shop"}]}
}

"keeps the workload's logs out of Datadog": test.#TraitRender & _coll & {
	parameter: logs: false
	expect: output: spec: template: metadata: {
		annotations: {"ad.datadoghq.com/logs_exclude": "true"} @exact()
	}
}

"keeps its metrics out, logs still collected": test.#TraitRender & _coll & {
	parameter: metrics: false
	expect: output: spec: template: metadata: {
		annotations: {"ad.datadoghq.com/metrics_exclude": "true"} @exact()
	}
}

"per container, beside the pod's own settings": test.#TraitRender & _coll & {
	parameter: containers: [{name: "proxy", logs: false}, {name: "sidecar", metrics: false, tags: {role: "sidecar"}}]
	expect: output: spec: template: metadata: {
		annotations: {
			"ad.datadoghq.com/proxy.logs_exclude":      "true"
			"ad.datadoghq.com/sidecar.metrics_exclude": "true"
			"ad.datadoghq.com/sidecar.tags":            #"{"role":"sidecar"}"#
		} @exact()
	}
}

"tags every metric, log and trace from the pods": test.#TraitRender & _coll & {
	parameter: tags: {team: "shop", pod_ip: "%%host%%"}
	expect: output: spec: template: metadata: annotations: "ad.datadoghq.com/tags": #"{"pod_ip":"%%host%%","team":"shop"}"#
}

"how pods reach the agent, as the admission controller's label": test.#TraitRender & _coll & {
	parameter: configMode: "socket"
	expect: output: spec: template: metadata: {
		labels: {"admission.datadoghq.com/config.mode": "socket"} @exact()
		annotations?: _|_
	}
}

"nothing written with the defaults": test.#TraitRender & _coll & {
	parameter: {}
	expect: output: spec: template: metadata?: {
		annotations?: _|_
		labels?:      _|_
	}
}

"a CronJob's pods, through its job template": test.#TraitRender & _base & {
	workload: {apiVersion: "batch/v1", kind: "CronJob", metadata: name: "shop", spec: {schedule: "0 * * * *", jobTemplate: spec: template: spec: containers: [{name: "shop", image: "shop"}]}}
	parameter: logs: false
	expect: output: spec: {
		jobTemplate: spec: template: metadata: annotations: "ad.datadoghq.com/logs_exclude": "true"
		template?: _|_
	}
}

"refuses a container named twice": test.#TraitRender & _coll & {
	parameter: containers: [{name: "proxy", logs: false}, {name: "proxy", metrics: false}]
	expect: error: =~"container proxy is named twice"
}

"refuses a config mode the admission controller doesn't have": test.#TraitRender & _coll & {
	parameter: configMode: "hostport"
	expect: error: =~"hostport"
}

"says what it keeps out": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "shop", namespace: "shop"}
	parameter: image: "shop:1.4.2"
	traits: [{definition: "datadog-operator/v1alpha1/collection", parameter: {logs: false, containers: [{name: "proxy", metrics: false}]}}]
	expect: traits: "datadog-operator-v1alpha1-collection": {
		healthy: true
		message: "Logs not collected; container proxy: metrics not collected"
		details: {logs: "false", metrics: "true"}
	}
}

"says it collects everything, and its tags": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "shop", namespace: "shop"}
	parameter: image: "shop:1.4.2"
	traits: [{definition: "datadog-operator/v1alpha1/collection", parameter: tags: team: "shop"}]
	expect: traits: "datadog-operator-v1alpha1-collection": {healthy: true, message: "Logs and metrics collected, tagged team"}
}
