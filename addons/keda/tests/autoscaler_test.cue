import "vela/test"

_as: {
	definition: "keda/v1alpha1/autoscaler"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: *"Deployment" | string, metadata: name: "shop"}
}

_cpu: {name: "cpu", type: "cpu", value: 70}

"a ScaledObject on the component's workload, between one and ten replicas by default": test.#TraitRender & _as & {
	parameter: triggers: [_cpu]
	expect: outputs: scaledobject: {
		apiVersion: "keda.sh/v1alpha1"
		kind:       "ScaledObject"
		metadata: {name: "shop", annotations?: {} @exact()}
		spec: {
			scaleTargetRef: {apiVersion: "apps/v1", kind: "Deployment", name: "shop"}
			minReplicaCount: 1
			maxReplicaCount: 10
			pollingInterval: 30
			cooldownPeriod:  300
			triggers: [{name: "cpu", type: "cpu", metricType: "Utilization", metadata: {value: "70"} @exact()}]
		} @exact()
	}
}

"a StatefulSet as the target": test.#TraitRender & _as & {
	workload: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: name: "shop"}
	parameter: triggers: [_cpu]
	expect: outputs: scaledobject: spec: scaleTargetRef: {apiVersion: "apps/v1", kind: "StatefulSet", name: "shop"}
}

"memory as an average amount per pod, for one container": test.#TraitRender & _as & {
	parameter: triggers: [{name: "mem", type: "memory", metricType: "AverageValue", value: "512Mi", containerName: "app"}]
	expect: outputs: scaledobject: spec: triggers: [{type: "memory", metricType: "AverageValue", metadata: {value: "512Mi", containerName: "app"}}]
}

"prometheus, reading the prometheus-server addon": test.#TraitRender & _as & {
	parameter: triggers: [{
		name:                "requests"
		type:                "prometheus"
		serverAddress:       "http://prometheus-server.o11y-system.svc:9090"
		query:               "sum(rate(http_requests_total{app=\"shop\"}[2m]))"
		threshold:           50
		activationThreshold: 5
	}]
	expect: outputs: scaledobject: spec: triggers: [{
		name: "requests"
		type: "prometheus"
		metadata: {
			serverAddress:       "http://prometheus-server.o11y-system.svc:9090"
			query:               "sum(rate(http_requests_total{app=\"shop\"}[2m]))"
			threshold:           "50"
			activationThreshold: "5"
			ignoreNullValues:    "true"
		} @exact()
		metricType?: _|_
	}]
}

"prometheus with credentials from a TriggerAuthentication, by bearer token": test.#TraitRender & _as & {
	parameter: triggers: [{
		name:          "requests"
		type:          "prometheus"
		serverAddress: "https://prometheus.example.com"
		query:         "up"
		threshold:     1
		authMode:      "bearer"
		authentication: name: "prometheus"
	}]
	expect: outputs: scaledobject: spec: triggers: [{
		authenticationRef: {name: "prometheus", kind: "TriggerAuthentication"}
		metadata: authModes: "bearer"
	}]
}

"refuses authMode apiKey on prometheus, which only metrics-api takes": test.#TraitRender & _as & {
	parameter: triggers: [{
		name:          "requests"
		type:          "prometheus"
		serverAddress: "https://prometheus.example.com"
		query:         "up"
		threshold:     1
		authMode:      "apiKey"
		authentication: name: "prometheus"
	}]
	expect: error: =~"trigger requests: prometheus takes authMode basic, bearer, tls, custom or oauth, not apiKey"
}

