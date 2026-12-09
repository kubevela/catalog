import "vela/test"

_deploy: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	metadata: name: "shop"
	spec: {
		selector: matchLabels: app: "shop"
		template: {
			metadata: labels: app: "shop"
			spec: containers: [{name: "shop", image: "shop:1.4.2", env: [{name: "PORT", value: "8080"}]}]
		}
	}
}

_svc: {
	definition: "datadog/v1alpha1/service"
	context: {name: "shop", namespace: "shop"}
}
_onDeploy: _svc & {workload: _deploy}

_tags: {"tags.datadoghq.com/env": "prod", "tags.datadoghq.com/service": "shop", "tags.datadoghq.com/version": "1.4.2"}

"tags the workload and its pods, and points the container at the agent's sockets": test.#TraitRender & _onDeploy & {
	parameter: {env: "prod", version: "1.4.2"}
	expect: output: {
		metadata: labels: _tags
		spec: template: {
			metadata: labels: {app: "shop"} & _tags
			spec: {
				containers: [{
					name:  "shop"
					image: "shop:1.4.2"
					env: [
						{name: "PORT", value: "8080"},
						{name: "DD_ENV", value: "prod"},
						{name: "DD_SERVICE", value: "shop"},
						{name: "DD_VERSION", value: "1.4.2"},
						{name: "DD_TRACE_AGENT_URL", value: "unix:///var/run/datadog/apm.socket"},
						{name: "DD_DOGSTATSD_URL", value: "unix:///var/run/datadog/dsd.socket"},
					]
					volumeMounts: [{name: "datadog-sockets", mountPath: "/var/run/datadog", readOnly: true}]
				}]
				volumes: [{name: "datadog-sockets", hostPath: {path: "/var/run/datadog", type: "DirectoryOrCreate"}}]
			}
		}
	}
}

"hostIP reaches the agent at the node's address, with no hostPath": test.#TraitRender & _onDeploy & {
	parameter: {env: "prod", version: "1.4.2", agent: "hostIP"}
	expect: output: spec: template: spec: {
		containers: [{
			name: "shop"
			env: [
				{name: "PORT"},
				{name: "DD_ENV"},
				{name: "DD_SERVICE"},
				{name: "DD_VERSION"},
				{name: "DD_AGENT_HOST", valueFrom: fieldRef: fieldPath: "status.hostIP"},
			]
			volumeMounts?: _|_
		}]
		volumes?: _|_
	}
}

"a service name, a container, logs source, tags, mapping and logs injection": test.#TraitRender & _svc & {
	workload: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: "shop"
		spec: template: spec: containers: [{name: "shop", image: "shop:1.4.2"}, {name: "proxy", image: "envoy"}]
	}
	parameter: {
		env:        "staging"
		version:    "1.5.0-rc.1"
		service:    "shop-web"
		container:  "proxy"
		logsSource: "envoy"
		socketPath: "/run/dd"
		tags: {team: "shop", tier: "web"}
		serviceMapping: {redis: "shop-redis"}
		logsInjection: true
	}
	expect: output: spec: template: {
		metadata: {
			labels: "tags.datadoghq.com/service":       "shop-web"
			annotations: "ad.datadoghq.com/proxy.logs": #"[{"source":"envoy","service":"shop-web"}]"#
		}
		spec: containers: [{name: "shop", env?: _|_}, {
			name: "proxy"
			env: [
				{name: "DD_ENV", value: "staging"},
				{name: "DD_SERVICE", value: "shop-web"},
				{name: "DD_VERSION", value: "1.5.0-rc.1"},
				{name: "DD_TRACE_AGENT_URL", value: "unix:///run/dd/apm.socket"},
				{name: "DD_DOGSTATSD_URL", value: "unix:///run/dd/dsd.socket"},
				{name: "DD_TAGS", value: "team:shop,tier:web"},
				{name: "DD_TRACE_SERVICE_MAPPING", value: "redis:shop-redis"},
				{name: "DD_LOGS_INJECTION", value: "true"},
			]
			volumeMounts: [{name: "datadog-sockets", mountPath: "/run/dd"}]
		}]
	}
}

"a CronJob is tagged on its job template's pods": test.#TraitRender & _svc & {
	workload: {
		apiVersion: "batch/v1"
		kind:       "CronJob"
		metadata: name: "shop"
		spec: {
			schedule: "0 * * * *"
			jobTemplate: spec: template: spec: {restartPolicy: "OnFailure", containers: [{name: "shop", image: "shop:1.4.2"}]}
		}
	}
	parameter: {env: "prod", version: "1.4.2"}
	expect: output: {
		metadata: labels: _tags
		spec: jobTemplate: {
			metadata: labels: _tags
			spec: template: {
				metadata: labels: _tags
				spec: containers: [{name: "shop", env: [{name: "DD_ENV"}, {name: "DD_SERVICE"}, {name: "DD_VERSION"}, ...]}]
			}
		}
	}
}

"a StatefulSet is tagged on its pods": test.#TraitRender & _svc & {
	workload: {
		apiVersion: "apps/v1"
		kind:       "StatefulSet"
		metadata: name: "shop"
		spec: {serviceName: "shop", template: spec: containers: [{name: "shop", image: "shop:1.4.2"}]}
	}
	parameter: {env: "prod", version: "1.4.2"}
	expect: output: spec: template: metadata: labels: _tags
}

"a version that isn't a label value is refused": test.#TraitRender & _onDeploy & {
	parameter: {env: "prod", version: "1.4.2+build/7"}
	expect: error: =~"version"
}

"a socket path with a comma is refused": test.#TraitRender & _onDeploy & {
	parameter: {env: "prod", version: "1.4.2", socketPath: "/var/run/a,b"}
	expect: error: =~"socketPath"
}

"reports the service it tagged": test.#ComponentStatus & {
	definition: "fixtures/web"
	context: name: "shop"
	traits: [{definition: "datadog/v1alpha1/service", parameter: {env: "prod", version: "1.4.2"}}]
	expect: traits: "datadog-v1alpha1-service": {
		message: "Tagged for Datadog as service shop, env prod, version 1.4.2"
		details: {service: "shop", env: "prod", version: "1.4.2", agent: "socket"}
	}
}
