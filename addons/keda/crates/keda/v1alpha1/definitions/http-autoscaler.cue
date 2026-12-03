"http-autoscaler": {
	type:        "trait"
	alias:       "KEDA HTTP Autoscaler"
	description: "Scales the component's workload on its HTTP traffic with the KEDA HTTP add-on (the keda addon's httpAddon), down to zero when no request comes and back up on the next: an InterceptorRoute and a ScaledObject, plus a proxy Service that callers in the cluster send their requests to. Use it instead of autoscaler, hpa or scaler, not beside them."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps"]
		conflictsWith: ["hpa", "cpuscaler", "scaler", "keda-auto-scaler", "keda-v1alpha1-autoscaler", "datadog-operator-v1alpha1-autoscaler"]
		podDisruptive: false
		status: {
			healthPolicy: #"""
				_ready: {
					for n in ["route", "scaledobject"] {
						(n): len([for c in *context.outputs[n].status.conditions | [] if c.type == "Ready" && c.status == "True" {c}]) > 0
					}
				}
				isHealth: _ready.route && _ready.scaledobject
				"""#
			customStatus: #"""
				_c: {
					for n in ["route", "scaledobject"] {
						(n): {for c in *context.outputs[n].status.conditions | [] {(c.type): c}}
					}
				}
				message: [
					if _c.route.Ready == _|_ {"Waiting for the HTTP add-on"},
					if _c.route.Ready != _|_ if _c.route.Ready.status != "True" if _c.route.Ready.message != _|_ {"Route not ready: \(_c.route.Ready.message)"},
					if _c.route.Ready != _|_ if _c.route.Ready.status != "True" {"Route not ready"},
					if _c.scaledobject.Ready == _|_ {"Waiting for KEDA"},
					if _c.scaledobject.Ready != _|_ if _c.scaledobject.Ready.status != "True" if _c.scaledobject.Ready.message != _|_ {"Not ready: \(_c.scaledobject.Ready.message)"},
					if _c.scaledobject.Ready != _|_ if _c.scaledobject.Ready.status != "True" {"Not ready"},
					if _c.scaledobject.Paused != _|_ if _c.scaledobject.Paused.status == "True" {"Paused"},
					if _c.scaledobject.Active != _|_ if _c.scaledobject.Active.status == "True" {"Serving traffic"},
					"Idle: scaled to the minimum until a request comes",
				][0]
				"""#
			details: #"""
				$conditions: *context.outputs.scaledobject.status.conditions | []
				for c in $conditions if c.type == "Active" {active: c.status == "True"}
				if context.outputs.scaledobject.status.hpaName != _|_ {hpa: context.outputs.scaledobject.status.hpaName}
				"""#
		}
	}
}

template: {
	_svc: *parameter.service | context.name
	_proxy: "\(_svc)-proxy"
	_proxyHosts: [if parameter.proxyService for h in [_proxy, "\(_proxy).\(context.namespace)", "\(_proxy).\(context.namespace).svc", "\(_proxy).\(context.namespace).svc.cluster.local"] {h}]
	_given: *parameter.hosts | []
	_hosts: [for h in _proxyHosts {h}, for h in _given {h}]
	_metric: [
		if parameter.concurrency == _|_ if parameter.requestRate == _|_ {{concurrency: targetValue: 100}},
		{
			if parameter.concurrency != _|_ {concurrency: targetValue: parameter.concurrency}
			if parameter.requestRate != _|_ {
				requestRate: {
					targetValue: parameter.requestRate.targetValue
					window:      parameter.requestRate.window
					granularity: parameter.requestRate.granularity
				}
			}
		},
	][0]

	errs: [
		if (parameter.port == _|_) == (parameter.portName == _|_) {"http-autoscaler needs exactly one of port or portName: the Service port the requests go to"},
		if parameter.maxReplicas < parameter.minReplicas {"maxReplicas \(parameter.maxReplicas) is below minReplicas \(parameter.minReplicas)"},
		if len(_hosts) == 0 {"http-autoscaler needs hosts, or proxyService: the interceptor routes requests by their Host header"},
	]

	outputs: {
		route: {
			apiVersion: "http.keda.sh/v1beta1"
			kind:       "InterceptorRoute"
			metadata: name: context.name
			spec: {
				target: {
					service: _svc
					if parameter.port != _|_ {port: parameter.port}
					if parameter.portName != _|_ {portName: parameter.portName}
				}
				rules: [{
					hosts: _hosts
					if parameter.paths != _|_ {paths: [for p in parameter.paths {value: p}]}
				}]
				scalingMetric: _metric
				if parameter.coldStart != _|_ {
					coldStart: {
						if parameter.coldStart.placeholder != _|_ {
							placeholder: response: {
								statusCode: parameter.coldStart.placeholder.statusCode
								if parameter.coldStart.placeholder.body != _|_ {body: parameter.coldStart.placeholder.body}
							}
						}
						if parameter.coldStart.maxPendingRequests != _|_ {maxPendingRequests: parameter.coldStart.maxPendingRequests}
					}
				}
				if parameter.timeouts != _|_ {timeouts: parameter.timeouts}
			}
		}
		scaledobject: {
			apiVersion: "keda.sh/v1alpha1"
			kind:       "ScaledObject"
			metadata: {
				name: context.name
				if parameter.paused {annotations: "autoscaling.keda.sh/paused": "true"}
			}
			spec: {
				scaleTargetRef: {apiVersion: context.output.apiVersion, kind: context.output.kind, name: *context.output.metadata.name | context.name}
				minReplicaCount: parameter.minReplicas
				maxReplicaCount: parameter.maxReplicas
				cooldownPeriod:  parameter.cooldownPeriod
				triggers: [{
					type: "external-push"
					metadata: {
						scalerAddress:    "keda-add-ons-http-external-scaler.\(parameter.kedaNamespace):9090"
						interceptorRoute: context.name
					}
				}]
			}
		}
		if parameter.proxyService {
			proxy: {
				apiVersion: "v1"
				kind:       "Service"
				metadata: name: _proxy
				spec: {
					type:         "ExternalName"
					externalName: "keda-add-ons-http-interceptor-proxy.\(parameter.kedaNamespace).svc.cluster.local"
					ports: [{name: "http", port: 8080}]
				}
			}
		}
	}

	parameter: {
		// +usage=The Service the requests go to. Default: the component's name, the Service webservice makes
		// +ui:label=Service
		service?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Its port number. Give this or portName
		// +ui:label=Port
		port?: int & >=1 & <=65535
		// +usage=Its port's name. Give this or port
		// +ui:label=Port Name
		portName?: =~"."
		// +usage=Host names callers send, such as shop.example.com for traffic from an ingress or gateway pointed at the interceptor. Wildcards such as *.example.com match
		// +ui:label=Hosts
		hosts?: [...string]
		// +usage=Path prefixes to route, such as /api. Default: every path
		// +ui:label=Paths
		paths?: [...=~"^/"]
		// +usage=Make a Service in this namespace that sends to the interceptor, named after the target Service with -proxy on the end, and route its host names. Callers in the cluster send to it instead of the Service, on port 8080
		// +ui:label=Proxy Service
		proxyService: *true | bool
		// +usage=Concurrent requests per replica to scale on. Default: 100, when requestRate isn't set either
		// +ui:label=Concurrency
		concurrency?: int & >=1
		// +usage=Requests a second per replica to scale on, instead of or beside concurrency
		// +ui:label=Request Rate
		requestRate?: {
			// +usage=Requests a second per replica
			// +ui:label=Target Value
			targetValue: int & >=1
			// +usage=The window the rate is counted over
			// +ui:label=Window
			// +ui:type=Duration
			window: *"1m" | =~"^[0-9]+(ms|s|m|h)$"
			// +usage=The buckets the window is counted in
			// +ui:label=Granularity
			// +ui:type=Duration
			granularity: *"1s" | =~"^[0-9]+(ms|s|m|h)$"
		}
		// +usage=Fewest replicas. 0 scales to zero with no traffic, and the interceptor holds the first request while a replica starts
		// +ui:label=Min Replicas
		minReplicas: *0 | int & >=0
		// +usage=Most replicas
		// +ui:label=Max Replicas
		maxReplicas: *10 | int & >=1
		// +usage=Seconds after the last request before scaling to zero
		// +ui:label=Cooldown Period
		cooldownPeriod: *300 | int & >=0
		// +usage=What callers get while the workload starts from zero
		// +ui:advanced
		// +ui:label=Cold Start
		coldStart?: {
			// +usage=Answer at once with this, rather than holding the request
			// +ui:label=Placeholder
			placeholder?: {
				// +usage=HTTP status
				// +ui:label=Status Code
				statusCode: *503 | int & >=100 & <=599
				// +usage=Response body
				// +ui:label=Body
				body?: string
			}
			// +usage=Requests each interceptor replica holds while the workload starts; more get 503
			// +ui:label=Max Pending Requests
			maxPendingRequests?: int & >=1
		}
		// +usage=Timeouts for this route, as durations such as 30s
		// +ui:advanced
		// +ui:label=Timeouts
		timeouts?: {
			// +usage=How long to wait for the workload to be ready, starting from zero
			// +ui:label=Readiness
			// +ui:type=Duration
			readiness?: =~"^[0-9]+(ms|s|m|h)$"
			// +usage=The whole request
			// +ui:label=Request
			// +ui:type=Duration
			request?: =~"^[0-9]+(ms|s|m|h)$"
			// +usage=Waiting for the response's headers
			// +ui:label=Response Header
			// +ui:type=Duration
			responseHeader?: =~"^[0-9]+(ms|s|m|h)$"
		}
		// +usage=Hold scaling where it is
		// +ui:label=Paused
		paused: *false | bool
		// +usage=The namespace the keda addon installed KEDA and the HTTP add-on into
		// +ui:advanced
		// +ui:label=KEDA Namespace
		kedaNamespace: *"keda" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}
}