"kafka consumer lag, SASL through a ClusterTriggerAuthentication": test.#TraitRender & _as & {
	parameter: triggers: [{
		name:             "orders"
		type:             "kafka"
		bootstrapServers: "kafka.kafka.svc:9092"
		consumerGroup:    "shop"
		topic:            "orders"
		sasl:             "scram_sha512"
		tls:              true
		authentication: {name: "kafka", kind: "ClusterTriggerAuthentication"}
	}]
	expect: outputs: scaledobject: spec: triggers: [{
		type: "kafka"
		authenticationRef: {name: "kafka", kind: "ClusterTriggerAuthentication"}
		metadata: {
			bootstrapServers:       "kafka.kafka.svc:9092"
			consumerGroup:          "shop"
			topic:                  "orders"
			lagThreshold:           "10"
			activationLagThreshold: "0"
			offsetResetPolicy:      "latest"
			allowIdleConsumers:     "false"
			sasl:                   "scram_sha512"
			tls:                    "enable"
		} @exact()
	}]
}

"refuses kafka SASL without authentication to read the user from": test.#TraitRender & _as & {
	parameter: triggers: [{name: "orders", type: "kafka", bootstrapServers: "kafka:9092", consumerGroup: "shop", sasl: "plaintext"}]
	expect: error: =~"trigger orders: sasl plaintext reads its user and password through authentication"
}

"rabbitmq queue length, the host without credentials": test.#TraitRender & _as & {
	parameter: triggers: [{name: "jobs", type: "rabbitmq", host: "amqp://rabbitmq.queues.svc:5672/", queueName: "jobs", authentication: name: "rabbitmq"}]
	expect: outputs: scaledobject: spec: triggers: [{
		type: "rabbitmq"
		metadata: {host: "amqp://rabbitmq.queues.svc:5672/", queueName: "jobs", mode: "QueueLength", value: "20", protocol: "auto"} @exact()
	}]
}

"refuses a rabbitmq host carrying a password": test.#TraitRender & _as & {
	parameter: triggers: [{name: "jobs", type: "rabbitmq", host: "amqp://shop:s3cret@rabbitmq:5672/", queueName: "jobs"}]
	expect: error: =~"trigger jobs: host carries credentials"
}

"refuses rabbitmq with neither a host nor authentication": test.#TraitRender & _as & {
	parameter: triggers: [{name: "jobs", type: "rabbitmq", queueName: "jobs"}]
	expect: error: =~"trigger jobs: rabbitmq needs host, or authentication giving it"
}

"aws-sqs-queue with the pod's identity": test.#TraitRender & _as & {
	parameter: triggers: [{name: "orders", type: "aws-sqs-queue", queueURL: "https://sqs.eu-west-1.amazonaws.com/111122223333/orders", awsRegion: "eu-west-1", identityOwner: "pod"}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: {
		queueURL:              "https://sqs.eu-west-1.amazonaws.com/111122223333/orders"
		awsRegion:             "eu-west-1"
		queueLength:           "5"
		activationQueueLength: "0"
		scaleOnInFlight:       "true"
		scaleOnDelayed:        "false"
		identityOwner:         "pod"
	} @exact()}]
}

"redis list length": test.#TraitRender & _as & {
	parameter: triggers: [{name: "work", type: "redis", address: "redis-master.cache.svc:6379", listName: "work", listLength: 10, databaseIndex: 1}]
	expect: outputs: scaledobject: spec: triggers: [{type: "redis", metadata: {address: "redis-master.cache.svc:6379", listName: "work", listLength: "10", databaseIndex: "1"} @exact()}]
}

"redis-streams on a consumer group's pending entries": test.#TraitRender & _as & {
	parameter: triggers: [{name: "events", type: "redis-streams", address: "redis:6379", stream: "events", consumerGroup: "shop"}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: {address: "redis:6379", stream: "events", consumerGroup: "shop", pendingEntriesCount: "5"} @exact()}]
}

"redis-streams on the stream's length, with no consumer group": test.#TraitRender & _as & {
	parameter: triggers: [{name: "events", type: "redis-streams", address: "redis:6379", stream: "events", target: 100}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: {address: "redis:6379", stream: "events", streamLength: "100"} @exact()}]
}

