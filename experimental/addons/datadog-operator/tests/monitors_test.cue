import "vela/test"

_monitors: {
	definition: "datadog-operator/v1alpha1/monitors"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop"}
}

_k8s: "kube_namespace:shop,kube_deployment:shop"
_apm: "service:shop,env:prod"

"the Kubernetes presets by default, one DatadogMonitor each, scoped to the workload": test.#TraitRender & _monitors & {
	parameter: env: "prod"
	expect: outputs: {
		"monitor-restarts": {
			apiVersion: "datadoghq.com/v1alpha1"
			kind:       "DatadogMonitor"
			metadata: name: "shop-restarts"
			spec: {
				name:    "shop-restarts"
				type:    "query alert"
				query:   "change(max(last_10m),10m_ago):sum:kubernetes_state.container.restarts{\(_k8s)} > 3"
				message: "Deployment shop in namespace shop: containers restarted more than 3 times in 10m."
				tags: ["service:shop", "env:prod"]
				options: {
					thresholds: {critical: "3"} @exact()
				}
			} @exact()
		}
		"monitor-crashloop": spec: {
			name:    "shop-crashloop"
			type:    "query alert"
			query:   "max(last_10m):max:kubernetes_state.container.status_report.count.waiting{\(_k8s),reason:crashloopbackoff} >= 1"
			message: "Deployment shop in namespace shop: a container is in CrashLoopBackOff."
			options: {
				thresholds: {critical: "1"} @exact()
			}
		}
		"monitor-unavailable": spec: {
			name:    "shop-unavailable"
			query:   "min(last_10m):max:kubernetes_state.deployment.replicas_unavailable{\(_k8s)} >= 1"
			message: "Deployment shop in namespace shop: 1 or more replicas unavailable for 10m."
			options: {
				thresholds: {critical: "1"} @exact()
			}
		}
		"monitor-error-rate"?: _|_
		"monitor-latency"?:    _|_
	}
}

"the APM presets, on the service's trace metrics for the operation, in percent and seconds": test.#TraitRender & _monitors & {
	parameter: {
		env: "prod"
		errorRate: enabled: true
		latency: enabled:   true
	}
	expect: outputs: {
		"monitor-error-rate": spec: {
			name:    "shop-error-rate"
			type:    "query alert"
			query:   "sum(last_10m):(sum:trace.http.request.errors{\(_apm)}.as_count() / sum:trace.http.request.hits{\(_apm)}.as_count()) * 100 > 5"
			message: "Service shop in prod: more than 5% of http.request requests failed in 10m."
			options: {
				thresholds: {critical: "5"} @exact()
			}
		}
		"monitor-latency": spec: {
			name:    "shop-latency"
			type:    "query alert"
			query:   "percentile(last_10m):p99:trace.http.request{\(_apm)} > 1"
			message: "Service shop in prod: p99 latency of http.request over 1s in 10m."
			options: {
				thresholds: {critical: "1"} @exact()
			}
		}
	}
}

"the service and operation set, with thresholds, a warning, a window and a percentile": test.#TraitRender & _monitors & {
	parameter: {
		env:       "staging"
		service:   "storefront"
		operation: "servlet.request"
		errorRate: {enabled: true, critical: 2.5, warning: 1, window: "30m"}
		latency: {enabled: true, percentile: "p95", critical: 0.5, warning: 0.3, window: "5m"}
	}
	expect: outputs: {
		"monitor-error-rate": spec: {
			query: "sum(last_30m):(sum:trace.servlet.request.errors{service:storefront,env:staging}.as_count() / sum:trace.servlet.request.hits{service:storefront,env:staging}.as_count()) * 100 > 2.5"
			tags: ["service:storefront", "env:staging"]
			options: {
				thresholds: {critical: "2.5", warning: "1"} @exact()
			}
		}
		"monitor-latency": spec: {
			query:   "percentile(last_5m):p95:trace.servlet.request{service:storefront,env:staging} > 0.5"
			message: "Service storefront in staging: p95 latency of servlet.request over 0.5s in 5m."
			options: {
				thresholds: {critical: "0.5", warning: "0.3"} @exact()
			}
		}
	}
}

"restarts and unavailable take their thresholds, window and message": test.#TraitRender & _monitors & {
	parameter: {
		env: "prod"
		restarts: {critical: 5, warning: 2, window: "30m", message: "Shop keeps restarting."}
		unavailable: {critical: 2, window: "15m"}
	}
	expect: outputs: {
		"monitor-restarts": spec: {
			query:   "change(max(last_30m),30m_ago):sum:kubernetes_state.container.restarts{\(_k8s)} > 5"
			message: "Shop keeps restarting."
			options: {
				thresholds: {critical: "5", warning: "2"} @exact()
			}
		}
		"monitor-unavailable": spec: query: "min(last_15m):max:kubernetes_state.deployment.replicas_unavailable{\(_k8s)} >= 2"
	}
}

