import "vela/test"

// The datadog trait 0.0.6 shipped stays installed, unchanged, so Applications that use it keep rendering.
_old: {
	definition: "../definitions/datadog"
	context: {name: "myapp", namespace: "default"}
}

_deploy: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	metadata: name: "myapp"
	spec: template: spec: containers: [{name: "myapp", image: "me/myapp:1.0.15"}]
}

"the README's simple example renders as it did": test.#TraitRender & _old & {
	workload: _deploy
	parameter: {serviceName: "myService", env: "prod", version: "1.0.15"}
	expect: output: spec: template: {
		metadata?: annotations?: _|_
		spec: {
			containers: [{
				name: "myapp"
				env: [
					{name: "DD_SERVICE", value: "myService"},
					{name: "DD_ENV", value: "prod"},
					{name: "DD_TAGS", value: "env:prod"},
					{name: "DD_VERSION", value: "1.0.15"},
				]
				volumeMounts: [{name: "datadog", mountPath: "/var/run/datadog"}]
			}]
			volumes: [{name: "datadog", hostPath: path: "/var/run/datadog"}]
		}
	}
}

"the README's comprehensive example renders as it did": test.#TraitRender & _old & {
	workload: _deploy
	parameter: {
		serviceName:                     "myService"
		env:                             "dev"
		version:                         "1.0.17"
		source:                          "csharp"
		hostMountPath:                   "/var/run/custom-datadog"
		mountPath:                       "/usr/var/run/datadog"
		volumeName:                      "customdatadog"
		autoDependencyMap:               true
		autoDependencies:                "http-client,sql-server,firestore"
		logDirectSubmissionIntegrations: "Serilog"
	}
	expect: output: {
		metadata: annotations: "ad.datadoghq.com/myapp.logs": #"[{"source": "csharp"}]"#
		spec: template: {
			metadata: annotations: "ad.datadoghq.com/myapp.logs": #"[{"source": "csharp"}]"#
			spec: {
				containers: [{
					env: [
						{name: "DD_SERVICE", value: "myService"},
						{name: "DD_ENV", value: "dev"},
						{name: "DD_TAGS", value: "env:dev"},
						{name: "DD_VERSION", value: "1.0.17"},
						{name: "DD_TRACE_SERVICE_MAPPING", value: "http-client:myService-dependency,sql-server:myService-dependency,firestore:myService-dependency"},
						{name: "DD_LOGS_DIRECT_SUBMISSION_INTEGRATIONS", value: "Serilog"},
						{name: "DD_LOGS_INJECTION", value: "true"},
						{name: "DD_LOGS_DIRECT_SUBMISSION_SOURCE", value: "csharp"},
					]
					volumeMounts: [{name: "customdatadog", mountPath: "/usr/var/run/datadog"}]
				}]
				volumes: [{name: "customdatadog", hostPath: path: "/var/run/custom-datadog"}]
			}
		}
	}
}

"a CronJob gets it on the job template's pods": test.#TraitRender & _old & {
	workload: {
		apiVersion: "batch/v1"
		kind:       "CronJob"
		metadata: name: "myapp"
		spec: {
			schedule: "0 * * * *"
			jobTemplate: spec: template: spec: {restartPolicy: "OnFailure", containers: [{name: "myapp", image: "me/myapp:1.0.15"}]}
		}
	}
	parameter: {serviceName: "myService", env: "prod", version: "1.0.15", logDirectSubmissionIntegrations: "Serilog", logDirectSubmissionMinLevel: "Information"}
	expect: output: spec: jobTemplate: spec: template: spec: {
		containers: [{env: [_, _, _, _, {name: "DD_LOGS_DIRECT_SUBMISSION_INTEGRATIONS"}, {name: "DD_LOGS_INJECTION"}, {name: "DD_LOGS_DIRECT_SUBMISSION_MINIMUM_LEVEL", value: "Information"}]}]
		volumes: [{name: "datadog"}]
	}
}

"a StatefulSet gets it on its pods": test.#TraitRender & _old & {
	workload: {
		apiVersion: "apps/v1"
		kind:       "StatefulSet"
		metadata: name: "myapp"
		spec: {serviceName: "myapp", template: spec: containers: [{name: "myapp", image: "me/myapp:1.0.15"}]}
	}
	parameter: {serviceName: "myService", env: "prod", version: "1.0.15"}
	expect: output: spec: template: spec: containers: [{env: [{name: "DD_SERVICE"}, {name: "DD_ENV"}, {name: "DD_TAGS"}, {name: "DD_VERSION"}]}]
}