"gcp-pubsub on a subscription": test.#TraitRender & _as & {
	parameter: triggers: [{name: "orders", type: "gcp-pubsub", subscriptionName: "orders-shop"}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: {subscriptionName: "orders-shop", mode: "SubscriptionSize", value: "10"} @exact()}]
}

"refuses gcp-pubsub with both a subscription and a topic": test.#TraitRender & _as & {
	parameter: triggers: [{name: "orders", type: "gcp-pubsub", subscriptionName: "a", topicName: "b"}]
	expect: error: =~"exactly one of subscriptionName or topicName"
}

"azure-servicebus on a topic's subscription": test.#TraitRender & _as & {
	parameter: triggers: [{name: "orders", type: "azure-servicebus", topicName: "orders", subscriptionName: "shop", namespace: "shop-bus"}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: {topicName: "orders", subscriptionName: "shop", namespace: "shop-bus", messageCount: "5"} @exact()}]
}

"refuses an azure-servicebus topic without its subscription": test.#TraitRender & _as & {
	parameter: triggers: [{name: "orders", type: "azure-servicebus", topicName: "orders"}]
	expect: error: =~"topicName needs subscriptionName"
}

"nats-jetstream consumer lag": test.#TraitRender & _as & {
	parameter: triggers: [{name: "orders", type: "nats-jetstream", natsServerMonitoringEndpoint: "nats.nats.svc:8222", account: "$G", stream: "orders", consumer: "shop"}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: {natsServerMonitoringEndpoint: "nats.nats.svc:8222", account: "$G", stream: "orders", consumer: "shop", lagThreshold: "10"} @exact()}]
}

"metrics-api from a JSON endpoint": test.#TraitRender & _as & {
	parameter: triggers: [{name: "backlog", type: "metrics-api", url: "http://backlog.shop.svc/stats", valueLocation: "queue.depth", targetValue: 25}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: {url: "http://backlog.shop.svc/stats", valueLocation: "queue.depth", targetValue: "25", format: "json"} @exact()}]
}

"metrics-api with an API key from a TriggerAuthentication": test.#TraitRender & _as & {
	parameter: triggers: [{name: "backlog", type: "metrics-api", url: "https://backlog.example.com/stats", valueLocation: "queue.depth", targetValue: 25, authMode: "apiKey", authentication: name: "backlog"}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: authMode: "apiKey"}]
}

"kubernetes-workload follows another workload's pods": test.#TraitRender & _as & {
	parameter: triggers: [{name: "follow", type: "kubernetes-workload", podSelector: "app=backend", value: 2}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: {podSelector: "app=backend", value: "2"} @exact()}]
}

"datadog through Datadog's API": test.#TraitRender & _as & {
	parameter: triggers: [{name: "rps", type: "datadog", query: "sum:trace.http.request.hits{service:shop}.as_rate()", queryValue: 100, age: 120, authentication: name: "datadog"}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: {query: "sum:trace.http.request.hits{service:shop}.as_rate()", queryValue: "100", age: "120"} @exact()}]
}

"datadog through the Cluster Agent": test.#TraitRender & _as & {
	parameter: triggers: [{name: "rps", type: "datadog", clusterAgent: {metricName: "shop-rps", metricNamespace: "shop", targetValue: 100}, authentication: name: "datadog-agent"}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: {useClusterAgentProxy: "true", datadogMetricName: "shop-rps", datadogMetricNamespace: "shop", targetValue: "100"} @exact()}]
}

"refuses a mode the trigger's type doesn't take, naming those it does": test.#TraitRender & _as & {
	parameter: triggers: [{name: "jobs", type: "rabbitmq", host: "amqp://rabbitmq.queues.svc:5672/", queueName: "jobs", mode: "SubscriptionSize"}]
	expect: error: =~"trigger jobs: rabbitmq takes mode QueueLength or MessageRate, not SubscriptionSize"
}

