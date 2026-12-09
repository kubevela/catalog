import "vela/test"

_instance: {
	definition: "../crates/kro/v1alpha1/definitions/instance"
	context: {name: "shop", namespace: "web"}
}

"an instance of a kind an RGD made, with its spec as written": test.#ComponentRender & _instance & {
	parameter: {
		apiVersion: "kro.run/v1alpha1"
		kind:       "WebApp"
		spec: {name: "shop", image: "nginx:1.29", replicas: 2}
	}
	expect: output: {
		apiVersion: "kro.run/v1alpha1"
		kind:       "WebApp"
		metadata: name: "shop"
		spec: {name: "shop", image: "nginx:1.29", replicas: 2}
	}
}

"an instance of a kind whose schema has defaults for everything takes no spec": test.#ComponentRender & _instance & {
	parameter: {apiVersion: "platform.example.com/v1beta1", kind: "Fleet"}
	expect: output: {
		apiVersion: "platform.example.com/v1beta1"
		kind:       "Fleet"
		spec?:      _|_
	}
}

"refuses an apiVersion with no group, which no RGD makes": test.#ComponentRender & _instance & {
	parameter: {apiVersion: "v1", kind: "ConfigMap"}
	expect: error: =~"\"v1\""
}

"refuses an instance without its kind": test.#ComponentRender & _instance & {
	parameter: apiVersion: "kro.run/v1alpha1"
	expect: error:         =~"kind"
}

"healthy once ACTIVE and Ready, naming its RGD": test.#ComponentStatus & _instance & {
	parameter: {apiVersion: "kro.run/v1alpha1", kind: "WebApp"}
	observed: output: {
		metadata: labels: "kro.run/resource-graph-definition-name": "web-app"
		status: {
			state: "ACTIVE"
			conditions: [
				{type: "InstanceManaged", status: "True"},
				{type: "GraphResolved", status: "True"},
				{type: "ResourcesReady", status: "True"},
				{type: "Ready", status: "True"},
			]
		}
	}
	expect: {healthy: true, message: "Active", details: {state: "ACTIVE", graph: "web-app"}}
}

"healthy when ACTIVE with the RGD author's own conditions, which leave out Ready": test.#ComponentStatus & _instance & {
	parameter: {apiVersion: "kro.run/v1alpha1", kind: "WebApp"}
	observed: output: status: {state: "ACTIVE", conditions: [{type: "AppReady", status: "True"}]}
	expect: {healthy: true, message: "Active"}
}

"not healthy while its resources aren't ready, saying which condition holds it": test.#ComponentStatus & _instance & {
	parameter: {apiVersion: "kro.run/v1alpha1", kind: "WebApp"}
	observed: output: status: {
		state: "IN_PROGRESS"
		conditions: [
			{type: "InstanceManaged", status: "True"},
			{type: "ResourcesReady", status: "False", reason: "NotReady", message: "waiting for deployment to be ready"},
			{type: "Ready", status: "False", reason: "NotReady", message: "resources not ready"},
		]
	}
	expect: {healthy: false, message: "Ready: resources not ready", details: state: "IN_PROGRESS"}
}

"not healthy when the author's Ready is False, though kro calls it ACTIVE": test.#ComponentStatus & _instance & {
	parameter: {apiVersion: "kro.run/v1alpha1", kind: "WebApp"}
	observed: output: status: {state: "ACTIVE", conditions: [{type: "Ready", status: "False", reason: "NoReplicas"}]}
	expect: {healthy: false, message: "Ready: NoReplicas"}
}

"not healthy in ERROR, by state where no condition says why": test.#ComponentStatus & _instance & {
	parameter: {apiVersion: "kro.run/v1alpha1", kind: "WebApp"}
	observed: output: status: state: "ERROR"
	expect: {healthy: false, message: "ERROR"}
}

"waiting before kro reports": test.#ComponentStatus & _instance & {
	parameter: {apiVersion: "kro.run/v1alpha1", kind: "WebApp"}
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for kro"}
}
