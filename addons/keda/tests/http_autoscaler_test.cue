import "vela/test"

_http: {
	definition: "keda/v1alpha1/http-autoscaler"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop"}
}

"scales to zero on concurrent requests, through a proxy Service": test.#TraitRender & _http & {
	parameter: port: 8000
	expect: outputs: {
		route: {
			apiVersion: "http.keda.sh/v1beta1"
			kind:       "InterceptorRoute"
			metadata: name: "shop"
			spec: {
				target: {service: "shop", port: 8000} @exact()
				rules: [{hosts: ["shop-proxy", "shop-proxy.shop", "shop-proxy.shop.svc", "shop-proxy.shop.svc.cluster.local"]}]
				scalingMetric: {concurrency: targetValue: 100} @exact()
			} @exact()
		}
		scaledobject: {
			apiVersion: "keda.sh/v1alpha1"
			kind:       "ScaledObject"
			metadata: name: "shop"
			spec: {
				scaleTargetRef: {apiVersion: "apps/v1", kind: "Deployment", name: "shop"}
				minReplicaCount: 0
				maxReplicaCount: 10
				cooldownPeriod:  300
				triggers: [{type: "external-push", metadata: {scalerAddress: "keda-add-ons-http-external-scaler.keda:9090", interceptorRoute: "shop"}}]
			} @exact()
		}
		proxy: {
			apiVersion: "v1"
			kind:       "Service"
			metadata: name: "shop-proxy"
			spec: {type: "ExternalName", externalName: "keda-add-ons-http-interceptor-proxy.keda.svc.cluster.local", ports: [{name: "http", port: 8080}]} @exact()
		}
	}
}

"an external host and paths, without the proxy Service": test.#TraitRender & _http & {
	parameter: {portName: "http", hosts: ["shop.example.com"], paths: ["/api"], proxyService: false}
	expect: outputs: {
		route: spec: {
			target: {service: "shop", portName: "http"} @exact()
			rules: [{hosts: ["shop.example.com"], paths: [{value: "/api"}], headers?: _|_}]
		}
		proxy?: _|_
	}
}

"request rate beside concurrency, on a Service of another name": test.#TraitRender & _http & {
	parameter: {service: "shop-web", port: 80, concurrency: 20, requestRate: targetValue: 50}
	expect: outputs: {
		route: spec: {
			target: service: "shop-web"
			rules: [{hosts: ["shop-web-proxy", "shop-web-proxy.shop", "shop-web-proxy.shop.svc", "shop-web-proxy.shop.svc.cluster.local"]}]
			scalingMetric: {concurrency: targetValue: 20, requestRate: {targetValue: 50, window: "1m", granularity: "1s"}} @exact()
		}
		proxy: metadata: name: "shop-web-proxy"
	}
}

"a placeholder while starting from zero, with timeouts": test.#TraitRender & _http & {
	parameter: {port: 8000, coldStart: {placeholder: body: "Warming up", maxPendingRequests: 50}, timeouts: readiness: "30s"}
	expect: outputs: route: spec: {
		coldStart: {placeholder: response: {statusCode: 503, body: "Warming up"}, maxPendingRequests: 50} @exact()
		timeouts: {readiness: "30s"} @exact()
	}
}

"KEDA in another namespace": test.#TraitRender & _http & {
	parameter: {port: 8000, kedaNamespace: "kube-system"}
	expect: outputs: {
		scaledobject: spec: triggers: [{metadata: scalerAddress: "keda-add-ons-http-external-scaler.kube-system:9090"}]
		proxy: spec: externalName: "keda-add-ons-http-interceptor-proxy.kube-system.svc.cluster.local"
	}
}

"paused": test.#TraitRender & _http & {
	parameter: {port: 8000, paused: true}
	expect: outputs: scaledobject: metadata: annotations: {"autoscaling.keda.sh/paused": "true"} @exact()
}

"refuses both port and portName": test.#TraitRender & _http & {
	parameter: {port: 8000, portName: "http"}
	expect: error: =~"exactly one of port or portName"
}

"refuses neither port nor portName": test.#TraitRender & _http & {
	expect: error: =~"exactly one of port or portName"
}

"refuses no host to route": test.#TraitRender & _http & {
	parameter: {port: 8000, proxyService: false}
	expect: error: =~"http-autoscaler needs hosts, or proxyService"
}

"serving traffic": test.#TraitStatus & _http & {
	parameter: port: 8000
	observed: outputs: {
		route: status: conditions: [{type: "Ready", status: "True"}]
		scaledobject: status: conditions: [{type: "Ready", status: "True"}, {type: "Active", status: "True"}]
	}
	expect: {healthy: true, message: "Serving traffic", details: active: "true"}
}

"idle at zero": test.#TraitStatus & _http & {
	parameter: port: 8000
	observed: outputs: {
		route: status: conditions: [{type: "Ready", status: "True"}]
		scaledobject: status: conditions: [{type: "Ready", status: "True"}, {type: "Active", status: "False"}]
	}
	expect: {healthy: true, message: "Idle: scaled to the minimum until a request comes"}
}

"waits for the HTTP add-on": test.#TraitStatus & _http & {
	parameter: port: 8000
	observed: outputs: {route: status: {}, scaledobject: status: {}}
	expect: {healthy: false, message: "Waiting for the HTTP add-on"}
}

"a route the add-on refuses": test.#TraitStatus & _http & {
	parameter: port: 8000
	observed: outputs: {
		route: status: conditions: [{type: "Ready", status: "False", message: "service shop not found"}]
		scaledobject: status: conditions: [{type: "Ready", status: "True"}]
	}
	expect: {healthy: false, message: "Route not ready: service shop not found"}
}

"targets the component's workload by the component's name when the workload doesn't name itself, as webservice's doesn't": test.#TraitRender & {
	definition: "keda/v1alpha1/http-autoscaler"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", spec: replicas: 1}
	parameter: port: 8000
	expect: outputs: scaledobject: spec: scaleTargetRef: {apiVersion: "apps/v1", kind: "Deployment", name: "shop"}
}