"refuses datadog with neither a query nor the Cluster Agent": test.#TraitRender & _as & {
	parameter: triggers: [{name: "rps", type: "datadog", queryValue: 1}]
	expect: error: =~"trigger rps: datadog needs query, or clusterAgent to read a DatadogMetric"
}

"refuses a datadog api query field through the Cluster Agent": test.#TraitRender & _as & {
	parameter: triggers: [{name: "rps", type: "datadog", query: "x", clusterAgent: {metricName: "a", metricNamespace: "b", targetValue: 1}}]
	expect: error: =~"trigger rps: query is for a query through Datadog.s API; clusterAgent reads a DatadogMetric"
}

"refuses a field of another trigger type": test.#TraitRender & _as & {
	parameter: triggers: [{name: "cpu", type: "cpu", value: 70, query: "up"}]
	expect: error: =~"query"
}

"a cron trigger": test.#TraitRender & _as & {
	parameter: triggers: [{name: "office", type: "cron", start: "0 8 * * 1-5", end: "0 20 * * 1-5", timezone: "Europe/Dublin", replicas: 4}]
	expect: outputs: scaledobject: spec: triggers: [{type: "cron", metadata: {timezone: "Europe/Dublin", start: "0 8 * * 1-5", end: "0 20 * * 1-5", desiredReplicas: "4"} @exact()}]
}

// The cron preset.

"schedules render one cron trigger each, after the triggers": test.#TraitRender & _as & {
	parameter: {
		minReplicas: 2
		triggers: [_cpu]
		schedules: [{name: "office-hours", start: "0 8 * * 1-5", end: "0 20 * * 1-5", replicas: 10}]
	}
	expect: outputs: scaledobject: spec: {
		minReplicaCount: 2
		triggers: [{name: "cpu"}, {name: "office-hours", type: "cron", metadata: {timezone: "UTC", start: "0 8 * * 1-5", end: "0 20 * * 1-5", desiredReplicas: "10"} @exact()}]
	}
}

"schedules alone are enough": test.#TraitRender & _as & {
	parameter: schedules: [{name: "night", start: "0 22 * * *", end: "0 6 * * *", replicas: 2}]
	expect: outputs: scaledobject: spec: triggers: [{name: "night", type: "cron"}]
}

"refuses a six-field schedule, naming cronhpa's seconds": test.#TraitRender & _as & {
	parameter: schedules: [{name: "office", start: "0 0 8 * * 1-5", end: "0 20 * * 1-5", replicas: 3}]
	expect: error: =~"office: start \"0 0 8 \\* \\* 1-5\" has six fields; KEDA's cron takes five .*without cronhpa's seconds"
}

"refuses a schedule that isn't cron at all": test.#TraitRender & _as & {
	parameter: schedules: [{name: "office", start: "8am", end: "0 20 * * *", replicas: 3}]
	expect: error: =~"office: start \"8am\" is not five-field cron"
}

"refuses a schedule and a trigger of one name": test.#TraitRender & _as & {
	parameter: {triggers: [{name: "office", type: "cpu", value: 70}], schedules: [{name: "office", start: "0 8 * * *", end: "0 9 * * *", replicas: 2}]}
	expect: error: =~"names must be unique: office is used twice"
}

"refuses an autoscaler with nothing to scale on": test.#TraitRender & _as & {
	expect: error: =~"autoscaler needs at least one trigger or schedule"
}

"refuses useCachedMetrics on cpu": test.#TraitRender & _as & {
	parameter: triggers: [_cpu & {useCachedMetrics: true}]
	expect: error: =~"trigger cpu: useCachedMetrics doesn't apply to cpu"
}

"useCachedMetrics on a polled scaler": test.#TraitRender & _as & {
	parameter: triggers: [{name: "work", type: "redis", address: "redis:6379", listName: "work", useCachedMetrics: true}]
	expect: outputs: scaledobject: spec: triggers: [{useCachedMetrics: true}]
}

// Type other, checked against KEDA's scaler schema.

