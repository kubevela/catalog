import "vela/test"

_rgd: {
	definition: "../crates/kro/v1alpha1/definitions/rgd"
	context: {name: "web-app", namespace: "platform"}
}

// A small RGD: a Deployment and a Service behind a WebApp API.
_webApp: {
	schema: {
		kind: "WebApp"
		spec: {name: "string", image: "string | default=nginx", replicas: "integer | default=1 minimum=1"}
		status: availableReplicas: "${deployment.status.availableReplicas}"
	}
	resources: [{
		id: "deployment"
		template: {
			apiVersion: "apps/v1"
			kind:       "Deployment"
			metadata: name: "${schema.spec.name}"
			spec: replicas: "${schema.spec.replicas}"
		}
		readyWhen: ["${deployment.status.availableReplicas == deployment.spec.replicas}"]
	}, {
		id: "service"
		template: {apiVersion: "v1", kind: "Service", metadata: name: "${schema.spec.name}"}
		includeWhen: ["${schema.spec.replicas > 0}"]
	}]
}

"an RGD for a new namespaced kro.run/v1alpha1 kind, with its resources as written": test.#ComponentRender & _rgd & {
	parameter: _webApp
	expect: output: {
		apiVersion: "kro.run/v1alpha1"
		kind:       "ResourceGraphDefinition"
		metadata: name: "web-app"
		spec: {
			schema: {
				apiVersion: "v1alpha1"
				kind:       "WebApp"
				group:      "kro.run"
				scope:      "Namespaced"
				spec: {name: "string", image: "string | default=nginx", replicas: "integer | default=1 minimum=1"}
				status: availableReplicas: "${deployment.status.availableReplicas}"
				types?:      _|_
				plural?:     _|_
				shortNames?: _|_
				categories?: _|_
			}
			resources: [{
				id: "deployment"
				template: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "${schema.spec.name}", spec: replicas: "${schema.spec.replicas}"}
				readyWhen: ["${deployment.status.availableReplicas == deployment.spec.replicas}"]
				includeWhen?: _|_
				forEach?:     _|_
				externalRef?: _|_
			}, {
				id: "service"
				template: {apiVersion: "v1", kind: "Service", metadata: name: "${schema.spec.name}"}
				includeWhen: ["${schema.spec.replicas > 0}"]
				readyWhen?: _|_
			}] @exact()
		}
	}
}

"the API's group, version, scope, names and types as given": test.#ComponentRender & _rgd & {
	parameter: _webApp & {schema: {
		apiVersion: "v1beta1"
		group:      "platform.example.com"
		scope:      "Cluster"
		plural:     "webapps"
		shortNames: ["wa"]
		categories: ["platform"]
		types: Port: {name: "string", port: "integer"}
	}}
	expect: output: spec: schema: {
		apiVersion: "v1beta1"
		group:      "platform.example.com"
		scope:      "Cluster"
		plural:     "webapps"
		shortNames: ["wa"]
		categories: ["platform"]
		types: Port: {name: "string", port: "integer"}
	}
}

"a resource read from the cluster, and a collection from forEach": test.#ComponentRender & _rgd & {
	parameter: {
		schema: {kind: "Fleet", spec: regions: "[]string"}
		resources: [{
			id: "config"
			externalRef: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "platform-defaults", namespace: "platform"}}
		}, {
			id: "workers"
			forEach: [{region: "${schema.spec.regions}"}]
			template: {apiVersion: "v1", kind: "ConfigMap", metadata: name: "worker-${region}"}
		}, {
			id: "nodes"
			externalRef: {apiVersion: "v1", kind: "Node", metadata: selector: matchLabels: pool: "workers"}
		}]
	}
	expect: output: spec: {
		resources: [{
			id: "config"
			externalRef: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "platform-defaults", namespace: "platform"}}
			template?: _|_
		}, {
			id: "workers"
			forEach: [{region: "${schema.spec.regions}"}]
			template: metadata: name: "worker-${region}"
		}, {
			id: "nodes"
			externalRef: metadata: {selector: matchLabels: pool: "workers", name?: _|_}
		}] @exact()
	}
}

"refuses a resource with neither a template nor an externalRef": test.#ComponentRender & _rgd & {
	parameter: {schema: kind: "WebApp", resources: [{id: "deployment"}]}
	expect: error: =~"parameter.resources.0: incomplete value"
}