"recipients end every message, and priority and tags reach every monitor": test.#TraitRender & _monitors & {
	parameter: {
		env: "prod"
		recipients: ["@slack-shop-alerts", "@pagerduty-shop", "@oncall@example.com"]
		priority: 2
		tags: ["team:shop"]
		crashLoop: enabled:   false
		unavailable: enabled: false
	}
	expect: outputs: {
		"monitor-restarts": spec: {
			message:  "Deployment shop in namespace shop: containers restarted more than 3 times in 10m.\n\n@slack-shop-alerts @pagerduty-shop @oncall@example.com"
			priority: 2
			tags: ["service:shop", "env:prod", "team:shop"]
		}
		"monitor-crashloop"?:   _|_
		"monitor-unavailable"?: _|_
	}
}

"custom monitors in the monitor component's shape, with the trait's recipients, priority and tags": test.#TraitRender & _monitors & {
	parameter: {
		env: "prod"
		recipients: ["@slack-shop-alerts"]
		priority: 3
		tags: ["team:shop"]
		restarts: enabled:    false
		crashLoop: enabled:   false
		unavailable: enabled: false
		custom: [{
			name:    "queue"
			title:   "Shop queue backing up"
			query:   "avg(last_5m):avg:rabbitmq.queue.messages{queue:orders} > 1000"
			message: "The orders queue is backing up."
			tags: ["queue:orders"]
			options: {thresholds: {critical: 1000, warning: 500}, notifyNoData: true, noDataTimeframe: 10}
			extraOptions: timeoutH: 24
		}, {
			name:     "cpu"
			type:     "query alert"
			query:    "avg(last_5m):avg:kubernetes.cpu.usage.total{kube_deployment:shop} > 800000000"
			message:  "CPU is high."
			priority: 1
		}]
	}
	expect: outputs: {
		"monitor-queue": {
			metadata: name: "shop-queue"
			spec: {
				name:     "Shop queue backing up"
				type:     "metric alert"
				query:    "avg(last_5m):avg:rabbitmq.queue.messages{queue:orders} > 1000"
				message:  "The orders queue is backing up.\n\n@slack-shop-alerts"
				priority: 3
				tags: ["service:shop", "env:prod", "team:shop", "queue:orders"]
				options: {thresholds: {critical: "1000", warning: "500"}, notifyNoData: true, noDataTimeframe: 10, timeoutH: 24} @exact()
			} @exact()
		}
		"monitor-cpu": spec: {name: "shop-cpu", type: "query alert", priority: 1}
		"monitor-restarts"?: _|_
	}
}

"a StatefulSet's unavailable replicas are its desired less its ready": test.#TraitRender & {
	definition: "datadog-operator/v1alpha1/monitors"
	context: {name: "db", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: name: "db"}
	parameter: env: "prod"
	expect: outputs: {
		"monitor-restarts": spec: query:      "change(max(last_10m),10m_ago):sum:kubernetes_state.container.restarts{kube_namespace:shop,kube_stateful_set:db} > 3"
		"monitor-unavailable": spec: query:   "min(last_10m):max:kubernetes_state.statefulset.replicas_desired{kube_namespace:shop,kube_stateful_set:db} - max:kubernetes_state.statefulset.replicas_ready{kube_namespace:shop,kube_stateful_set:db} >= 1"
		"monitor-unavailable": spec: message: "StatefulSet db in namespace shop: 1 or more replicas unavailable for 10m."
	}
}

"a DaemonSet's unavailable pods": test.#TraitRender & {
	definition: "datadog-operator/v1alpha1/monitors"
	context: {name: "agent", namespace: "infra"}
	workload: {apiVersion: "apps/v1", kind: "DaemonSet", metadata: name: "agent"}
	parameter: env: "prod"
	expect: outputs: {
		"monitor-crashloop": spec: query:   "max(last_10m):max:kubernetes_state.container.status_report.count.waiting{kube_namespace:infra,kube_daemon_set:agent,reason:crashloopbackoff} >= 1"
		"monitor-unavailable": spec: query: "min(last_10m):max:kubernetes_state.daemonset.daemons_unavailable{kube_namespace:infra,kube_daemon_set:agent} >= 1"
	}
}

"a CronJob's pods, through their jobs, with no unavailable monitor": test.#TraitRender & {
	definition: "datadog-operator/v1alpha1/monitors"
	context: {name: "report", namespace: "shop"}
	workload: {apiVersion: "batch/v1", kind: "CronJob", metadata: name: "report"}
	parameter: env: "prod"
	expect: outputs: {
		"monitor-restarts": spec: query:  "change(max(last_10m),10m_ago):sum:kubernetes_state.container.restarts{kube_namespace:shop,kube_cronjob:report} > 3"
		"monitor-crashloop": spec: query: "max(last_10m):max:kubernetes_state.container.status_report.count.waiting{kube_namespace:shop,kube_cronjob:report,reason:crashloopbackoff} >= 1"
		"monitor-unavailable"?: _|_
	}
}

