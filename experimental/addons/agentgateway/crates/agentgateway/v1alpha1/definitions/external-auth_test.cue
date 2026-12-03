import "vela/test"

_gw: {
	definition: "external-auth"
	context: name: "ai-gateway"
	workload: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "Gateway"
		metadata: name: "ai-gateway"
	}
}

"every request on the gateway is checked with a gRPC authorization service": test.#TraitRender & _gw & {
	parameter: service: {name: "opa", port: 9191}
	expect: outputs: "external-auth": {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayPolicy"
		metadata: name: "ai-gateway-external-auth"
		spec: {
			targetRefs: [{group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}]
			traffic: extAuth: {
				backendRef: {name: "opa", port: 9191, namespace?: _|_}
				grpc: {}
				http?: _|_
				failureMode: "FailClosed"
				forwardBody?: _|_
			}
		}
	}
}

"every optional knob: HTTP service in another namespace, path, headers, body, fail open, one route": test.#TraitRender & _gw & {
	parameter: {
		service: {name: "authz", namespace: "security", port: 8080}
		protocol: "http"
		path:     "/check"
		forwardHeaders: ["x-team"]
		returnHeaders: ["x-user"]
		sendBodyBytes: 4096
		failOpen:      true
		route:         "tools"
	}
	expect: outputs: "external-auth": spec: {
		targetRefs: [{group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "tools"}]
		traffic: extAuth: {
			backendRef: {name: "authz", namespace: "security", port: 8080}
			http: {
				path: "\"/check\""
				allowedRequestHeaders: ["x-team"]
				allowedResponseHeaders: ["x-user"]
			}
			grpc?: _|_
			failureMode: "FailOpen"
			forwardBody: maxSize: 4096
		}
	}
}

"healthy once the gateway has attached the policy": test.#TraitStatus & _gw & {
	parameter: service: {name: "opa", port: 9191}
	observed: outputs: "external-auth": status: ancestors: [{
		ancestorRef: {group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}
		controllerName: "agentgateway.dev/agentgateway"
		conditions: [{type: "Attached", status: "True", reason: "Attached", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"}]
	}]
	expect: {
		healthy: true
		message: "Every request is checked with opa:9191"
	}
}

"not healthy while the policy is attached to nothing": test.#TraitStatus & _gw & {
	parameter: service: {name: "opa", port: 9191}
	expect: {
		healthy: false
		message: =~"^The check is not in force yet"
	}
}

"a quote in the path stays inside its string": test.#TraitRender & _gw & {
	parameter: {
		service: {name: "authz", port: 8080}
		protocol: "http"
		path:     "/a\"b"
	}
	expect: outputs: "external-auth": spec: traffic: extAuth: http: path: "\"/a\\\"b\""
}

"on a gateway the check cannot be replaced by an endpoint's own": test.#TraitRender & _gw & {
	parameter: service: {name: "opa", port: 9191}
	expect: outputs: "external-auth": spec: strategy: inheritance: "Override"
}

"enforce: false, or one route, leaves it as a default": test.#TraitRender & _gw & {
	parameter: {
		service: {name: "opa", port: 9191}
		enforce: false
	}
	expect: outputs: "external-auth": spec: strategy?: _|_
}

"on one route there is nothing below it to enforce on": test.#TraitRender & _gw & {
	parameter: {
		service: {name: "opa", port: 9191}
		route: "tools"
	}
	expect: outputs: "external-auth": spec: strategy?: _|_
}

"on a component that is not a gateway it covers that component's own endpoint": test.#TraitRender & {
	definition: "external-auth"
	context: name: "openai"
	workload: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayBackend"
		metadata: name: "openai"
	}
	parameter: {service: {name: "opa", port: 9191}}
	expect: outputs: "external-auth": spec: {
		targetRefs: [{group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "openai"}]
		strategy?: _|_
	}
}

"gateway names another gateway to cover": test.#TraitRender & {
	definition: "external-auth"
	context: name: "openai"
	workload: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayBackend"
		metadata: name: "openai"
	}
	parameter: {service: {name: "opa", port: 9191}, gateway: "ai-gateway"}
	expect: outputs: "external-auth": spec: {
		targetRefs: [{kind: "Gateway", name: "ai-gateway"}]
		strategy: inheritance: "Override"
	}
}

"gateway and route together are refused": test.#TraitRender & _gw & {
	parameter: {service: {name: "opa", port: 9191}, gateway: "ai-gateway", route: "tools"}
	expect: error: _
}

"listener covers one listener of the gateway, such as the one for callers with tokens": test.#TraitRender & _gw & {
	parameter: {service: {name: "opa", port: 9191}, listener: "http"}
	expect: outputs: "external-auth": spec: targetRefs: [{group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway", sectionName: "http"}]
}

"without listener the whole gateway is covered": test.#TraitRender & _gw & {
	parameter: {service: {name: "opa", port: 9191}}
	expect: outputs: "external-auth": spec: targetRefs: [{sectionName?: _|_}]
}

"listener with route is refused": test.#TraitRender & _gw & {
	parameter: {service: {name: "opa", port: 9191}, listener: "http", route: "tools"}
	expect: error: _
}
