import "vela/test"

_route: {
	definition: "../crates/envoy-gateway/v1alpha1/definitions/http-route"
	context: {name: "shop", namespace: "web"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop"}
}

"routes / to the component's Service": test.#TraitRender & _route & {
	parameter: {gateway: "public", rules: [{port: 8080}]}
	expect: outputs: route: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "HTTPRoute"
		metadata: name: "shop"
		spec: {
			parentRefs: [{name: "public", namespace?: _|_, sectionName?: _|_}] @exact()
			hostnames?: _|_
			rules: [{matches: [{path: {type: "PathPrefix", value: "/"}}], backendRefs: [{name: "shop", port: 8080}]}] @exact()
		}
	}
}

"a Gateway in another namespace, one listener, host names, and two paths": test.#TraitRender & _route & {
	parameter: {
		gateway:          "public"
		gatewayNamespace: "gateways"
		listener:         "https"
		hostnames: ["shop.example.com"]
		rules: [{path: "/api", port: 9000, service: "shop-api"}, {path: "/healthz", pathType: "Exact", port: 8080}]
	}
	expect: outputs: route: spec: {
		parentRefs: [{name: "public", namespace: "gateways", sectionName: "https"}]
		hostnames: ["shop.example.com"]
		rules: [
			{matches: [{path: {type: "PathPrefix", value: "/api"}}], backendRefs: [{name: "shop-api", port: 9000}]},
			{matches: [{path: {type: "Exact", value: "/healthz"}}], backendRefs: [{name: "shop", port: 8080}]},
		]
	}
}

"refuses a route with no rules": test.#TraitRender & _route & {
	parameter: {gateway: "public", rules: []}
	expect: error: _
}

"healthy once the Gateway accepts it and its Service resolves": test.#TraitStatus & _route & {
	parameter: {gateway: "public", rules: [{port: 8080}]}
	observed: outputs: route: status: parents: [{conditions: [{type: "Accepted", status: "True"}, {type: "ResolvedRefs", status: "True"}]}]
	expect: {healthy: true, message: "Accepted", details: gateway: "public"}
}

"a missing Service says so": test.#TraitStatus & _route & {
	parameter: {gateway: "public", rules: [{port: 8080}]}
	observed: outputs: route: status: parents: [{conditions: [{type: "Accepted", status: "True"}, {type: "ResolvedRefs", status: "False", reason: "BackendNotFound", message: "Service web/shop not found"}]}]
	expect: {healthy: false, message: "ResolvedRefs: Service web/shop not found"}
}

"waiting while no Gateway has taken it": test.#TraitStatus & _route & {
	parameter: {gateway: "public", rules: [{port: 8080}]}
	observed: outputs: route: status: parents: []
	expect: {healthy: false, message: "Waiting for the Gateway to accept the route"}
}