"other takes any scaler, its metadata passed as written": test.#TraitRender & _as & {
	parameter: triggers: [{
		name:   "builds"
		type:   "other"
		scaler: "github-runner"
		metadata: {owner: "example", runnerScope: "repo", repos: "shop", targetWorkflowQueueLength: "2"}
		authentication: name: "github"
	}]
	expect: outputs: scaledobject: spec: triggers: [{
		name: "builds"
		type: "github-runner"
		authenticationRef: {name: "github", kind: "TriggerAuthentication"}
		metadata: {owner: "example", runnerScope: "repo", repos: "shop", targetWorkflowQueueLength: "2"} @exact()
	}]
}

"other reads a setting from the workload's environment as FromEnv, where KEDA allows": test.#TraitRender & _as & {
	parameter: triggers: [{name: "builds", type: "other", scaler: "github-runner", metadata: {ownerFromEnv: "GH_OWNER", runnerScope: "org"}}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: ownerFromEnv: "GH_OWNER"}]
}

"other reaches a typed scaler's settings the form leaves out": test.#TraitRender & _as & {
	parameter: triggers: [{name: "requests", type: "other", scaler: "prometheus", metadata: {serverAddress: "http://prom:9090", query: "up", threshold: "1", customHeaders: "X-Scope-OrgID=shop"}}]
	expect: outputs: scaledobject: spec: triggers: [{type: "prometheus", metadata: customHeaders: "X-Scope-OrgID=shop"}]
}

"refuses an unknown setting, naming the ones the scaler reads": test.#TraitRender & _as & {
	parameter: triggers: [{name: "db", type: "other", scaler: "postgresql", metadata: {query: "select 1", targetQueryValue: "5", tableName: "jobs"}}]
	expect: error: =~"trigger db: postgresql has no setting tableName; it reads activationTargetQueryValue, dbName, host, port, query, sslmode, targetQueryValue, userName"
}

"refuses a setting KEDA reads only from a TriggerAuthentication": test.#TraitRender & _as & {
	parameter: triggers: [{name: "db", type: "other", scaler: "postgresql", metadata: {query: "select 1", connection: "postgres://x"}}]
	expect: error: =~"trigger db: postgresql reads connection only from a TriggerAuthentication"
}

"refuses a secret KEDA would read from either place": test.#TraitRender & _as & {
	parameter: triggers: [{name: "q", type: "other", scaler: "activemq", metadata: {managementEndpoint: "activemq:8161", destinationName: "jobs", brokerName: "b", username: "admin", password: "admin"}}]
	expect: error: =~"trigger q: password is a secret: put it in a Secret"
}

"refuses a value the setting doesn't take": test.#TraitRender & _as & {
	parameter: triggers: [{name: "builds", type: "other", scaler: "github-runner", metadata: {owner: "example", runnerScope: "team"}}]
	expect: error: =~"trigger builds: runnerScope is team; github-runner takes org, ent, repo"
}

"refuses a missing setting the scaler needs": test.#TraitRender & _as & {
	parameter: triggers: [{name: "db", type: "other", scaler: "postgresql", metadata: targetQueryValue: "5"}]
	expect: error: =~"trigger db: postgresql needs query"
}

"refuses a setting read from the environment where KEDA doesn't allow it": test.#TraitRender & _as & {
	parameter: triggers: [{name: "db", type: "other", scaler: "postgresql", metadata: {query: "select 1", queryFromEnv: "Q"}}]
	expect: error: =~"trigger db: postgresql doesn't read query from the environment"
}

"refuses a scaler KEDA doesn't have": test.#TraitRender & _as & {
	parameter: triggers: [{name: "x", type: "other", scaler: "stan", metadata: {}}]
	expect: error: =~"stan"
}

// Scaling options.

