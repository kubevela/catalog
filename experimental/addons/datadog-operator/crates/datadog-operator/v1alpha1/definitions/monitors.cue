import "strings"

monitors: {
	type:        "trait"
	description: "Datadog monitors for the component's workload, one DatadogMonitor each, kept in step with Datadog by the Datadog Operator: presets for container restarts, CrashLoopBackOff, unavailable replicas, and APM error rate and latency, each switchable, plus monitors of your own."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "cronjobs.batch", "jobs.batch"]
		podDisruptive: false
		// Healthy means Datadog has every monitor as written. Whether one is alerting is its state, in details: an
		// alert says something about the service, not about the Application.
		status: {
			healthPolicy: #"""
				_monitors: [for _, o in context.outputs {
					let c = *o.status.conditions | []
					name: o.metadata.name
					created: len([for x in c if x.type == "Created" && x.status == "True" {x}]) > 0
					failed: len([for x in c if x.type == "Error" && x.status == "True" {x}]) > 0
				}]
				isHealth: len(_monitors) > 0 && len([for m in _monitors if !m.created || m.failed {m}]) == 0
				"""#
			customStatus: #"""
				import "strings"

				_monitors: [for _, o in context.outputs {
					let c = *o.status.conditions | []
					let errors = [for x in c if x.type == "Error" && x.status == "True" {*x.message | "error"}]
					name: o.metadata.name
					created: len([for x in c if x.type == "Created" && x.status == "True" {x}]) > 0
					problem: [for e in errors {e}, ""][0]
					state: *o.status.monitorState | ""
				}]
				_synced: [for m in _monitors if m.created && m.problem == "" {m}]
				_alerting: [for m in _synced if m.state == "Alert" || m.state == "Warn" {m.name}]
				_n: len(_monitors)
				_word: [if _n == 1 {"monitor"}, "monitors"][0]
				message: [
					for m in _monitors if m.problem != "" {"\(m.name): \(m.problem)"},
					if _n > 0 && len(_synced) == _n && len(_alerting) > 0 {"\(_n) \(_word) synced to Datadog; alerting: \(strings.Join(_alerting, ", "))"},
					if _n > 0 && len(_synced) == _n {"\(_n) \(_word) synced to Datadog"},
					"Waiting for the Datadog Operator: \(len(_synced)) of \(_n) \(_word) synced; its monitor controller is on with the addon's apiResources.monitors",
				][0]
				"""#
			details: #"""
				$monitors: [for _, o in context.outputs {
					let c = *o.status.conditions | []
					let id = *o.status.id | ""
					name: o.metadata.name
					created: len([for x in c if x.type == "Created" && x.status == "True" {x}]) > 0
					failed: len([for x in c if x.type == "Error" && x.status == "True" {x}]) > 0
					state: *o.status.monitorState | ""
					ref: "\(id)"
				}]
				for m in $monitors {
					(m.name): [
						if m.failed {"Error"},
						if m.created && m.state != "" {"\(m.state), id \(m.ref)"},
						if m.created {"Synced, id \(m.ref)"},
						"Pending",
					][0]
				}
				"""#
		}
	}
}

template: {
	_kind: context.output.kind
	// A workload is named after its component unless its definition names it.
	_workload: [if context.output.metadata.name != _|_ {context.output.metadata.name}, context.name][0]
	_service: [if parameter.service != _|_ {parameter.service}, context.name][0]
	_op: parameter.operation

	// The agent tags each pod's metrics with its owner, a ReplicaSet's Deployment and a Job's CronJob included.
	_ownerTag: {
		Deployment:  "kube_deployment"
		StatefulSet: "kube_stateful_set"
		DaemonSet:   "kube_daemon_set"
		CronJob:     "kube_cronjob"
		Job:         "kube_job"
	}[_kind]
	_k8s:      "kube_namespace:\(context.namespace),\(_ownerTag):\(_workload)"
	_apm:      "service:\(_service),env:\(parameter.env)"
	_workDesc: "\(_kind) \(_workload) in namespace \(context.namespace)"
	_svcDesc:  "Service \(_service) in \(parameter.env)"

	// Jobs and CronJobs have no replicas to be unavailable.
	_unavailable: {
		let w = parameter.unavailable.window
		let c = parameter.unavailable.critical
		Deployment:  "min(last_\(w)):max:kubernetes_state.deployment.replicas_unavailable{\(_k8s)} >= \(c)"
		StatefulSet: "min(last_\(w)):max:kubernetes_state.statefulset.replicas_desired{\(_k8s)} - max:kubernetes_state.statefulset.replicas_ready{\(_k8s)} >= \(c)"
		DaemonSet:   "min(last_\(w)):max:kubernetes_state.daemonset.daemons_unavailable{\(_k8s)} >= \(c)"
	}

	// Each enabled preset: its query, its message unless the preset sets one, and its thresholds.
	_presets: {
		if parameter.restarts.enabled {
			let p = parameter.restarts
			restarts: {
				query: "change(max(last_\(p.window)),\(p.window)_ago):sum:kubernetes_state.container.restarts{\(_k8s)} > \(p.critical)"
				text:  "\(_workDesc): containers restarted more than \(p.critical) times in \(p.window)."
				with:  p
			}
		}
		if parameter.crashLoop.enabled {
			let p = parameter.crashLoop
			crashloop: {
				query: "max(last_\(p.window)):max:kubernetes_state.container.status_report.count.waiting{\(_k8s),reason:crashloopbackoff} >= 1"
				text:  "\(_workDesc): a container is in CrashLoopBackOff."
				with: {critical: 1, if p.message != _|_ {message: p.message}}
			}
		}
		if parameter.unavailable.enabled && _unavailable[_kind] != _|_ {
			let p = parameter.unavailable
			unavailable: {
				query: _unavailable[_kind]
				text:  "\(_workDesc): \(p.critical) or more \([if _kind == "DaemonSet" {"pods"}, "replicas"][0]) unavailable for \(p.window)."
				with:  p
			}
		}
		if parameter.errorRate.enabled {
			let p = parameter.errorRate
			"error-rate": {
				query: "sum(last_\(p.window)):(sum:trace.\(_op).errors{\(_apm)}.as_count() / sum:trace.\(_op).hits{\(_apm)}.as_count()) * 100 > \(p.critical)"
				text:  "\(_svcDesc): more than \(p.critical)% of \(_op) requests failed in \(p.window)."
				with:  p
			}
		}
		if parameter.latency.enabled {
			let p = parameter.latency
			latency: {
				query: "percentile(last_\(p.window)):\(p.percentile):trace.\(_op){\(_apm)} > \(p.critical)"
				text:  "\(_svcDesc): \(p.percentile) latency of \(_op) over \(p.critical)s in \(p.window)."
				with:  p
			}
		}
	}

	_custom: *parameter.custom | []
	_recipients: [if parameter.recipients != _|_ {"\n\n" + strings.Join(parameter.recipients, " ")}, ""][0]
	_tags: ["service:\(_service)", "env:\(parameter.env)", if parameter.tags != _|_ for t in parameter.tags {t}]
	_presetNames: ["restarts", "crashloop", "unavailable", "error-rate", "latency"]

	errs: [
		if len(_presets) == 0 && len(_custom) == 0 {"no monitors: turn a preset on or add one under custom"},
		for k in ["restarts", "errorRate", "latency"] if parameter[k].enabled && parameter[k].warning != _|_ if parameter[k].warning >= parameter[k].critical {
			"\(k).warning \(parameter[k].warning) must be below its critical \(parameter[k].critical)"
		},
		for c in _custom for n in _presetNames if c.name == n {"custom monitor \(c.name) has a preset's name"},
		for i, c in _custom for j, d in _custom if j > i && c.name == d.name {"custom monitor \(c.name) is named twice"},
	]

	outputs: {
		for k, p in _presets {
			"monitor-\(k)": {
				apiVersion: "datadoghq.com/v1alpha1"
				kind:       "DatadogMonitor"
				metadata: name: "\(context.name)-\(k)"
				spec: {
					name:  "\(context.name)-\(k)"
					type:  "query alert"
					query: p.query
					message: [if p.with.message != _|_ {p.with.message}, p.text][0] + _recipients
					tags: _tags
					if parameter.priority != _|_ {priority: parameter.priority}
					options: thresholds: {
						critical: "\(p.with.critical)"
						if p.with.warning != _|_ {warning: "\(p.with.warning)"}
					}
				}
			}
		}
		for c in _custom {
			"monitor-\(c.name)": {
				let opts = {
					if c.options.thresholds != _|_ {
						thresholds: {for k, v in c.options.thresholds {(k): "\(v)"}}
					}
					for k in ["notifyNoData", "noDataTimeframe", "renotifyInterval", "evaluationDelay", "includeTags"] if c.options[k] != _|_ {
						(k): c.options[k]
					}
					if c.extraOptions != _|_ {c.extraOptions}
				}
				apiVersion: "datadoghq.com/v1alpha1"
				kind:       "DatadogMonitor"
				metadata: name: "\(context.name)-\(c.name)"
				spec: {
					name: [if c.title != _|_ {c.title}, "\(context.name)-\(c.name)"][0]
					type:    c.type
					query:   c.query
					message: c.message + _recipients
					tags: [for t in _tags {t}, if c.tags != _|_ for t in c.tags {t}]
					if c.priority != _|_ {priority: c.priority}
					if c.priority == _|_ && parameter.priority != _|_ {priority: parameter.priority}
					if len(opts) > 0 {options: opts}
				}
			}
		}
	}

	// A label value: up to 63 letters, digits, dashes, underscores and dots, starting and ending with a letter or digit.
	#Label:     =~"^([A-Za-z0-9]([-A-Za-z0-9_.]*[A-Za-z0-9])?)?$" & =~"^.{0,63}$"
	#Threshold: string | number

	parameter: {
		// +usage=Environment the service runs in, as the service trait tags it, such as prod. Scopes the APM presets
		// +ui:label=Env
		// +ui:placeholder=prod
		env: #Label
		// +usage=Service name in Datadog, as the service trait tags it. Scopes the APM presets. Default: the component's name
		// +ui:label=Service
		service?: #Label
		// +usage=The span name the APM presets read trace metrics for, as the tracer names the service's requests: http.request for Go and many others, servlet.request for Java, express.request for Express, flask.request for Flask, django.request for Django, rack.request for Rails, aspnet_core.request for ASP.NET Core
		// +ui:advanced
		// +ui:label=Operation
		operation: *"http.request" | =~"^[A-Za-z0-9_.-]+$"
		// +usage=Who every monitor notifies, as Datadog handles such as @slack-shop-alerts, @pagerduty-shop or @oncall@example.com, added to the end of each message
		// +ui:label=Recipients
		recipients?: [...=~"^@\\S+$"]
		// +usage=Severity of every monitor, from 1 (high) to 5 (low)
		// +ui:label=Priority
		priority?: int & >=1 & <=5
		// +usage=More tags on every monitor, as key:value, after service and env
		// +ui:label=Tags
		tags?: [...string]

		// +usage=Alerts when the workload's containers restart more than critical times in the window
		// +ui:label=Restarts
		restarts: {
			// +usage=Create this monitor
			// +ui:label=Enabled
			enabled: *true | bool
			// +usage=Restarts in the window that alert. Default: 3
			// +ui:label=Critical
			critical: *3 | int & >=1
			// +usage=Restarts in the window that warn, below critical
			// +ui:label=Warning
			warning?: int & >=1
			// +usage=The window restarts are counted over: 5m, 10m, 15m or 30m
			// +ui:label=Window
			window: *"10m" | "5m" | "15m" | "30m"
			// +usage=Notification text in place of the preset's own; recipients are still added
			// +ui:advanced
			// +ui:label=Message
			message?: string
		}
		// +usage=Alerts when a container of the workload is waiting in CrashLoopBackOff at any point in the window
		// +ui:label=CrashLoopBackOff
		crashLoop: {
			// +usage=Create this monitor
			// +ui:label=Enabled
			enabled: *true | bool
			// +usage=The window to look over: 5m, 10m, 15m or 30m
			// +ui:label=Window
			window: *"10m" | "5m" | "15m" | "30m"
			// +usage=Notification text in place of the preset's own; recipients are still added
			// +ui:advanced
			// +ui:label=Message
			message?: string
		}
		// +usage=Alerts when replicas stay unavailable for the whole window. For Deployments, StatefulSets and DaemonSets: Jobs and CronJobs have none, so it is left out for them
		// +ui:label=Unavailable Replicas
		unavailable: {
			// +usage=Create this monitor
			// +ui:label=Enabled
			enabled: *true | bool
			// +usage=Unavailable replicas that alert. Default: 1
			// +ui:label=Critical
			critical: *1 | int & >=1
			// +usage=How long they must stay unavailable: 5m, 10m, 15m or 30m
			// +ui:label=Window
			window: *"10m" | "5m" | "15m" | "30m"
			// +usage=Notification text in place of the preset's own; recipients are still added
			// +ui:advanced
			// +ui:label=Message
			message?: string
		}
		// +usage=Alerts when the percentage of the service's requests that fail passes critical, from APM's trace metrics for the operation. Needs the service traced
		// +ui:label=Error Rate
		errorRate: {
			// +usage=Create this monitor
			// +ui:label=Enabled
			enabled: *false | bool
			// +usage=Percentage of failed requests that alerts. Default: 5
			// +ui:label=Critical
			critical: *5 | number & >0 & <=100
			// +usage=Percentage that warns, below critical
			// +ui:label=Warning
			warning?: number & >0 & <=100
			// +usage=The window the rate is taken over: 5m, 10m, 15m or 30m
			// +ui:label=Window
			window: *"10m" | "5m" | "15m" | "30m"
			// +usage=Notification text in place of the preset's own; recipients are still added
			// +ui:advanced
			// +ui:label=Message
			message?: string
		}
		// +usage=Alerts when a latency percentile of the service's requests passes critical seconds, from APM's trace metrics for the operation. Needs the service traced
		// +ui:label=Latency
		latency: {
			// +usage=Create this monitor
			// +ui:label=Enabled
			enabled: *false | bool
			// +usage=The percentile watched: p99, p95, p90, p75 or p50
			// +ui:label=Percentile
			percentile: *"p99" | "p95" | "p90" | "p75" | "p50"
			// +usage=Seconds that alert. Default: 1
			// +ui:label=Critical
			critical: *1 | number & >0
			// +usage=Seconds that warn, below critical
			// +ui:label=Warning
			warning?: number & >0
			// +usage=The window the percentile is taken over: 5m, 10m, 15m or 30m
			// +ui:label=Window
			window: *"10m" | "5m" | "15m" | "30m"
			// +usage=Notification text in place of the preset's own; recipients are still added
			// +ui:advanced
			// +ui:label=Message
			message?: string
		}

		// +usage=Monitors of your own, in the monitor component's shape, each named after the component and its name, and given the recipients, priority and tags above
		// +ui:label=Custom
		// +ui:rowKey=name
		// +ui:itemLabel=name
		custom?: [...{
			// +usage=Short name, which the DatadogMonitor is named after, as component-name: lower case letters, digits and dashes
			// +ui:label=Name
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=Monitor name in Datadog. Default: the DatadogMonitor's name
			// +ui:label=Title
			title?: string
			// +usage=Monitor type, as Datadog names it: metric alert, query alert, service check, event alert, log alert, process alert, rum alert, trace-analytics alert, slo alert, event-v2 alert, audit alert, composite or error-tracking alert
			// +ui:label=Type
			type: *"metric alert" | "query alert" | "service check" | "event alert" | "log alert" | "process alert" | "rum alert" | "trace-analytics alert" | "slo alert" | "event-v2 alert" | "audit alert" | "composite" | "error-tracking alert"
			// +usage=The monitor's query, in Datadog's query syntax for its type
			// +ui:label=Query
			// +ui:placeholder=avg(last_5m):avg:system.cpu.user{service:shop} > 90
			query: string
			// +usage=Notification text; the recipients above are added to it
			// +ui:label=Message
			message: string
			// +usage=More tags on this monitor, as key:value
			// +ui:label=Tags
			tags?: [...string]
			// +usage=Severity, from 1 (high) to 5 (low). Default: the trait's priority
			// +ui:label=Priority
			priority?: int & >=1 & <=5
			// +usage=The options most monitors set
			// +ui:label=Options
			options?: {
				// +usage=Values the query is compared with, as numbers
				// +ui:label=Thresholds
				thresholds?: {
					// +usage=Alerts at this value
					// +ui:label=Critical
					critical?: #Threshold
					// +usage=Recovers from an alert at this value
					// +ui:label=Critical Recovery
					criticalRecovery?: #Threshold
					// +usage=Warns at this value
					// +ui:label=Warning
					warning?: #Threshold
					// +usage=Recovers from a warning at this value
					// +ui:label=Warning Recovery
					warningRecovery?: #Threshold
					// +usage=OK at this value, for service checks
					// +ui:advanced
					// +ui:label=OK
					ok?: #Threshold
					// +usage=Unknown at this value, for service checks
					// +ui:advanced
					// +ui:label=Unknown
					unknown?: #Threshold
				}
				// +usage=Notify when the query stops returning data
				// +ui:label=Notify No Data
				notifyNoData?: bool
				// +usage=Minutes without data before notifying, with notifyNoData
				// +ui:label=No Data Timeframe
				noDataTimeframe?: int & >=1
				// +usage=Minutes after the last notification before notifying again while the monitor stays triggered
				// +ui:label=Renotify Interval
				renotifyInterval?: int & >=0
				// +usage=Seconds to delay evaluation by, for metrics that arrive late
				// +ui:advanced
				// +ui:label=Evaluation Delay
				evaluationDelay?: int & >=0
				// +usage=Put the tags that triggered the monitor in the notification's title. Default: true, in Datadog
				// +ui:label=Include Tags
				includeTags?: bool
			}
			// +usage=Any other monitor options, as Datadog's DatadogMonitor documents them, merged with options
			// +ui:advanced
			// +ui:type=YAML
			// +ui:label=Extra Options
			extraOptions?: {...}
		}]
	}
}