"a Job's pods": test.#TraitRender & {
	definition: "datadog-operator/v1alpha1/monitors"
	context: {name: "migrate", namespace: "shop"}
	workload: {apiVersion: "batch/v1", kind: "Job", metadata: name: "migrate"}
	parameter: env: "prod"
	expect: outputs: {
		"monitor-restarts": spec: query: "change(max(last_10m),10m_ago):sum:kubernetes_state.container.restarts{kube_namespace:shop,kube_job:migrate} > 3"
		"monitor-unavailable"?: _|_
	}
}

"a workload rendered without a name, as webservice renders its Deployment, is the component's": test.#TraitRender & {
	definition: "datadog-operator/v1alpha1/monitors"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment"}
	parameter: env: "prod"
	expect: outputs: "monitor-unavailable": spec: query: "min(last_10m):max:kubernetes_state.deployment.replicas_unavailable{\(_k8s)} >= 1"
}

"refuses a trait with every preset off and no custom monitor": test.#TraitRender & _monitors & {
	parameter: {env: "prod", restarts: enabled: false, crashLoop: enabled: false, unavailable: enabled: false}
	expect: error: =~"no monitors: turn a preset on or add one under custom"
}

"refuses a warning that alerts after the critical threshold": test.#TraitRender & _monitors & {
	parameter: {env: "prod", errorRate: {enabled: true, critical: 5, warning: 5}}
	expect: error: =~"errorRate.warning 5 must be below its critical 5"
}

"refuses an error rate over 100%": test.#TraitRender & _monitors & {
	parameter: {env: "prod", errorRate: {enabled: true, critical: 150}}
	expect: error: =~"invalid value 150"
}

"refuses a custom monitor named as a preset": test.#TraitRender & _monitors & {
	parameter: {env: "prod", custom: [{name: "restarts", query: "q", message: "m"}]}
	expect: error: =~"custom monitor restarts has a preset's name"
}

"refuses two custom monitors of one name": test.#TraitRender & _monitors & {
	parameter: {env: "prod", custom: [{name: "cpu", query: "q", message: "m"}, {name: "cpu", query: "q2", message: "m"}]}
	expect: error: =~"custom monitor cpu is named twice"
}

"refuses a recipient without its @": test.#TraitRender & _monitors & {
	parameter: {env: "prod", recipients: ["slack-shop"]}
	expect: error: =~#"invalid value "slack-shop""#
}

"fails to render without env, which tags every monitor": test.#TraitRender & _monitors & {
	parameter: {}
	expect: error: =~"_tags.1: invalid interpolation: non-concrete value"
}

"applies to the workloads the service trait does": test.#CrateRender & {
	crate: "../crates/datadog-operator"
	expect: definitions: TraitDefinition: "datadog-operator-v1alpha1-monitors": spec: appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "cronjobs.batch", "jobs.batch"]
}

_restartsMonitor: status: {id: 101, monitorState: "OK", conditions: [{type: "Created", status: "True"}]}

"healthy once every monitor is synced, an alerting one included, its state in details": test.#TraitStatus & _monitors & {
	parameter: env: "prod"
	observed: outputs: {
		"monitor-restarts": _restartsMonitor
		"monitor-crashloop": status: {id: 102, monitorState: "Alert", conditions: [{type: "Created", status: "True"}]}
		"monitor-unavailable": status: {id: 103, monitorState: "No Data", conditions: [{type: "Created", status: "True"}]}
	}
	expect: {
		healthy: true
		message: "3 monitors synced to Datadog; alerting: shop-crashloop"
		details: {"shop-restarts": "OK, id 101", "shop-crashloop": "Alert, id 102", "shop-unavailable": "No Data, id 103"} @exact()
	}
}

"all quiet says so": test.#TraitStatus & _monitors & {
	parameter: {env: "prod", crashLoop: enabled: false, unavailable: enabled: false}
	observed: outputs: "monitor-restarts": _restartsMonitor
	expect: {healthy: true, message: "1 monitor synced to Datadog"}
}

"not healthy while a monitor reports an error, naming it": test.#TraitStatus & _monitors & {
	parameter: env: "prod"
	observed: outputs: {
		"monitor-restarts": _restartsMonitor
		"monitor-crashloop": status: conditions: [{type: "Error", status: "True", message: "error creating monitor: 403 Forbidden"}]
		"monitor-unavailable": _restartsMonitor
	}
	expect: {
		healthy: false
		message: "shop-crashloop: error creating monitor: 403 Forbidden"
		details: "shop-crashloop": "Error"
	}
}

"waiting for the operator names the switch that turns its controller on": test.#TraitStatus & _monitors & {
	parameter: env: "prod"
	observed: outputs: "monitor-restarts": _restartsMonitor
	expect: {
		healthy: false
		message: "Waiting for the Datadog Operator: 1 of 3 monitors synced; its monitor controller is on with the addon's apiResources.monitors"
		details: {"shop-restarts": "OK, id 101", "shop-crashloop": "Pending", "shop-unavailable": "Pending"} @exact()
	}
}