"scale to zero when idle, with fallback and behaviour": test.#TraitRender & _as & {
	parameter: {
		minReplicas:         1
		maxReplicas:         20
		scaleToZeroWhenIdle: true
		triggers: [{name: "work", type: "redis", address: "redis:6379", listName: "work"}]
		fallback: {replicas: 3}
		behavior: scaleDown: {stabilizationWindowSeconds: 600, policies: [{type: "Percent", value: 50, periodSeconds: 60}]}
		restoreReplicasOnDelete: true
		initialCooldownPeriod:   120
	}
	expect: outputs: scaledobject: spec: {
		idleReplicaCount:      0
		initialCooldownPeriod: 120
		fallback: {failureThreshold: 3, replicas: 3, behavior: "static"}
		advanced: {
			restoreToOriginalReplicaCount: true
			horizontalPodAutoscalerConfig: behavior: scaleDown: {stabilizationWindowSeconds: 600, policies: [{type: "Percent", value: 50, periodSeconds: 60}]}
		}
	}
}

"refuses scaleToZeroWhenIdle with minReplicas 0, which scales to zero already": test.#TraitRender & _as & {
	parameter: {minReplicas: 0, scaleToZeroWhenIdle: true, triggers: [_cpu]}
	expect: error: =~"scaleToZeroWhenIdle needs minReplicas of 1 or more"
}

"scaleToZeroWhenIdle false sets no idle count": test.#TraitRender & _as & {
	parameter: {scaleToZeroWhenIdle: false, triggers: [_cpu]}
	expect: outputs: scaledobject: spec: idleReplicaCount?: _|_
}

"refuses a maximum below the minimum": test.#TraitRender & _as & {
	parameter: {minReplicas: 5, maxReplicas: 3, triggers: [_cpu]}
	expect: error: =~"maxReplicas 3 is below minReplicas 5"
}

"scaling modifiers combine the triggers": test.#TraitRender & _as & {
	parameter: {
		triggers: [{name: "a", type: "redis", address: "redis:6379", listName: "a"}, {name: "b", type: "redis", address: "redis:6379", listName: "b"}]
		scalingModifiers: {formula: "a + b", target: "10"}
	}
	expect: outputs: scaledobject: spec: advanced: scalingModifiers: {formula: "a + b", target: "10", metricType: "AverageValue"}
}

"takes over an existing HPA by name": test.#TraitRender & _as & {
	parameter: {triggers: [_cpu], hpaName: "shop", transferHPAOwnership: true}
	expect: outputs: scaledobject: {
		metadata: annotations: "scaledobject.keda.sh/transfer-hpa-ownership": "true"
		spec: advanced: horizontalPodAutoscalerConfig: name: "shop"
	}
}

"refuses transferHPAOwnership without the HPA's name": test.#TraitRender & _as & {
	parameter: {triggers: [_cpu], transferHPAOwnership: true}
	expect: error: =~"transferHPAOwnership needs hpaName"
}

// Pause.

"pause holds scaling both ways": test.#TraitRender & _as & {
	parameter: {triggers: [_cpu], pause: {}}
	expect: outputs: scaledobject: metadata: annotations: {"autoscaling.keda.sh/paused": "true"} @exact()
}

"pause at a replica count": test.#TraitRender & _as & {
	parameter: {triggers: [_cpu], pause: replicas: 2}
	expect: outputs: scaledobject: metadata: annotations: {"autoscaling.keda.sh/paused": "true", "autoscaling.keda.sh/paused-replicas": "2"} @exact()
}

"pause scaling in only": test.#TraitRender & _as & {
	parameter: {triggers: [_cpu], pause: {enabled: false, scaleIn: true}}
	expect: outputs: scaledobject: metadata: annotations: {"autoscaling.keda.sh/paused-scale-in": "true"} @exact()
}

"pause scaling out only": test.#TraitRender & _as & {
	parameter: {triggers: [_cpu], pause: {enabled: false, scaleOut: true}}
	expect: outputs: scaledobject: metadata: annotations: {"autoscaling.keda.sh/paused-scale-out": "true"} @exact()
}