"refuses a resource with both a template and an externalRef": test.#ComponentRender & _rgd & {
	parameter: {schema: kind: "WebApp", resources: [{id: "config", template: {kind: "ConfigMap"}, externalRef: {apiVersion: "v1", kind: "ConfigMap", metadata: name: "x"}}]}
	expect: error: =~"parameter.resources.0.externalRef: field not allowed"
}

"refuses an externalRef with neither a name nor a selector": test.#ComponentRender & _rgd & {
	parameter: {schema: kind: "WebApp", resources: [{id: "config", externalRef: {apiVersion: "v1", kind: "ConfigMap", metadata: namespace: "platform"}}]}
	expect: error: =~"parameter.resources.0.externalRef.metadata: incomplete value"
}

"refuses an externalRef with both a name and a selector": test.#ComponentRender & _rgd & {
	parameter: {schema: kind: "WebApp", resources: [{id: "config", externalRef: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "x", selector: matchLabels: app: "x"}}}]}
	expect: error: =~"parameter.resources.0.externalRef.metadata.selector: field not allowed"
}

"refuses two resources with one id": test.#ComponentRender & _rgd & {
	parameter: {schema: kind: "WebApp", resources: [{id: "app", template: {kind: "ConfigMap"}}, {id: "app", template: {kind: "Secret"}}]}
	expect: error: =~"resource id app is used twice"
}

"refuses an id CEL can't name": test.#ComponentRender & _rgd & {
	parameter: {schema: kind: "WebApp", resources: [{id: "my-app", template: {kind: "ConfigMap"}}]}
	expect: error: =~"my-app"
}

"refuses a kind that isn't PascalCase": test.#ComponentRender & _rgd & {
	parameter: {schema: kind: "webApp", resources: []}
	expect: error: =~"webApp"
}

"refuses a version Kubernetes wouldn't serve": test.#ComponentRender & _rgd & {
	parameter: {schema: {kind: "WebApp", apiVersion: "1.0"}, resources: []}
	expect: error: =~"1\\.0"
}

"healthy once Active and Ready, naming the API it made and its resource count": test.#ComponentStatus & _rgd & {
	parameter: _webApp
	observed: output: status: {
		state: "Active"
		conditions: [
			{type: "GraphAccepted", status: "True"},
			{type: "GraphRevisionsResolved", status: "True"},
			{type: "KindReady", status: "True"},
			{type: "ControllerReady", status: "True"},
			{type: "Ready", status: "True"},
		]
	}
	expect: {healthy: true, message: "Active", details: {api: "kro.run/v1alpha1, WebApp", resources: "2"}}
}

"not healthy while the graph is refused, saying why": test.#ComponentStatus & _rgd & {
	parameter: _webApp
	observed: output: status: {
		state: "Inactive"
		conditions: [
			{type: "GraphAccepted", status: "False", reason: "InvalidResourceGraph", message: "resource deployment: unknown field spec.replica"},
			{type: "Ready", status: "False", reason: "InvalidResourceGraph", message: "graph not accepted"},
		]
	}
	expect: {healthy: false, message: "GraphAccepted: resource deployment: unknown field spec.replica"}
}

"not healthy while the kind's CRD is established, by reason where there is no message": test.#ComponentStatus & _rgd & {
	parameter: _webApp
	observed: output: status: {
		state: "Active"
		conditions: [{type: "GraphAccepted", status: "True"}, {type: "KindReady", status: "Unknown", reason: "Pending"}]
	}
	expect: {healthy: false, message: "KindReady: Pending"}
}

"waiting before kro reports": test.#ComponentStatus & _rgd & {
	parameter: _webApp
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for kro"}
}

"no aggregation role unless asked": test.#ComponentRender & _rgd & {
	parameter: _webApp & {schema: plural: "webapps"}
	expect: outputs: "aggregation-role"?: _|_
}

"an aggregation role for the RGD's own kind and its status, labelled for kro's aggregation": test.#ComponentRender & _rgd & {
	parameter: _webApp & {
		schema: {group: "platform.example.com", plural: "webapps"}
		aggregationRole: true
	}
	expect: outputs: "aggregation-role": {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRole"
		metadata: {
			name: "kro:controller:webapps.platform.example.com"
			labels: "rbac.kro.run/aggregate-to-controller": "true"
		}
		rules: [{
			apiGroups: ["platform.example.com"]
			resources: ["webapps", "webapps/status"]
			verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
		}] @exact()
	}
}

"refuses an aggregation role without schema.plural, which kro would derive": test.#ComponentRender & _rgd & {
	parameter: _webApp & {aggregationRole: true}
	expect: error: =~"aggregationRole needs schema.plural"
}
