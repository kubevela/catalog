import (
	"list"
	"strings"
)

"log-metrics": {
	type:        "trait"
	description: "Turns the component's logs into Prometheus metrics, counted by the vector addon's node agents and served on their port 9598: no exporter in the app."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch"]
		// A ConfigMap beside the workload: the pods are untouched.
		podDisruptive: false
		// A trait's status sees only its own outputs: whether the agents accepted the pipeline is in their gate's log.
		status: {
			customStatus: #"""
				import "strings"

				let Prefix = strings.Replace(context.outputs["vector-metrics"].metadata.namespace, "-", "_", -1)
				message: "Configured: \(strings.Join([for m in parameter.metrics {"\(Prefix)_\(m.name)"}], ", ")), on the vector agents' port 9598. The vector agents' gate logs say whether it was accepted."
				"""#
			details: #"""
				import "strings"

				metrics: strings.Join([for m in parameter.metrics {"\(strings.Replace(context.outputs["vector-metrics"].metadata.namespace, "-", "_", -1))_\(m.name)"}], ", ")
				"""#
		}
	}
}

template: {
	// Each format's parser, reading the line Kubernetes collected into .message.
	_parsers: {
		json:   "parse_json!(string!(.message))"
		logfmt: "parse_logfmt!(string!(.message))"
		klog:   "parse_klog!(string!(.message))"
		syslog: "parse_syslog!(string!(.message))"
		nginx:  "parse_nginx_log!(string!(.message), \"combined\")"
		apache: "parse_apache_log!(string!(.message), \"combined\")"
	}
	_steps: [
		if parameter.parse != _|_ {". = merge(., object!(\(_parsers[parameter.parse.format])))"},
		if parameter.keepOnly != _|_ {"if !(\(parameter.keepOnly)) { abort }"},
	]

	// The labels the gate sets on every metric, so no namespace can pass as another.
	_reserved: ["namespace", "app", "component"]
	_names: [for m in parameter.metrics {m.name}]
	errs: [
		if len(parameter.metrics) == 0 {"metrics names no metric: name at least one"},
		for i, m in parameter.metrics if list.Contains(list.Slice(_names, 0, i), m.name) {"metrics names \(m.name) more than once"},
		for m in parameter.metrics if m.type != "count" && m.field == _|_ {"metric \(m.name): a \(m.type) needs a field"},
		for m in parameter.metrics if m.tags != _|_ for t, _ in m.tags if list.Contains(_reserved, t) {"metric \(m.name): the gate sets the label \(t) itself"},
	]

	// One line per metric for the gate: type, name, field (- for none), then label=field pairs.
	_lines: [for m in parameter.metrics {
		strings.Join(list.Concat([[m.type, m.name, *m.field | "-"], [if m.tags != _|_ for t, f in m.tags {"\(t)=\(f)"}]]), " ")
	}]

	outputs: "vector-metrics": {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      "vector-metrics-\(context.appName)-\(context.name)"
			namespace: context.namespace
			labels: "vector.addons.oam.dev/kind": "pipeline"
		}
		data: {
			app:       context.appName
			component: context.name
			vrl:       strings.Join(_steps, "\n")
			metrics:   strings.Join(_lines, "\n")
			if parameter.multilineStart != _|_ {multiline: parameter.multilineStart}
		}
	}

	#Path: =~"^[A-Za-z_][A-Za-z0-9_]*(\\.[A-Za-z_][A-Za-z0-9_]*)*$"

	parameter: {
		// +usage=Parse each line as this format, merging its fields into the event, so a metric can read them
		// +ui:label=Parse
		parse?: {
			// +usage=Format of the component's log lines
			// +ui:label=Format
			format: "json" | "logfmt" | "klog" | "syslog" | "nginx" | "apache"
		}
		// +usage=Count only the events this VRL condition holds for, such as (to_int(.status) ?? 0) >= 400. Read after parsing. Vector refuses a condition that can fail, so convert a parsed field first, as to_int does here
		// +ui:label=Keep Only
		// +ui:placeholder=.level == "error"
		keepOnly?: string
		// +usage=Join lines into one event: a line matching this regex starts an event, and the lines after it join it until the next match, so a stack trace stays with its message. Such as ^\S for a trace indented under its first line, or ^\d{4}- for lines that start with a date. Lines of one container only, and no more than 2 seconds apart
		// +ui:label=Multiline Start
		// +ui:placeholder=^\S
		multilineStart?: =~"^[^'\n]+$"
		// +usage=The metrics to make. Prometheus sees each prefixed with the namespace, as team_web_http_errors, and labelled with the namespace, app and component
		// +ui:label=Metrics
		// +ui:rowKey=name
		// +ui:itemLabel=name
		metrics: [...{
			// +usage=Metric name, in lower case with underscores, such as http_errors
			// +ui:label=Name
			// +ui:placeholder=http_errors
			name: =~"^[a-z_][a-z0-9_]*$"
			// +usage=count counts the events; sum adds up a field's value; gauge keeps a field's latest value; histogram buckets a field's values
			// +ui:label=Type
			type: *"count" | "sum" | "gauge" | "histogram"
			// +usage=The event field the value is read from, such as size or request.duration. Not used by count
			// +ui:label=Field
			// +ui:showWhen=type != "count"
			field?: #Path
			// +usage=Labels to add, each read from an event field, such as status: status
			// +ui:label=Labels
			tags?: [=~"^[a-z_][a-z0-9_]*$"]: #Path
		}]
	}
}
