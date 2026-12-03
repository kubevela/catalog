import "vela/test"

_service: {
	definition: "datadog-operator/v1alpha1/service"
	context: {name: "shop", namespace: "shop"}
	workload: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: "shop"
		spec: template: {
			metadata: labels: app: "shop"
			spec: containers: [{name: "shop", image: "shop:1.4.2"}]
		}
	}
}

_tags: {
	"tags.datadoghq.com/env":     "prod"
	"tags.datadoghq.com/service": "shop"
	"tags.datadoghq.com/version": "1.4.2"
}

"unified service tags on the workload and its pods, which the admission controller turns into DD_ variables": test.#TraitRender & _service & {
	parameter: {env: "prod", version: "1.4.2"}
	expect: output: {
		metadata: labels: _tags
		spec: template: {
			metadata: {
				labels: _tags & {app: "shop", "admission.datadoghq.com/enabled": "true"} @exact()
				annotations?: _|_
			}
			spec: containers: [{name: "shop", env?: _|_, volumeMounts?: _|_}]
		}
	}
}

"a service name other than the component's": test.#TraitRender & _service & {
	parameter: {env: "prod", version: "1.4.2", service: "storefront"}
	expect: output: spec: template: metadata: labels: "tags.datadoghq.com/service": "storefront"
}

"a language injects Datadog's tracing library, at the version given": test.#TraitRender & _service & {
	parameter: {env: "prod", version: "1.4.2", language: "java", libraryVersion: "v1"}
	expect: output: spec: template: metadata: {
		annotations: {"admission.datadoghq.com/java-lib.version": "v1"} @exact()
	}
}

"the library is the latest by default": test.#TraitRender & _service & {
	parameter: {env: "prod", version: "1.4.2", language: "python"}
	expect: output: spec: template: metadata: annotations: "admission.datadoghq.com/python-lib.version": "latest"
}

"logsSource names the source of the component's container's logs": test.#TraitRender & _service & {
	parameter: {env: "prod", version: "1.4.2", logsSource: "nginx"}
	expect: output: spec: template: metadata: annotations: "ad.datadoghq.com/shop.logs": "[{\"source\":\"nginx\",\"service\":\"shop\"}]"
}

"admission false leaves the pods to the agent's own settings": test.#TraitRender & _service & {
	parameter: {env: "prod", version: "1.4.2", admission: false}
	expect: output: spec: template: metadata: labels: "admission.datadoghq.com/enabled": "false"
}

"a CronJob's job pods are tagged too": test.#TraitRender & {
	definition: "datadog-operator/v1alpha1/service"
	context: {name: "shop", namespace: "shop"}
	workload: {
		apiVersion: "batch/v1"
		kind:       "CronJob"
		metadata: name: "shop"
		spec: jobTemplate: spec: template: spec: containers: [{name: "shop", image: "shop:1.4.2"}]
	}
	parameter: {env: "prod", version: "1.4.2", language: "js"}
	expect: output: spec: jobTemplate: {
		metadata: labels: _tags
		spec: template: metadata: {
			labels: _tags & {"admission.datadoghq.com/enabled": "true"}
			annotations: "admission.datadoghq.com/js-lib.version": "latest"
		}
	}
}

"refuses a language Datadog doesn't inject": test.#TraitRender & _service & {
	parameter: {env: "prod", version: "1.4.2", language: "go"}
	expect: error: =~"go"
}

"refuses a version Kubernetes can't hold as a label": test.#TraitRender & _service & {
	parameter: {env: "prod", version: "1.4.2 (beta)"}
	expect: error: =~#"invalid value "1.4.2 \(beta\)""#
}

"says how the component is tagged, its health left to the component": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "shop", namespace: "shop"}
	parameter: image: "shop:1.4.2"
	traits: [{definition: "datadog-operator/v1alpha1/service", parameter: {env: "prod", version: "1.4.2"}}]
	expect: traits: "datadog-operator-v1alpha1-service": {
		healthy: true
		message: "Tagged for Datadog as service shop, env prod, version 1.4.2"
		details: {service: "shop", env: "prod", version: "1.4.2"}
	}
}
