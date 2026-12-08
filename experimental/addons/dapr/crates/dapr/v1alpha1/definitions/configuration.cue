import "strings"

configuration: {
	type:        "component"
	alias:       "Dapr Configuration"
	description: "A Dapr Configuration, which apps' sidecars take by name through the sidecar trait's config: tracing to an OpenTelemetry or Zipkin collector, metrics, preview features, and which apps may invoke which by access control."
	attributes: {
		workload: {
			definition: {
				apiVersion: "dapr.io/v1alpha1"
				kind:       "Configuration"
			}
			type: "configurations.dapr.io"
		}
		status: {
			// A Configuration carries no status: sidecars read it when they start.
			healthPolicy: "isHealth: context.output != _|_"
			customStatus: #"""
				import "strings"

				_s: *context.output.spec | {}
				_t: *_s.tracing | {}
				_ac: *_s.accessControl | {}
				_parts: [
					if _t.otel != _|_ {"tracing to \(_t.otel.endpointAddress) at \(_t.samplingRate)"},
					if _t.zipkin != _|_ {"tracing to \(_t.zipkin.endpointAddress) at \(_t.samplingRate)"},
					if _ac.defaultAction != _|_ {"access \(_ac.defaultAction) by default, \(len(*_ac.policies | [])) app policies"},
				]
				message: [
					if len(_parts) > 0 {"\(strings.Join(_parts, "; ")). Sidecars read it when they start"},
					"Dapr's defaults. Sidecars read it when they start",
				][0]
				"""#
			details: #"""
				$s: *context.output.spec | {}
				if $s.tracing != _|_ {samplingRate: $s.tracing.samplingRate}
				if $s.accessControl != _|_ {defaultAction: $s.accessControl.defaultAction}
				if $s.features != _|_ {features: "\(len($s.features))"}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "dapr.io/v1alpha1"
		kind:       "Configuration"
		metadata: name: context.name
		spec: {
			if parameter.tracing != _|_ {
				tracing: {
					samplingRate: parameter.tracing.samplingRate
					if parameter.tracing.collector == "otel" {
						otel: {
							endpointAddress: parameter.tracing.endpoint
							isSecure:        parameter.tracing.secure
							protocol:        parameter.tracing.protocol
						}
					}
					if parameter.tracing.collector == "zipkin" {
						zipkin: endpointAddress: parameter.tracing.endpoint
					}
				}
			}
			metrics: enabled: parameter.metrics
			if parameter.features != _|_ {
				features: [for n in [for k, _ in parameter.features {k}] {name: n, enabled: parameter.features[n]}]
			}
			if parameter.httpPipeline != _|_ {httpPipeline: handlers: [for h in parameter.httpPipeline {name: h.name, type: h.type}]}
			if parameter.appHttpPipeline != _|_ {appHttpPipeline: handlers: [for h in parameter.appHttpPipeline {name: h.name, type: h.type}]}
			if parameter.accessControl != _|_ {
				accessControl: {
					defaultAction: parameter.accessControl.defaultAction
					trustDomain:   parameter.accessControl.trustDomain
					if parameter.accessControl.policies != _|_ {
						policies: [for p in parameter.accessControl.policies {
							appId:         p.appId
							defaultAction: p.defaultAction
							trustDomain:   p.trustDomain
							namespace:     *p.namespace | context.namespace
							if p.operations != _|_ {
								operations: [for o in p.operations {
									name:   o.name
									action: o.action
									if o.httpVerb != _|_ {httpVerb: o.httpVerb}
								}]
							}
						}]
					}
				}
			}
		}
	}

	errs: [
		if parameter.tracing != _|_ if parameter.tracing.collector == "zipkin" if parameter.tracing.endpoint !~ "^https?://" {
			"tracing to zipkin needs the collector's URL, such as http://zipkin.monitoring.svc:9411/api/v2/spans"
		},
		if parameter.tracing != _|_ if parameter.tracing.collector == "otel" if strings.Contains(parameter.tracing.endpoint, "://") {
			"tracing to otel takes the collector's host and port, such as otel-collector.monitoring.svc:4317, with no scheme: set secure for TLS"
		},
	]

	#Handler: {
		// +usage=The middleware Component's name
		// +ui:label=Name
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Its type, such as middleware.http.ratelimit
		// +ui:label=Type
		// +ui:placeholder=middleware.http.ratelimit
		type: =~"^middleware\\.http\\.[a-z0-9.]+$"
	}

	parameter: {
		// +usage=Send traces of the calls through the sidecars to a collector
		// +ui:label=Tracing
		tracing?: {
			// +usage=otel: an OpenTelemetry collector, over gRPC or HTTP. zipkin: a Zipkin endpoint
			// +ui:label=Collector
			// +ui:optionLabel=otel:OpenTelemetry
			// +ui:optionLabel=zipkin:Zipkin
			collector: *"otel" | "zipkin"
			// +usage=Where traces go: for otel the collector's host and port, such as otel-collector.monitoring.svc:4317; for zipkin its URL, such as http://zipkin.monitoring.svc:9411/api/v2/spans
			// +ui:label=Endpoint
			// +ui:placeholder=otel-collector.monitoring.svc:4317
			endpoint: string & !=""
			// +usage=The share of calls traced, from 0 (none) to 1 (every call), as text such as 0.1
			// +ui:label=Sampling Rate
			// +ui:placeholder=1
			samplingRate: *"1" | =~"^(0(\\.[0-9]+)?|1(\\.0+)?)$"
			if collector == "otel" {
				// +usage=How the collector is reached: grpc or http
				// +ui:label=Protocol
				// +ui:optionLabel=grpc:gRPC
				// +ui:optionLabel=http:HTTP
				protocol: *"grpc" | "http"
				// +usage=Reach the collector over TLS
				// +ui:label=Secure
				secure: *false | bool
			}
		}
		// +usage=Record Dapr's metrics in the sidecars. Default: on
		// +ui:label=Metrics
		metrics: *true | bool
		// +usage=Dapr's preview features, each on or off by name, such as SchedulerReminders
		// +ui:advanced
		// +ui:label=Features
		// +ui:type=SwitchMap
		features?: [string]: bool
		// +usage=HTTP middleware run on requests reaching the app through the sidecar, in order, each a Component from the dapr/v1alpha1/component definition
		// +ui:advanced
		// +ui:label=HTTP Pipeline
		// +ui:itemLabel=name
		httpPipeline?: [...#Handler]
		// +usage=HTTP middleware run on the app's own calls out through the sidecar, in order
		// +ui:advanced
		// +ui:label=App HTTP Pipeline
		// +ui:itemLabel=name
		appHttpPipeline?: [...#Handler]
		// +usage=Which apps may invoke the apps taking this Configuration, and which of their operations
		// +ui:label=Access Control
		accessControl?: {
			// +usage=What an app with no policy, or an operation no policy names, gets: allow or deny
			// +ui:label=Default Action
			// +ui:optionLabel=allow:Allow
			// +ui:optionLabel=deny:Deny
			defaultAction: *"allow" | "deny"
			// +usage=The trust domain apps' identities are in. Default: public, Dapr's
			// +ui:advanced
			// +ui:label=Trust Domain
			trustDomain: *"public" | string
			// +usage=A policy per calling app, by its app id
			// +ui:label=Policies
			// +ui:rowKey=appId
			// +ui:itemLabel=appId
			policies?: [...{
				// +usage=The calling app's id
				// +ui:label=App ID
				appId: =~"^[a-zA-Z0-9]([-._a-zA-Z0-9]*[a-zA-Z0-9])?$"
				// +usage=What it gets for an operation not listed: allow or deny
				// +ui:label=Default Action
				// +ui:optionLabel=allow:Allow
				// +ui:optionLabel=deny:Deny
				defaultAction: *"allow" | "deny"
				// +usage=The calling app's namespace. Default: this component's
				// +ui:advanced
				// +ui:label=Namespace
				namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
				// +usage=The calling app's trust domain. Default: public
				// +ui:advanced
				// +ui:label=Trust Domain
				trustDomain: *"public" | string
				// +usage=Operations allowed or denied it, by path, such as /orders/*
				// +ui:label=Operations
				// +ui:itemLabel=name
				operations?: [...{
					// +usage=The operation's path, with * for one segment and ** for any, such as /orders/*
					// +ui:label=Path
					name: =~"^/"
					// +usage=HTTP verbs it covers, such as GET and POST; * for every verb. Default: every verb
					// +ui:label=HTTP Verbs
					httpVerb?: [..."*" | "GET" | "HEAD" | "POST" | "PUT" | "PATCH" | "DELETE" | "CONNECT" | "OPTIONS" | "TRACE"]
					// +usage=allow or deny
					// +ui:label=Action
					// +ui:optionLabel=allow:Allow
					// +ui:optionLabel=deny:Deny
					action: "allow" | "deny"
				}]
			}]
		}
	}
}
