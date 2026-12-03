// Named slos because definition names are unique across kinds within a crate line, and the slo component has slo.
slos: {
	type:        "trait"
	description: "Datadog SLOs for the service the component's workload runs, from its APM trace metrics, kept in step with Datadog by the Datadog Operator: availability (requests without an error) and latency (time under a percentile threshold), with no queries to write."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps"]
		podDisruptive: false
		status: {
			healthPolicy: #"""
				_slos: [for _, o in context.outputs {
					let s = *o.status | {}
					let c = *s.conditions | []
					ok: (*s.syncStatus | "") == "OK" && (*s.id | "") != "" && len([for x in c if x.type == "Error" && x.status == "True" {x}]) == 0
				}]
				isHealth: len(_slos) > 0 && len([for x in _slos if !x.ok {x}]) == 0
				"""#
			customStatus: #"""
				_slos: [for _, o in context.outputs {
					let s = *o.status | {}
					let c = *s.conditions | []
					let errors = [for x in c if x.type == "Error" && x.status == "True" {*x.message | "error"}]
					name: o.metadata.name
					sync: *s.syncStatus | ""
					problem: [for e in errors {e}, if sync != "" && sync != "OK" {sync}, ""][0]
					ok: sync == "OK" && (*s.id | "") != "" && problem == ""
				}]
				_synced: [for x in _slos if x.ok {x}]
				_n: len(_slos)
				_word: [if _n == 1 {"SLO"}, "SLOs"][0]
				message: [
					for x in _slos if x.problem != "" {"\(x.name): \(x.problem)"},
					if _n > 0 && len(_synced) == _n {"\(_n) \(_word) synced to Datadog"},
					"Waiting for the Datadog Operator: \(len(_synced)) of \(_n) \(_word) synced; its SLO controller is on with the addon's apiResources.slos",
				][0]
				"""#
			details: #"""
				$slos: [for _, o in context.outputs {
					let s = *o.status | {}
					let c = *s.conditions | []
					name: o.metadata.name
					id: *s.id | ""
					failed: len([for x in c if x.type == "Error" && x.status == "True" {x}]) > 0 || ((*s.syncStatus | "OK") != "OK")
				}]
				for x in $slos {
					(x.name): [if x.failed {"Error"}, if x.id != "" {x.id}, "Pending"][0]
				}
				"""#
		}
	}
}

template: {
	_service: [if parameter.service != _|_ {parameter.service}, context.name][0]
	_op:  parameter.operation
	_apm: "service:\(_service),env:\(parameter.env)"
	_tags: ["service:\(_service)", "env:\(parameter.env)", if parameter.tags != _|_ for t in parameter.tags {t}]

	errs: [
		if parameter.availability == _|_ && parameter.latency == _|_ {"no SLOs: set availability, latency or both"},
		for k in ["availability", "latency"] if parameter[k] != _|_ if parameter[k].warning != _|_ if parameter[k].warning <= parameter[k].target {
			"\(k).warning \(parameter[k].warning) must be above its target \(parameter[k].target)"
		},
	]

	_SLO: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogSLO"
		_name:      string
		_objective: _
		metadata: name: "\(context.name)-\(_name)"
		spec: {
			name:      "\(context.name)-\(_name)"
			timeframe: _objective.timeframe
			// The CRD takes thresholds as an integer or a string, so a decimal goes as a string.
			targetThreshold: "\(_objective.target)"
			if _objective.warning != _|_ {warningThreshold: "\(_objective.warning)"}
			tags: _tags
		}
	}

	outputs: {
		if parameter.availability != _|_ {
			"slo-availability": _SLO & {
				_name:      "availability"
				_objective: parameter.availability
				spec: {
					type: "metric"
					query: {
						numerator:   "sum:trace.\(_op).hits{\(_apm)}.as_count() - sum:trace.\(_op).errors{\(_apm)}.as_count()"
						denominator: "sum:trace.\(_op).hits{\(_apm)}.as_count()"
					}
					description: "Requests to \(_service) in \(parameter.env) that succeed, from APM's \(_op) spans"
				}
			}
		}
		if parameter.latency != _|_ {
			let l = parameter.latency
			"slo-latency": _SLO & {
				_name:      "latency"
				_objective: l
				spec: {
					type: "time_slice"
					timeSlice: {query: "\(l.percentile):trace.\(_op){\(_apm)}", comparator: "<", threshold: "\(l.threshold)"}
					description: "Minutes in which \(l.percentile) latency of \(_service)'s \(_op) in \(parameter.env) is under \(l.threshold)s"
				}
			}
		}
	}

	// A label value: up to 63 letters, digits, dashes, underscores and dots, starting and ending with a letter or digit.
	#Label: =~"^([A-Za-z0-9]([-A-Za-z0-9_.]*[A-Za-z0-9])?)?$" & =~"^.{0,63}$"

	parameter: {
		// +usage=Environment the service runs in, as the service trait tags it, such as prod
		// +ui:label=Env
		// +ui:placeholder=prod
		env: #Label
		// +usage=Service name in Datadog, as the service trait tags it. Default: the component's name
		// +ui:label=Service
		service?: #Label
		// +usage=The span name the SLOs read trace metrics for, as the tracer names the service's requests: http.request for Go and many others, servlet.request for Java, express.request for Express, flask.request for Flask, django.request for Django, rack.request for Rails, aspnet_core.request for ASP.NET Core
		// +ui:advanced
		// +ui:label=Operation
		operation: *"http.request" | =~"^[A-Za-z0-9_.-]+$"
		// +usage=More tags on the SLOs, as key:value, after service and env
		// +ui:label=Tags
		tags?: [...string]

		// +usage=The share of the service's requests that succeed: a metric SLO of APM hits less errors over hits, named after the component, as component-availability
		// +ui:label=Availability
		availability?: {
			// +usage=The target, as a percentage below 100, such as 99.9
			// +ui:label=Target
			target: number & >0 & <100
			// +usage=Warns below this percentage, which is above the target
			// +ui:label=Warning
			warning?: number & >0 & <100
			// +usage=The window the SLO is measured over: 7d, 30d or 90d
			// +ui:label=Timeframe
			timeframe: *"30d" | "7d" | "90d"
		}
		// +usage=The share of minutes in which a latency percentile of the service's requests stays under a threshold: a time-slice SLO, named after the component, as component-latency
		// +ui:label=Latency
		latency?: {
			// +usage=The percentile held under the threshold: p99 or p95
			// +ui:label=Percentile
			percentile: *"p99" | "p95"
			// +usage=The latency, in seconds, a minute must stay under to count as good, such as 0.5
			// +ui:label=Threshold
			threshold: number & >0
			// +usage=The target, as a percentage of minutes below 100, such as 99
			// +ui:label=Target
			target: number & >0 & <100
			// +usage=Warns below this percentage, which is above the target
			// +ui:label=Warning
			warning?: number & >0 & <100
			// +usage=The window the SLO is measured over: 7d, 30d or 90d
			// +ui:label=Timeframe
			timeframe: *"30d" | "7d" | "90d"
		}
	}
}