"refuses one direction beside a full pause": test.#TraitRender & _as & {
	parameter: {triggers: [_cpu], pause: {scaleIn: true}}
	expect: error: =~"pause: enabled holds scaling both ways already"
}

"pause enabled false with nothing else pauses nothing": test.#TraitRender & _as & {
	parameter: {triggers: [_cpu], pause: enabled: false}
	expect: outputs: scaledobject: metadata: annotations?: {} @exact()
}

// Status, from the ScaledObject's conditions.

"healthy and active, naming the active triggers by their names": test.#TraitStatus & _as & {
	parameter: triggers: [_cpu]
	// KEDA keys triggersActivity by metric name, s<index>-<type>, the index into spec.triggers.
	observed: outputs: scaledobject: {
		spec: triggers: [{name: "requests", type: "prometheus"}, {name: "office-hours", type: "cron"}, {name: "queue", type: "redis"}]
		status: {
			conditions: [{type: "Ready", status: "True"}, {type: "Active", status: "True"}, {type: "Fallback", status: "False"}, {type: "Paused", status: "False"}]
			triggersActivity: {"s0-prometheus": isActive: true, "s1-cron-Europe-Dublin-08xx1-5-020xx1-5": isActive: true, "s2-redis-work": isActive: false}
			hpaName: "keda-hpa-shop"
		}
	}
	expect: {
		healthy: true
		message: "Active: requests, office-hours"
		details: {active: "true", hpa: "keda-hpa-shop"}
	}
}

"healthy and idle": test.#TraitStatus & _as & {
	parameter: triggers: [_cpu]
	observed: outputs: scaledobject: status: conditions: [{type: "Ready", status: "True"}, {type: "Active", status: "False"}]
	expect: {healthy: true, message: "Idle", details: active: "false"}
}

"not healthy when KEDA can't read a trigger, saying why": test.#TraitStatus & _as & {
	parameter: triggers: [_cpu]
	observed: outputs: scaledobject: status: conditions: [{type: "Ready", status: "False", reason: "ScaledObjectCheckFailed", message: "Target resource doesn't exist"}]
	expect: {healthy: false, message: "Not ready: Target resource doesn't exist"}
}

"waiting before KEDA reports": test.#TraitStatus & _as & {
	parameter: triggers: [_cpu]
	observed: outputs: scaledobject: status: {}
	expect: {healthy: false, message: "Waiting for KEDA"}
}

"in fallback, still healthy, saying so": test.#TraitStatus & _as & {
	parameter: triggers: [_cpu]
	observed: outputs: scaledobject: status: conditions: [{type: "Ready", status: "True"}, {type: "Fallback", status: "True"}, {type: "Active", status: "True"}]
	expect: {healthy: true, message: =~"^Fallback"}
}

"paused, at its replica count": test.#TraitStatus & _as & {
	parameter: {triggers: [_cpu], pause: replicas: 2}
	observed: outputs: scaledobject: status: {
		conditions: [{type: "Ready", status: "True"}, {type: "Paused", status: "True"}]
		pausedReplicaCount: 2
	}
	expect: {healthy: true, message: "Paused at 2 replicas", details: pausedReplicas: "2"}
}

"targets the component's workload by the component's name when the workload doesn't name itself, as webservice's doesn't": test.#TraitRender & {
	definition: "keda/v1alpha1/autoscaler"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", spec: replicas: 1}
	parameter: triggers: [_cpu]
	expect: outputs: scaledobject: spec: scaleTargetRef: {apiVersion: "apps/v1", kind: "Deployment", name: "shop"}
}

"active on a metric whose name it can't place, naming the metric": test.#TraitStatus & _as & {
	parameter: triggers: [_cpu]
	observed: outputs: scaledobject: status: {
		conditions: [{type: "Ready", status: "True"}, {type: "Active", status: "True"}]
		triggersActivity: "custom-metric": isActive: true
	}
	expect: message: "Active: custom-metric"
}
