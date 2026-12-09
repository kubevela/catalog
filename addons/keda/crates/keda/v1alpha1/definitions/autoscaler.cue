import (
	"list"
	"strings"
)

autoscaler: {
	type:        "trait"
	alias:       "KEDA Autoscaler"
	description: "Scales the component's workload with KEDA, through a ScaledObject: on CPU or memory, a Prometheus query, a queue or stream's backlog, a metrics API, Datadog, cron windows or any other KEDA scaler, down to zero where the triggers allow. Use it instead of hpa, cpuscaler or scaler, not beside them."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps"]
		// Each of these makes or drives the HPA KEDA would make, or sets replicas KEDA would change back.
		conflictsWith: ["hpa", "cpuscaler", "scaler", "keda-auto-scaler", "keda-v1alpha1-autoscaler", "keda-v1alpha1-http-autoscaler", "datadog-operator-v1alpha1-autoscaler"]
		podDisruptive: false
		status: {
			healthPolicy: #"""
				_conditions: *context.outputs.scaledobject.status.conditions | []
				isHealth: len([for c in _conditions if c.type == "Ready" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				import (
					"regexp"
					"strconv"
					"strings"
				)

				_s: *context.outputs.scaledobject.status | {}
				_conditions: *_s.conditions | []
				_is: {for c in _conditions {(c.type): c}}
				_true: {for k, c in _is {(k): c.status == "True"}}
				_activity: *_s.triggersActivity | {}
				_spec: *context.outputs.scaledobject.spec.triggers | []
				// KEDA keys activity by metric name, s<index>-..., the index into spec.triggers.
				_active: [for n, a in _activity if a.isActive {
					[
						if regexp.Match("^s[0-9]+-", n) {
							let I = strconv.Atoi(regexp.FindSubmatch("^s([0-9]+)-", n)[1])
							[if I < len(_spec) if _spec[I].name != _|_ {_spec[I].name}, n][0]
						},
						n,
					][0]
				}]
				_paused: [if _s.pausedReplicaCount != _|_ {"Paused at \(_s.pausedReplicaCount) replicas"}, "Paused"][0]
				message: [
					if _is.Ready != _|_ if !_true.Ready if _is.Ready.message != _|_ {"Not ready: \(_is.Ready.message)"},
					if _is.Ready == _|_ {"Waiting for KEDA"},
					if _is.Ready != _|_ if !_true.Ready {"Not ready"},
					if _is.Paused != _|_ if _true.Paused {_paused},
					if _is.Fallback != _|_ if _true.Fallback {"Fallback: KEDA can't read the triggers, so it holds the fallback replicas"},
					if _is.Active != _|_ if _true.Active if len(_active) > 0 {"Active: \(strings.Join(_active, ", "))"},
					if _is.Active != _|_ if _true.Active {"Active"},
					"Idle",
				][0]
				"""#
			details: #"""
				$s: *context.outputs.scaledobject.status | {}
				$conditions: *$s.conditions | []
				for c in $conditions if c.type == "Active" {active: c.status == "True"}
				if $s.hpaName != _|_ {hpa: $s.hpaName}
				if $s.pausedReplicaCount != _|_ {pausedReplicas: "\($s.pausedReplicaCount)"}
				"""#
		}
	}
}

template: {
	_t: #Triggers & {
		triggers: *parameter.triggers | []
		schedules: *parameter.schedules | []
	}
	_pause: *parameter.pause | {enabled: false, scaleIn: false, scaleOut: false}

	errs: [
		if len(_t.out) == 0 {"autoscaler needs at least one trigger or schedule"},
		if parameter.maxReplicas < parameter.minReplicas {"maxReplicas \(parameter.maxReplicas) is below minReplicas \(parameter.minReplicas)"},
		if parameter.scaleToZeroWhenIdle if parameter.minReplicas == 0 {"scaleToZeroWhenIdle needs minReplicas of 1 or more: with minReplicas 0 the workload already scales to zero when no trigger is active"},
		if _pause.enabled if _pause.scaleIn || _pause.scaleOut {"pause: enabled holds scaling both ways already; set scaleIn or scaleOut alone to hold one way"},
		if !_pause.enabled if _pause.replicas != _|_ {"pause: replicas needs enabled"},
		if parameter.transferHPAOwnership if parameter.hpaName == _|_ {"transferHPAOwnership needs hpaName, the HPA KEDA takes over"},
		for p in _t.problems {p},
	]

	outputs: scaledobject: {
		apiVersion: "keda.sh/v1alpha1"
		kind:       "ScaledObject"
		metadata: {
			name: context.name
			let A = [
				if _pause.enabled {["autoscaling.keda.sh/paused", "true"]},
				if _pause.enabled if _pause.replicas != _|_ {["autoscaling.keda.sh/paused-replicas", "\(_pause.replicas)"]},
				if _pause.scaleIn {["autoscaling.keda.sh/paused-scale-in", "true"]},
				if _pause.scaleOut {["autoscaling.keda.sh/paused-scale-out", "true"]},
				if parameter.transferHPAOwnership {["scaledobject.keda.sh/transfer-hpa-ownership", "true"]},
			]
			if len(A) > 0 {annotations: {for a in A {(a[0]): a[1]}}}
		}
		spec: {
			scaleTargetRef: {apiVersion: context.output.apiVersion, kind: context.output.kind, name: *context.output.metadata.name | context.name}
			minReplicaCount: parameter.minReplicas
			maxReplicaCount: parameter.maxReplicas
			if parameter.scaleToZeroWhenIdle {idleReplicaCount: 0}
			pollingInterval: parameter.pollingInterval
			cooldownPeriod:  parameter.cooldownPeriod
			if parameter.initialCooldownPeriod != _|_ {initialCooldownPeriod: parameter.initialCooldownPeriod}
			if parameter.fallback != _|_ {
				fallback: {
					failureThreshold: parameter.fallback.failureThreshold
					replicas:         parameter.fallback.replicas
					behavior:         parameter.fallback.behavior
				}
			}
			if parameter.behavior != _|_ || parameter.scalingModifiers != _|_ || parameter.hpaName != _|_ || parameter.restoreReplicasOnDelete {
				advanced: {
					if parameter.restoreReplicasOnDelete {restoreToOriginalReplicaCount: true}
					if parameter.behavior != _|_ || parameter.hpaName != _|_ {
						horizontalPodAutoscalerConfig: {
							if parameter.hpaName != _|_ {name: parameter.hpaName}
							if parameter.behavior != _|_ {behavior: parameter.behavior}
						}
					}
					if parameter.scalingModifiers != _|_ {scalingModifiers: parameter.scalingModifiers}
				}
			}
			triggers: _t.out
		}
	}

	#Rules: {
		// +usage=Seconds of past recommendations to weigh before changing, from 0 to 3600
		// +ui:label=Stabilization Window Seconds
		stabilizationWindowSeconds?: int & >=0 & <=3600
		// +usage=Which policy wins when several allow a change: Max, Min or Disabled (no change this way)
		// +ui:label=Select Policy
		selectPolicy?: "Max" | "Min" | "Disabled"
		// +usage=How fast replicas may change: by so many pods or percent in each period
		// +ui:label=Policies
		// +ui:itemLabel=type
		policies?: [...{
			// +usage=Pods or Percent
			// +ui:label=Type
			type: "Pods" | "Percent"
			// +usage=How many pods, or what percentage, in one period
			// +ui:label=Value
			value: int & >=1
			// +usage=The period, in seconds, from 1 to 1800
			// +ui:label=Period Seconds
			periodSeconds: int & >=1 & <=1800
		}]
	}

	parameter: {
		// +usage=Fewest replicas while any trigger is active, or always without scaleToZeroWhenIdle. 0 scales the workload to zero when no trigger is active (cpu and memory alone can't wake it)
		// +ui:label=Min Replicas
		minReplicas: *1 | int & >=0
		// +usage=Most replicas
		// +ui:label=Max Replicas
		maxReplicas: *10 | int & >=1
		// +usage=Scale to zero while no trigger is active, and back to at least minReplicas once one is. Needs minReplicas of 1 or more
		// +ui:advanced
		// +ui:label=Scale to Zero When Idle
		scaleToZeroWhenIdle: *false | bool
		// +usage=Seconds between KEDA's checks of each trigger
		// +ui:label=Polling Interval
		pollingInterval: *30 | int & >=1
		// +usage=Seconds after the last active trigger before scaling to zero
		// +ui:label=Cooldown Period
		cooldownPeriod: *300 | int & >=0
		// +usage=Seconds after the ScaledObject is created before the cooldown first applies
		// +ui:advanced
		// +ui:label=Initial Cooldown Period
		initialCooldownPeriod?: int & >=0
		// +usage=What to scale on. KEDA scales to the highest replica count any trigger asks for
		// +ui:label=Triggers
		// +ui:rowKey=name
		// +ui:itemLabel=name
		triggers?: [...#Trigger]
		// +usage=Cron windows holding at least so many replicas, as KEDA's cron scaler: between start and end the workload runs at least replicas, and outside every window as the triggers and minReplicas say
		// +ui:label=Schedules
		// +ui:rowKey=name
		// +ui:itemLabel=name
		schedules?: [...#Schedule]
		// +usage=Replicas to hold when a trigger keeps failing
		// +ui:advanced
		// +ui:label=Fallback
		fallback?: {
			// +usage=Failed reads in a row before falling back
			// +ui:label=Failure Threshold
			failureThreshold: *3 | int & >=1
			// +usage=Replicas to hold
			// +ui:label=Replicas
			replicas: int & >=0
			// +usage=static holds replicas; currentReplicas holds what runs now; currentReplicasIfHigher or IfLower the larger or smaller of the two
			// +ui:label=Behavior
			// +ui:optionLabel=static:Static
			// +ui:optionLabel=currentReplicas:Current Replicas
			// +ui:optionLabel=currentReplicasIfHigher:Current Replicas If Higher
			// +ui:optionLabel=currentReplicasIfLower:Current Replicas If Lower
			behavior: *"static" | "currentReplicas" | "currentReplicasIfHigher" | "currentReplicasIfLower"
		}
		// +usage=How fast the HPA KEDA makes scales up and down
		// +ui:advanced
		// +ui:label=Behavior
		behavior?: {
			// +usage=Scaling up
			// +ui:label=Scale Up
			scaleUp?: #Rules
			// +usage=Scaling down
			// +ui:label=Scale Down
			scaleDown?: #Rules
		}
		// +usage=Set the workload back to the replicas it had when the autoscaler is removed
		// +ui:advanced
		// +ui:label=Restore Replicas On Delete
		restoreReplicasOnDelete: *false | bool
		// +usage=Hold autoscaling where it is, for a maintenance window or an incident
		// +ui:label=Pause
		pause?: {
			// +usage=Hold scaling both ways
			// +ui:label=Enabled
			enabled: *true | bool
			// +usage=With enabled, scale to this many replicas and hold them there
			// +ui:label=Replicas
			replicas?: int & >=0
			// +usage=Without enabled, hold scaling in only
			// +ui:label=Scale In
			scaleIn: *false | bool
			// +usage=Without enabled, hold scaling out only
			// +ui:label=Scale Out
			scaleOut: *false | bool
		}
		// +usage=Combine the triggers' metrics into one with a formula, and scale on that
		// +ui:advanced
		// +ui:label=Scaling Modifiers
		scalingModifiers?: {
			// +usage=An expression over the triggers by name, such as (queue + backlog) / 2
			// +ui:label=Formula
			formula: string & =~"."
			// +usage=The formula's value per replica to scale on
			// +ui:label=Target
			target: string & =~"."
			// +usage=The value above which the workload scales up from zero
			// +ui:label=Activation Target
			activationTarget?: string
			// +usage=AverageValue (per replica) or Value (for the whole workload)
			// +ui:label=Metric Type
			metricType: *"AverageValue" | "Value"
		}
		// +usage=Name of the HPA KEDA makes. Default: keda-hpa- and the component's name
		// +ui:advanced
		// +ui:label=HPA Name
		hpaName?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=Take over the HPA named hpaName, rather than refusing a workload another HPA scales
		// +ui:advanced
		// +ui:label=Transfer HPA Ownership
		transferHPAOwnership: *false | bool
	}

	// --- keda triggers: synced from hack/keda-scalers by hack/keda-scalers/sync.sh, do not edit ---
	// #Trigger is one KEDA trigger as a definition takes it: a typed form for the common scalers, and type other for the
	// rest, whose metadata is checked against KEDA's scaler schema in _scalers.
	#Trigger: {
		// +usage=Name of the trigger, unique in the list. KEDA reports each trigger's activity under it
		// +ui:label=Name
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=What to scale on: cpu or memory use, a Prometheus query, a queue or stream's backlog, a metrics API, a count of pods, Datadog, a cron window, an AWS, GCP or Azure service, or other for any other KEDA scaler
		// +ui:label=Type
		// +ui:optionLabel=cpu:CPU
		// +ui:optionLabel=memory:Memory
		// +ui:optionLabel=prometheus:Prometheus
		// +ui:optionLabel=kafka:Kafka
		// +ui:optionLabel=rabbitmq:RabbitMQ
		// +ui:optionLabel=aws-sqs-queue:AWS SQS Queue
		// +ui:optionLabel=redis:Redis List
		// +ui:optionLabel=redis-streams:Redis Streams
		// +ui:optionLabel=gcp-pubsub:GCP Pub/Sub
		// +ui:optionLabel=azure-servicebus:Azure Service Bus
		// +ui:optionLabel=nats-jetstream:NATS JetStream
		// +ui:optionLabel=metrics-api:Metrics API
		// +ui:optionLabel=kubernetes-workload:Kubernetes Workload
		// +ui:optionLabel=datadog:Datadog
		// +ui:optionLabel=cron:Cron Window
		// +ui:optionLabel=aws-cloudwatch:AWS CloudWatch
		// +ui:optionLabel=aws-dynamodb:AWS DynamoDB
		// +ui:optionLabel=aws-dynamodb-streams:AWS DynamoDB Streams
		// +ui:optionLabel=aws-kinesis-stream:AWS Kinesis Stream
		// +ui:optionLabel=azure-app-insights:Azure Application Insights
		// +ui:optionLabel=azure-blob:Azure Blob Storage
		// +ui:optionLabel=azure-cosmosdb:Azure Cosmos DB
		// +ui:optionLabel=azure-data-explorer:Azure Data Explorer
		// +ui:optionLabel=azure-eventhub:Azure Event Hubs
		// +ui:optionLabel=azure-log-analytics:Azure Log Analytics
		// +ui:optionLabel=azure-monitor:Azure Monitor
		// +ui:optionLabel=azure-pipelines:Azure Pipelines
		// +ui:optionLabel=azure-queue:Azure Queue Storage
		// +ui:optionLabel=gcp-cloudtasks:GCP Cloud Tasks (deprecated by KEDA)
		// +ui:optionLabel=gcp-spanner:GCP Spanner
		// +ui:optionLabel=gcp-stackdriver:GCP Stackdriver (deprecated by KEDA)
		// +ui:optionLabel=gcp-storage:GCP Storage
		// +ui:optionLabel=other:Other KEDA Scaler
		type: "cpu" | "memory" | "prometheus" | "kafka" | "rabbitmq" | "aws-sqs-queue" | "redis" | "redis-streams" | "gcp-pubsub" | "azure-servicebus" | "nats-jetstream" | "metrics-api" | "kubernetes-workload" | "datadog" | "cron" | "aws-cloudwatch" | "aws-dynamodb" | "aws-dynamodb-streams" | "aws-kinesis-stream" | "azure-app-insights" | "azure-blob" | "azure-cosmosdb" | "azure-data-explorer" | "azure-eventhub" | "azure-log-analytics" | "azure-monitor" | "azure-pipelines" | "azure-queue" | "gcp-cloudtasks" | "gcp-spanner" | "gcp-stackdriver" | "gcp-storage" | "other"
		// +usage=The TriggerAuthentication or ClusterTriggerAuthentication holding the credentials this trigger reads, such as one from the keda/v1alpha1/trigger-auth component
		// +ui:label=Authentication
		authentication?: {
			// +usage=The TriggerAuthentication's name: a keda/v1alpha1/trigger-auth component's is its own name
			// +ui:label=Name
			// +ui:type=ComponentSelect
			name: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=TriggerAuthentication, in this namespace, or ClusterTriggerAuthentication
			// +ui:label=Kind
			kind: *"TriggerAuthentication" | "ClusterTriggerAuthentication"
		}
		// +usage=Serve the HPA the value KEDA last read, rather than asking the source each time the HPA does. Not for cpu, memory or cron
		// +ui:advanced
		// +ui:label=Use Cached Metrics
		useCachedMetrics: *false | bool

		if type == "cpu" || type == "memory" {
			// +usage=Utilization, a percentage of the pods' requests (the containers need requests set), or AverageValue, an amount per pod
			// +ui:label=Metric Type
			metricType: *"Utilization" | "AverageValue"
			// +usage=The target: a percentage for Utilization, such as 70, or a quantity for AverageValue, such as 500m or 512Mi
			// +ui:label=Value
			value: int & >=1 | =~"^[0-9]+(\\.[0-9]+)?(m|[KMGTPE]i|[kMGTPE])?$"
			// +usage=Scale on one container's use rather than the whole pod's
			// +ui:label=Container
			containerName?: string
		}
		if type == "prometheus" {
			// +usage=Prometheus' URL, such as http://prometheus-server.o11y-system.svc:9090 for the prometheus-server addon
			// +ui:label=Server Address
			// +ui:placeholder=http://prometheus-server.o11y-system.svc:9090
			serverAddress: =~"^https?://"
			// VelaUX draws one Query row for this and datadog's, so it hides with datadog's clusterAgent on.
			// +usage=The query: PromQL returning one number for prometheus; a Datadog metrics query read through Datadog's API for datadog; Kusto returning one number in its first column for Data Explorer, or one row, the value first and an optional threshold second, for Log Analytics; SQL returning one INT64 in its first column for Spanner
			// +ui:label=Query
			// +ui:showWhen=clusterAgent == null
			query: string & =~"."
			// +usage=The value per replica to scale on, from the query
			// +ui:label=Threshold
			threshold: number
			// +usage=The value above which the workload scales up from zero
			// +ui:label=Activation Threshold
			activationThreshold?: number
			// +usage=A namespace: a tenant's, for a multi-tenant Prometheus such as Thanos; the Service Bus namespace, with pod identity (leave it empty when authentication gives a connection string); or the CloudWatch metric's, with metricName and the dimensions (leave it empty when giving expression)
			// +ui:label=Namespace
			namespace?: string
			// +usage=Read an empty result, or no data, as a value rather than an error: 0, or CloudWatch's minMetricValue. On by default, off for Application Insights
			// +ui:label=Ignore Null Values
			ignoreNullValues: *true | bool
			// +usage=Skip checking the server's certificate
			// +ui:label=Unsafe SSL
			unsafeSsl: *false | bool
		}
		if type == "prometheus" || type == "metrics-api" {
			// +usage=How the credentials in authentication reach the server: basic, bearer, tls, custom (a header), oauth, or apiKey (metrics-api only)
			// +ui:label=Auth Mode
			// +ui:optionLabel=basic:Basic
			// +ui:optionLabel=bearer:Bearer Token
			// +ui:optionLabel=tls:TLS Client Certificate
			// +ui:optionLabel=apiKey:API Key
			// +ui:optionLabel=custom:Custom Header
			// +ui:optionLabel=oauth:OAuth
			authMode?: "basic" | "bearer" | "tls" | "apiKey" | "custom" | "oauth"
		}
		if type == "kafka" {
			// +usage=Brokers, comma-separated
			// +ui:label=Bootstrap Servers
			// +ui:placeholder=kafka.kafka.svc:9092
			bootstrapServers: string & =~"."
			// +usage=The consumer group: whose lag counts for Kafka; whose pending entries count for Redis Streams, which scales on the stream's length when it's empty; whose checkpoints count for Event Hubs, $Default unless set
			// +ui:label=Consumer Group
			consumerGroup: string & =~"."
			// +usage=The topic. Leave empty for every topic the group consumes
			// +ui:label=Topic
			topic?: string
			// +usage=Lag (Kafka) or pending messages (NATS JetStream) per replica to scale on
			// +ui:label=Lag Threshold
			lagThreshold: *10 | int & >=1
			// +usage=Lag (Kafka) or pending messages (NATS JetStream) above which the workload scales up from zero
			// +ui:label=Activation Lag Threshold
			activationLagThreshold: *0 | int & >=0
			// +usage=Where a group with no committed offset starts: latest or earliest
			// +ui:label=Offset Reset Policy
			offsetResetPolicy: *"latest" | "earliest"
			// +usage=Allow more replicas than the topic has partitions
			// +ui:label=Allow Idle Consumers
			allowIdleConsumers: *false | bool
			// +usage=SASL mechanism; its user and password come through authentication
			// +ui:label=SASL
			// +ui:optionLabel=none:None
			// +ui:optionLabel=plaintext:Plain
			// +ui:optionLabel=scram_sha256:SCRAM-SHA-256
			// +ui:optionLabel=scram_sha512:SCRAM-SHA-512
			// +ui:optionLabel=oauthbearer:OAuth Bearer
			// +ui:optionLabel=gssapi:GSSAPI (Kerberos)
			sasl: *"none" | "plaintext" | "scram_sha256" | "scram_sha512" | "oauthbearer" | "gssapi"
			// +usage=Connect over TLS; any certificates come through authentication
			// +ui:label=TLS
			tls: *false | bool
		}
		if type == "rabbitmq" || type == "gcp-pubsub" {
			// +usage=What the value counts. RabbitMQ: QueueLength (messages waiting) or MessageRate (messages a second, which needs protocol http). GCP Pub/Sub: SubscriptionSize (messages waiting) or OldestUnackedMessageAge (seconds). Default: QueueLength, or SubscriptionSize
			// +ui:label=Mode
			// +ui:optionLabel=QueueLength:Queue Length (RabbitMQ)
			// +ui:optionLabel=MessageRate:Message Rate (RabbitMQ)
			// +ui:optionLabel=SubscriptionSize:Subscription Size (GCP Pub/Sub)
			// +ui:optionLabel=OldestUnackedMessageAge:Oldest Unacked Message Age (GCP Pub/Sub)
			mode?: "QueueLength" | "MessageRate" | "SubscriptionSize" | "OldestUnackedMessageAge"
		}
		if type == "rabbitmq" {
			// +usage=The broker without credentials, such as amqp://rabbitmq.queues.svc:5672/ or http://rabbitmq.queues.svc:15672/. Leave empty to read the whole host, credentials included, through authentication
			// +ui:label=Host
			host?: =~"^(amqps?|https?)://"
			// +usage=The queue. For Service Bus, give this or topicName and subscriptionName
			// +ui:label=Queue Name
			queueName: string & =~"."
			// +usage=The value per replica to scale on: messages, or messages a second, for RabbitMQ (20 by default); messages, or seconds, for Pub/Sub (10); pods for kubernetes-workload; tasks waiting for Cloud Tasks (100)
			// +ui:label=Value
			value: *20 | number
			// +usage=The value above which the workload scales up from zero: pods for kubernetes-workload, tasks for Cloud Tasks
			// +ui:label=Activation Value
			activationValue?: number
			// +usage=auto (from the host's scheme), amqp or http
			// +ui:label=Protocol
			protocol: *"auto" | "amqp" | "http"
			// +usage=The virtual host
			// +ui:label=Virtual Host
			vhostName?: string
		}
		if type == "aws-sqs-queue" {
			// +usage=The queue's URL
			// +ui:label=Queue URL
			// +ui:placeholder=https://sqs.eu-west-1.amazonaws.com/111122223333/orders
			queueURL: =~"^https://"
			// +usage=The AWS region
			// +ui:label=AWS Region
			// +ui:placeholder=eu-west-1
			awsRegion: string & =~"."
			// +usage=Messages per replica
			// +ui:label=Queue Length
			queueLength: *5 | int & >=1
			// +usage=Messages above which the workload scales up from zero
			// +ui:label=Activation Queue Length
			activationQueueLength: *0 | int & >=0
			// +usage=Count work in progress too, not only what's waiting: messages being processed for SQS, running jobs for Azure Pipelines
			// +ui:label=Scale On In-Flight
			scaleOnInFlight: *true | bool
			// +usage=Count delayed messages too
			// +ui:label=Scale On Delayed
			scaleOnDelayed: *false | bool
			// +usage=Whose AWS identity reads it, the workload's pods or KEDA's operator, when the trigger-auth's podIdentity leaves it open
			// +ui:label=Identity Owner
			// +ui:optionLabel=pod:Pod
			// +ui:optionLabel=operator:KEDA Operator
			identityOwner?: "pod" | "operator"
			// +usage=An endpoint in place of AWS's own, such as LocalStack's
			// +ui:advanced
			// +ui:label=AWS Endpoint
			awsEndpoint?: =~"^https?://"
		}
		if type == "redis" || type == "redis-streams" {
			// +usage=host:port of Redis
			// +ui:label=Address
			// +ui:placeholder=redis-master.cache.svc:6379
			address: =~"^[^:/@]+:[0-9]+$"
			// +usage=The database
			// +ui:label=Database Index
			databaseIndex?: int & >=0
			// +usage=Connect over TLS
			// +ui:label=Enable TLS
			enableTLS: *false | bool
		}
		if type == "redis" {
			// +usage=The list
			// +ui:label=List Name
			listName: string & =~"."
			// +usage=Items per replica
			// +ui:label=List Length
			listLength: *5 | int & >=1
			// +usage=Items above which the workload scales up from zero
			// +ui:label=Activation List Length
			activationListLength?: int & >=0
		}
		if type == "redis-streams" {
			// +usage=The stream
			// +ui:label=Stream
			stream: string & =~"."
			// +usage=The consumer group: whose lag counts for Kafka; whose pending entries count for Redis Streams, which scales on the stream's length when it's empty; whose checkpoints count for Event Hubs, $Default unless set
			// +ui:label=Consumer Group
			consumerGroup?: string
			// +usage=Pending entries, or with no consumer group stream entries, per replica
			// +ui:label=Target
			target: *5 | int & >=1
		}
		if type == "gcp-pubsub" {
			// +usage=The subscription: for Pub/Sub, or give topicName; for Service Bus, the topic's
			// +ui:label=Subscription Name
			subscriptionName?: string
			// +usage=The topic: for Pub/Sub, when there's no subscription to name
			// +ui:label=Topic Name
			topicName?: string
			// +usage=The value per replica to scale on: messages, or messages a second, for RabbitMQ (20 by default); messages, or seconds, for Pub/Sub (10); pods for kubernetes-workload; tasks waiting for Cloud Tasks (100)
			// +ui:label=Value
			value: *10 | number
			// +usage=The value above which the workload scales up from zero: pods for kubernetes-workload, tasks for Cloud Tasks
			// +ui:label=Activation Value
			activationValue?: number
		}
		if type == "azure-servicebus" {
			// +usage=The queue. For Service Bus, give this or topicName and subscriptionName
			// +ui:label=Queue Name
			queueName?: string
			// +usage=The topic: for Pub/Sub, when there's no subscription to name
			// +ui:label=Topic Name
			topicName?: string
			// +usage=The subscription: for Pub/Sub, or give topicName; for Service Bus, the topic's
			// +ui:label=Subscription Name
			subscriptionName?: string
			// +usage=A namespace: a tenant's, for a multi-tenant Prometheus such as Thanos; the Service Bus namespace, with pod identity (leave it empty when authentication gives a connection string); or the CloudWatch metric's, with metricName and the dimensions (leave it empty when giving expression)
			// +ui:label=Namespace
			namespace?: string
			// +usage=Messages per replica
			// +ui:label=Message Count
			messageCount: *5 | int & >=1
			// +usage=Messages above which the workload scales up from zero
			// +ui:label=Activation Message Count
			activationMessageCount?: int & >=0
		}
		if type == "nats-jetstream" {
			// +usage=host:port of the NATS server's monitoring endpoint
			// +ui:label=Monitoring Endpoint
			// +ui:placeholder=nats.nats.svc:8222
			natsServerMonitoringEndpoint: string & =~"."
			// +usage=The account
			// +ui:label=Account
			account?: string
			// +usage=The stream
			// +ui:label=Stream
			stream: string & =~"."
			// +usage=The consumer
			// +ui:label=Consumer
			consumer: string & =~"."
			// +usage=Lag (Kafka) or pending messages (NATS JetStream) per replica to scale on
			// +ui:label=Lag Threshold
			lagThreshold: *10 | int & >=1
			// +usage=Lag (Kafka) or pending messages (NATS JetStream) above which the workload scales up from zero
			// +ui:label=Activation Lag Threshold
			activationLagThreshold?: int & >=0
			// +usage=Reach the monitoring endpoint over https
			// +ui:label=Use HTTPS
			useHttps: *false | bool
		}
		if type == "metrics-api" {
			// +usage=The URL returning the value
			// +ui:label=URL
			url: =~"^https?://"
			// +usage=Where the value is in the response: a GJSON path for json, a path for xml or yaml, the metric's name for prometheus
			// +ui:label=Value Location
			valueLocation: string & =~"."
			// +usage=The value per replica to scale on: for DynamoDB, the items the query matches
			// +ui:label=Target Value
			targetValue: number
			// +usage=The value above which the workload scales up from zero: for DynamoDB, the items the query matches
			// +ui:label=Activation Target Value
			activationTargetValue?: number
			// +usage=The response's format
			// +ui:label=Format
			// +ui:optionLabel=json:JSON
			// +ui:optionLabel=xml:XML
			// +ui:optionLabel=yaml:YAML
			// +ui:optionLabel=prometheus:Prometheus
			format: *"json" | "xml" | "yaml" | "prometheus"
			// +usage=Skip checking the server's certificate
			// +ui:label=Unsafe SSL
			unsafeSsl: *false | bool
		}
		if type == "kubernetes-workload" {
			// +usage=Label selector of the pods to count, such as app=backend
			// +ui:label=Pod Selector
			podSelector: string & =~"."
			// +usage=The value per replica to scale on: messages, or messages a second, for RabbitMQ (20 by default); messages, or seconds, for Pub/Sub (10); pods for kubernetes-workload; tasks waiting for Cloud Tasks (100)
			// +ui:label=Value
			value: number & >0
			// +usage=The value above which the workload scales up from zero: pods for kubernetes-workload, tasks for Cloud Tasks
			// +ui:label=Activation Value
			activationValue?: number
		}
		if type == "datadog" {
			// +usage=The query: PromQL returning one number for prometheus; a Datadog metrics query read through Datadog's API for datadog; Kusto returning one number in its first column for Data Explorer, or one row, the value first and an optional threshold second, for Log Analytics; SQL returning one INT64 in its first column for Spanner
			// +ui:label=Query
			// +ui:showWhen=clusterAgent == null
			query?: string & =~"."
			// +usage=The value per replica to scale on
			// +ui:label=Query Value
			// +ui:showWhen=clusterAgent == null
			queryValue?: number
			// +usage=How a query returning several points is reduced: average or max
			// +ui:label=Query Aggregator
			// +ui:showWhen=clusterAgent == null
			queryAggregator?: "average" | "max"
			// +usage=The value above which the workload scales up from zero
			// +ui:label=Activation Query Value
			// +ui:showWhen=clusterAgent == null
			activationQueryValue?: number
			// +usage=Seconds of data the query reads back
			// +ui:label=Age
			// +ui:showWhen=clusterAgent == null
			age?: int & >=0
			// +usage=Read a DatadogMetric through the Datadog Cluster Agent rather than a query through Datadog's API
			// +ui:label=Cluster Agent
			clusterAgent?: {
				// +usage=The DatadogMetric
				// +ui:label=DatadogMetric Name
				metricName: string & =~"."
				// +usage=Its namespace
				// +ui:label=DatadogMetric Namespace
				metricNamespace: string & =~"."
				// +usage=The value per replica to scale on
				// +ui:label=Target Value
				targetValue: number
				// +usage=The value above which the workload scales up from zero
				// +ui:label=Activation Target Value
				activationTargetValue?: number
			}
		}
		if type == "cron" {
			// +usage=When the window opens: five-field cron, minute hour day month weekday
			// +ui:label=Start
			// +ui:type=Cron
			// +ui:placeholder=0 8 * * 1-5
			start: string
			// +usage=When it closes, five-field cron
			// +ui:label=End
			// +ui:type=Cron
			// +ui:placeholder=0 20 * * 1-5
			end: string
			// +usage=IANA time zone the times are in
			// +ui:label=Time Zone
			timezone: *"UTC" | string
			// +usage=Replicas to hold at least, inside the window
			// +ui:label=Replicas
			replicas: int & >=1
		}
		if type == "aws-cloudwatch" {
			// +usage=A namespace: a tenant's, for a multi-tenant Prometheus such as Thanos; the Service Bus namespace, with pod identity (leave it empty when authentication gives a connection string); or the CloudWatch metric's, with metricName and the dimensions (leave it empty when giving expression)
			// +ui:label=Namespace
			// +ui:placeholder=AWS/SQS
			namespace?: string
			// +usage=The metric: for datadog, the DatadogMetric; for CloudWatch, leave it empty when giving expression
			// +ui:label=Metric Name
			// +ui:placeholder=ApproximateNumberOfMessagesVisible
			metricName?: string
			// +usage=The metric's dimension names, each matching the dimension value at the same place
			// +ui:label=Dimension Names
			dimensionName?: [...string]
			// +usage=The dimension values, in the order of the dimension names
			// +ui:label=Dimension Values
			dimensionValue?: [...string]
			// +usage=A CloudWatch Metrics Insights query returning one series, in place of namespace, metricName and the dimensions
			// +ui:label=Expression
			// +ui:placeholder=SELECT MAX(ApproximateNumberOfMessagesVisible) FROM "AWS/SQS" WHERE QueueName = 'orders'
			expression?: string
			// +usage=The metric's value per replica to scale on
			// +ui:label=Target Value
			targetMetricValue: number
			// +usage=The value above which the workload scales up from zero
			// +ui:label=Activation Target Value
			activationTargetMetricValue?: number
			// +usage=The value to read when CloudWatch returns no data, with ignoreNullValues on
			// +ui:label=Min Metric Value
			minMetricValue: *0 | number
			// +usage=Read an empty result, or no data, as a value rather than an error: 0, or CloudWatch's minMetricValue. On by default, off for Application Insights
			// +ui:advanced
			// +ui:label=Ignore Null Values
			ignoreNullValues: *true | bool
			// +usage=Seconds of data each read covers, a multiple of metricStatPeriod
			// +ui:advanced
			// +ui:label=Metric Collection Time
			metricCollectionTime: *300 | int & >=1
			// +usage=The statistic, such as Average, Sum, Maximum, SampleCount or a percentile like p99
			// +ui:advanced
			// +ui:label=Metric Stat
			metricStat: *"Average" | string
			// +usage=The unit to read the metric in, such as Count or Bytes
			// +ui:advanced
			// +ui:label=Metric Unit
			metricUnit?: string
			// +usage=Seconds each data point covers
			// +ui:advanced
			// +ui:label=Metric Stat Period
			metricStatPeriod: *300 | int & >=1
			// +usage=Seconds before now the read ends, for metrics CloudWatch publishes late
			// +ui:advanced
			// +ui:label=Metric End Time Offset
			metricEndTimeOffset: *0 | int & >=0
			// +usage=The account the metric is in, when it isn't the one the credentials are from (cross-account observability)
			// +ui:advanced
			// +ui:label=AWS Account ID
			awsAccountId?: =~"^[0-9]{12}$"
			// +usage=The AWS region
			// +ui:label=AWS Region
			// +ui:placeholder=eu-west-1
			awsRegion: string & =~"."
			// +usage=An endpoint in place of AWS's own, such as LocalStack's
			// +ui:advanced
			// +ui:label=AWS Endpoint
			awsEndpoint?: =~"^https?://"
			// +usage=Whose AWS identity reads it, the workload's pods or KEDA's operator, when the trigger-auth's podIdentity leaves it open
			// +ui:advanced
			// +ui:label=Identity Owner
			// +ui:optionLabel=pod:Pod
			// +ui:optionLabel=operator:KEDA Operator
			identityOwner?: "pod" | "operator"
		}
		if type == "aws-dynamodb" {
			// +usage=The DynamoDB table
			// +ui:label=Table Name
			tableName: string & =~"."
			// +usage=The query's key condition, naming its attributes and values by the placeholders below
			// +ui:label=Key Condition Expression
			// +ui:placeholder=#k = :v
			keyConditionExpression: string & =~"."
			// +usage=The expression's attribute name placeholders, as JSON
			// +ui:label=Expression Attribute Names
			// +ui:placeholder={"#k": "status"}
			expressionAttributeNames: string & =~"."
			// +usage=The expression's value placeholders, as DynamoDB JSON
			// +ui:label=Expression Attribute Values
			// +ui:placeholder={":v": {"S": "waiting"}}
			expressionAttributeValues: string & =~"."
			// +usage=The value per replica to scale on: for DynamoDB, the items the query matches
			// +ui:label=Target Value
			targetValue: int & >=1
			// +usage=The value above which the workload scales up from zero: for DynamoDB, the items the query matches
			// +ui:label=Activation Target Value
			activationTargetValue: *0 | int & >=0
			// +usage=A secondary index to query rather than the table
			// +ui:advanced
			// +ui:label=Index Name
			indexName?: string
			// +usage=A filter on the items the key condition finds, by the same placeholders
			// +ui:advanced
			// +ui:label=Filter Expression
			filterExpression?: string
			// +usage=The AWS region
			// +ui:label=AWS Region
			// +ui:placeholder=eu-west-1
			awsRegion: string & =~"."
			// +usage=An endpoint in place of AWS's own, such as LocalStack's
			// +ui:advanced
			// +ui:label=AWS Endpoint
			awsEndpoint?: =~"^https?://"
			// +usage=Whose AWS identity reads it, the workload's pods or KEDA's operator, when the trigger-auth's podIdentity leaves it open
			// +ui:advanced
			// +ui:label=Identity Owner
			// +ui:optionLabel=pod:Pod
			// +ui:optionLabel=operator:KEDA Operator
			identityOwner?: "pod" | "operator"
		}
		if type == "aws-dynamodb-streams" {
			// +usage=The DynamoDB table
			// +ui:label=Table Name
			tableName: string & =~"."
			// +usage=Shards per replica
			// +ui:label=Shard Count
			shardCount: *2 | int & >=1
			// +usage=Shards above which the workload scales up from zero
			// +ui:label=Activation Shard Count
			activationShardCount: *0 | int & >=0
			// +usage=The AWS region
			// +ui:label=AWS Region
			// +ui:placeholder=eu-west-1
			awsRegion: string & =~"."
			// +usage=An endpoint in place of AWS's own, such as LocalStack's
			// +ui:advanced
			// +ui:label=AWS Endpoint
			awsEndpoint?: =~"^https?://"
			// +usage=Whose AWS identity reads it, the workload's pods or KEDA's operator, when the trigger-auth's podIdentity leaves it open
			// +ui:advanced
			// +ui:label=Identity Owner
			// +ui:optionLabel=pod:Pod
			// +ui:optionLabel=operator:KEDA Operator
			identityOwner?: "pod" | "operator"
		}
		if type == "aws-kinesis-stream" {
			// +usage=The stream
			// +ui:label=Stream Name
			streamName: string & =~"."
			// +usage=Shards per replica
			// +ui:label=Shard Count
			shardCount: *2 | int & >=1
			// +usage=Shards above which the workload scales up from zero
			// +ui:label=Activation Shard Count
			activationShardCount: *0 | int & >=0
			// +usage=The AWS region
			// +ui:label=AWS Region
			// +ui:placeholder=eu-west-1
			awsRegion: string & =~"."
			// +usage=An endpoint in place of AWS's own, such as LocalStack's
			// +ui:advanced
			// +ui:label=AWS Endpoint
			awsEndpoint?: =~"^https?://"
			// +usage=Whose AWS identity reads it, the workload's pods or KEDA's operator, when the trigger-auth's podIdentity leaves it open
			// +ui:advanced
			// +ui:label=Identity Owner
			// +ui:optionLabel=pod:Pod
			// +ui:optionLabel=operator:KEDA Operator
			identityOwner?: "pod" | "operator"
		}
		if type == "azure-app-insights" {
			// +usage=The metric, as Application Insights names it
			// +ui:label=Metric ID
			// +ui:placeholder=requests/count
			metricId: string & =~"."
			// +usage=How the metric's points are combined: avg, sum, min, max or count for Application Insights; Average, Total, Minimum, Maximum or Count for Azure Monitor
			// +ui:label=Aggregation Type
			// +ui:placeholder=avg
			metricAggregationType: string & =~"."
			// +usage=The window each read combines, hours:minutes
			// +ui:label=Aggregation Timespan
			// +ui:placeholder=0:5
			metricAggregationTimespan: =~"^[0-9]+:[0-9]{1,2}$"
			// +usage=The value per replica to scale on: for DynamoDB, the items the query matches
			// +ui:label=Target Value
			targetValue: number
			// +usage=The value above which the workload scales up from zero: for DynamoDB, the items the query matches
			// +ui:label=Activation Target Value
			activationTargetValue: *0 | number
			// +usage=A filter on the metric's dimensions, in OData for Application Insights
			// +ui:label=Metric Filter
			// +ui:placeholder=cloud/roleName eq 'shop'
			metricFilter?: string
			// +usage=The Application Insights resource's application ID
			// +ui:label=Application Insights ID
			applicationInsightsId?: string
			// +usage=The workload's environment variable holding the application insights id, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Application Insights ID From Env
			applicationInsightsIdFromEnv?: string & =~"."
			// +usage=The Microsoft Entra tenant: for Data Explorer and Log Analytics, only with a service principal, so leave it empty with workload identity
			// +ui:label=Tenant ID
			tenantId?: string
			// +usage=The workload's environment variable holding the tenant id, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Tenant ID From Env
			tenantIdFromEnv?: string & =~"."
			// +usage=A service principal's client ID. Leave empty with workload identity; its secret comes through authentication
			// +ui:advanced
			// +ui:label=Client ID
			clientId?: string
			// +usage=The workload's environment variable holding the client id, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Client ID From Env
			clientIdFromEnv?: string & =~"."
			// +usage=Read an empty result, or no data, as a value rather than an error: 0, or CloudWatch's minMetricValue. On by default, off for Application Insights
			// +ui:advanced
			// +ui:label=Ignore Null Values
			ignoreNullValues: *false | bool
			// +usage=The Azure cloud, such as AzurePublicCloud, AzureChinaCloud, AzureUSGovernmentCloud, or Private with its endpoint below
			// +ui:advanced
			// +ui:label=Cloud
			cloud?: string
			// +usage=The resource URL, for a Private cloud
			// +ui:advanced
			// +ui:label=App Insights Resource URL
			appInsightsResourceURL?: string
			// +usage=The workload's environment variable holding activeDirectoryClientPassword, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Active Directory Client Password From Env
			activeDirectoryClientPasswordFromEnv?: string & =~"."
			// Refused with a message naming where each belongs.
			[=~"^(activeDirectoryClientPassword)$"]: _
		}
		if type == "azure-blob" {
			// +usage=The blob container
			// +ui:label=Container Name
			blobContainerName: string & =~"."
			// +usage=Blobs per replica
			// +ui:label=Blob Count
			blobCount: *5 | int & >=1
			// +usage=Blobs above which the workload scales up from zero
			// +ui:label=Activation Blob Count
			activationBlobCount: *0 | int & >=0
			// +usage=Count only blobs or objects whose names start with this
			// +ui:label=Prefix
			blobPrefix?: string
			// +usage=The storage account, with workload identity. Leave empty when authentication gives a connection string
			// +ui:label=Account Name
			accountName?: string
			// +usage=The folder delimiter in blob or object names: Azure Blob's defaults to /, and GCP Storage counts only objects up to it after the prefix, as a folder
			// +ui:advanced
			// +ui:label=Delimiter
			blobDelimiter: *"/" | string
			// +usage=Count blobs in folders below the prefix too
			// +ui:advanced
			// +ui:label=Recursive
			recursive: *false | bool
			// +usage=Count only blobs whose names match this glob, in place of prefix and delimiter
			// +ui:advanced
			// +ui:label=Glob Pattern
			globPattern?: string
			// +usage=The storage endpoint suffix, outside Azure's public cloud
			// +ui:advanced
			// +ui:label=Endpoint Suffix
			// +ui:placeholder=core.chinacloudapi.cn
			endpointSuffix?: string
			// +usage=The workload's environment variable holding connection, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Connection From Env
			connectionFromEnv?: string & =~"."
			// Refused with a message naming where each belongs.
			[=~"^(connection)$"]: _
		}
		if type == "azure-cosmosdb" {
			// +usage=The database: for Cosmos DB, the one holding the monitored container
			// +ui:label=Database ID
			databaseId: string & =~"."
			// +usage=The monitored container
			// +ui:label=Container ID
			containerId: string & =~"."
			// +usage=The database holding the change feed processor's lease container
			// +ui:label=Lease Database ID
			leaseDatabaseId: string & =~"."
			// +usage=The lease container
			// +ui:label=Lease Container ID
			leaseContainerId: string & =~"."
			// +usage=The change feed processor's name, as the workload starts it
			// +ui:label=Processor Name
			processorName: string & =~"."
			// +usage=Unread changes per replica
			// +ui:label=Change Feed Lag Threshold
			changeFeedLagThreshold: *100 | int & >=1
			// +usage=Unread changes above which the workload scales up from zero
			// +ui:label=Activation Change Feed Lag Threshold
			activationChangeFeedLagThreshold: *0 | int & >=0
			// +usage=The service's endpoint: a Data Explorer cluster's URI, or a Cosmos DB account's, with workload identity or a service principal (leave it empty when authentication gives a connection string)
			// +ui:label=Endpoint
			// +ui:placeholder=https://shop.documents.azure.com:443/
			endpoint?: =~"^https://"
			// +usage=The lease account's endpoint, the same as endpoint when the lease container is in that account
			// +ui:label=Lease Endpoint
			leaseEndpoint?: =~"^https://"
			// +usage=The workload's environment variable holding connection, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Connection From Env
			connectionFromEnv?: string & =~"."
			// +usage=The workload's environment variable holding leaseConnection, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Lease Connection From Env
			leaseConnectionFromEnv?: string & =~"."
			// +usage=The workload's environment variable holding cosmosDBKey, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Cosmos DB Key From Env
			cosmosDBKeyFromEnv?: string & =~"."
			// +usage=The workload's environment variable holding leaseCosmosDBKey, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Lease Cosmos DB Key From Env
			leaseCosmosDBKeyFromEnv?: string & =~"."
			// Refused with a message naming where each belongs.
			[=~"^(clientId|clientSecret|connection|cosmosDBKey|leaseConnection|leaseCosmosDBKey|tenantId)$"]: _
		}
		if type == "azure-data-explorer" {
			// +usage=The service's endpoint: a Data Explorer cluster's URI, or a Cosmos DB account's, with workload identity or a service principal (leave it empty when authentication gives a connection string)
			// +ui:label=Endpoint
			// +ui:placeholder=https://shop.westeurope.kusto.windows.net
			endpoint: =~"^https://"
			// +usage=The database
			// +ui:label=Database Name
			databaseName: string & =~"."
			// +usage=The query: PromQL returning one number for prometheus; a Datadog metrics query read through Datadog's API for datadog; Kusto returning one number in its first column for Data Explorer, or one row, the value first and an optional threshold second, for Log Analytics; SQL returning one INT64 in its first column for Spanner
			// +ui:label=Query
			query: string & =~"."
			// +usage=The value per replica to scale on, from the query
			// +ui:label=Threshold
			threshold: number
			// +usage=The value above which the workload scales up from zero
			// +ui:label=Activation Threshold
			activationThreshold: *0 | number
			// +usage=The Microsoft Entra tenant: for Data Explorer and Log Analytics, only with a service principal, so leave it empty with workload identity
			// +ui:advanced
			// +ui:label=Tenant ID
			tenantId?: string
			// +usage=The workload's environment variable holding the tenant id, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Tenant ID From Env
			tenantIdFromEnv?: string & =~"."
			// +usage=A service principal's client ID. Leave empty with workload identity; its secret comes through authentication
			// +ui:advanced
			// +ui:label=Client ID
			clientId?: string
			// +usage=The workload's environment variable holding the client id, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Client ID From Env
			clientIdFromEnv?: string & =~"."
			// Refused with a message naming where each belongs.
			[=~"^(clientSecret)$"]: _
		}
		if type == "azure-eventhub" {
			// +usage=The Event Hubs namespace, with workload identity. Leave empty when authentication gives a connection string
			// +ui:label=Event Hub Namespace
			eventHubNamespace?: string
			// +usage=The workload's environment variable holding the event hub namespace, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Event Hub Namespace From Env
			eventHubNamespaceFromEnv?: string & =~"."
			// +usage=The event hub, unless the connection string names it
			// +ui:label=Event Hub Name
			eventHubName?: string
			// +usage=The workload's environment variable holding the event hub name, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Event Hub Name From Env
			eventHubNameFromEnv?: string & =~"."
			// +usage=The consumer group: whose lag counts for Kafka; whose pending entries count for Redis Streams, which scales on the stream's length when it's empty; whose checkpoints count for Event Hubs, $Default unless set
			// +ui:label=Consumer Group
			consumerGroup: *"$Default" | string
			// +usage=Unprocessed events per replica
			// +ui:label=Unprocessed Event Threshold
			unprocessedEventThreshold: *64 | int & >=1
			// +usage=Unprocessed events above which the workload scales up from zero
			// +ui:label=Activation Unprocessed Event Threshold
			activationUnprocessedEventThreshold: *0 | int & >=0
			// +usage=The checkpoint storage account, with workload identity
			// +ui:label=Storage Account Name
			storageAccountName?: string
			// +usage=The checkpoint container, when the SDK the workload uses doesn't name it from the consumer group
			// +ui:label=Blob Container
			blobContainer?: string
			// +usage=How the workload's SDK stores checkpoints, such as azureFunction, blobMetadata, goSdk or dapr. Leave empty for the legacy layout
			// +ui:advanced
			// +ui:label=Checkpoint Strategy
			checkpointStrategy?: string
			// +usage=Unprocessed events above which a partition's checkpoint counts as stale
			// +ui:advanced
			// +ui:label=Stale Partition Info Threshold
			stalePartitionInfoThreshold: *10000 | int & >=1
			// +usage=The workload's environment variable holding connection, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Connection From Env
			connectionFromEnv?: string & =~"."
			// +usage=The workload's environment variable holding storageConnection, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Storage Connection From Env
			storageConnectionFromEnv?: string & =~"."
			// Refused with a message naming where each belongs.
			[=~"^(connection|storageConnection)$"]: _
		}
		if type == "azure-log-analytics" {
			// +usage=The Log Analytics workspace
			// +ui:label=Workspace ID
			workspaceId?: string
			// +usage=The workload's environment variable holding the workspace id, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Workspace ID From Env
			workspaceIdFromEnv?: string & =~"."
			// +usage=The query: PromQL returning one number for prometheus; a Datadog metrics query read through Datadog's API for datadog; Kusto returning one number in its first column for Data Explorer, or one row, the value first and an optional threshold second, for Log Analytics; SQL returning one INT64 in its first column for Spanner
			// +ui:label=Query
			query: string & =~"."
			// +usage=The value per replica to scale on, from the query
			// +ui:label=Threshold
			threshold: number
			// +usage=The value above which the workload scales up from zero
			// +ui:label=Activation Threshold
			activationThreshold: *0 | number
			// +usage=The Microsoft Entra tenant: for Data Explorer and Log Analytics, only with a service principal, so leave it empty with workload identity
			// +ui:advanced
			// +ui:label=Tenant ID
			tenantId?: string
			// +usage=The workload's environment variable holding the tenant id, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Tenant ID From Env
			tenantIdFromEnv?: string & =~"."
			// +usage=A service principal's client ID. Leave empty with workload identity; its secret comes through authentication
			// +ui:advanced
			// +ui:label=Client ID
			clientId?: string
			// +usage=The workload's environment variable holding the client id, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Client ID From Env
			clientIdFromEnv?: string & =~"."
			// +usage=The workload's environment variable holding clientSecret, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Client Secret From Env
			clientSecretFromEnv?: string & =~"."
			// +usage=The Azure cloud, such as AzurePublicCloud, AzureChinaCloud, AzureUSGovernmentCloud, or Private with its endpoint below
			// +ui:advanced
			// +ui:label=Cloud
			cloud: *"azurePublicCloud" | string
			// +usage=The resource URL, for a Private cloud
			// +ui:advanced
			// +ui:label=Log Analytics Resource URL
			logAnalyticsResourceURL?: string
			// +usage=Skip checking the server's certificate
			// +ui:advanced
			// +ui:label=Unsafe SSL
			unsafeSsl: *false | bool
			// +usage=How long a query may take, as a duration such as 30s
			// +ui:advanced
			// +ui:label=Timeout
			timeout?: =~"^[0-9]+(ms|s|m|h)$"
			// Refused with a message naming where each belongs.
			[=~"^(clientSecret)$"]: _
		}
		if type == "azure-monitor" {
			// +usage=The resource, provider/type/name
			// +ui:label=Resource URI
			// +ui:placeholder=Microsoft.ContainerService/managedClusters/shop
			resourceURI: string & =~"."
			// +usage=The resource's subscription
			// +ui:label=Subscription ID
			subscriptionId: string & =~"."
			// +usage=The resource's resource group
			// +ui:label=Resource Group
			resourceGroupName: string & =~"."
			// +usage=The Microsoft Entra tenant: for Data Explorer and Log Analytics, only with a service principal, so leave it empty with workload identity
			// +ui:label=Tenant ID
			tenantId: string & =~"."
			// +usage=The metric: for datadog, the DatadogMetric; for CloudWatch, leave it empty when giving expression
			// +ui:label=Metric Name
			// +ui:placeholder=kube_pod_status_ready
			metricName: string & =~"."
			// +usage=How the metric's points are combined: avg, sum, min, max or count for Application Insights; Average, Total, Minimum, Maximum or Count for Azure Monitor
			// +ui:label=Aggregation Type
			// +ui:placeholder=Average
			metricAggregationType: string & =~"."
			// +usage=The value per replica to scale on: for DynamoDB, the items the query matches
			// +ui:label=Target Value
			targetValue: number
			// +usage=The value above which the workload scales up from zero: for DynamoDB, the items the query matches
			// +ui:label=Activation Target Value
			activationTargetValue: *0 | number
			// +usage=The metric's namespace: for datadog, the DatadogMetric's; for Azure Monitor, a custom metric's
			// +ui:advanced
			// +ui:label=Metric Namespace
			metricNamespace?: string
			// +usage=A filter on the metric's dimensions, in OData for Application Insights
			// +ui:advanced
			// +ui:label=Metric Filter
			// +ui:placeholder=namespace eq 'shop'
			metricFilter?: string
			// +usage=The window each read covers, hours:minutes:seconds
			// +ui:advanced
			// +ui:label=Metric Interval
			// +ui:placeholder=0:5:0
			metricInterval?: string
			// +usage=The interval points are combined over, hours:minutes:seconds
			// +ui:advanced
			// +ui:label=Aggregation Interval
			// +ui:placeholder=0:1:0
			metricAggregationInterval?: string
			// +usage=A service principal's client ID. Leave empty with workload identity; its secret comes through authentication
			// +ui:advanced
			// +ui:label=Client ID
			clientId?: string
			// +usage=The workload's environment variable holding the client id, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Client ID From Env
			clientIdFromEnv?: string & =~"."
			// +usage=The workload's environment variable holding activeDirectoryClientPassword, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Active Directory Client Password From Env
			activeDirectoryClientPasswordFromEnv?: string & =~"."
			// +usage=The Azure cloud, such as AzurePublicCloud, AzureChinaCloud, AzureUSGovernmentCloud, or Private with its endpoint below
			// +ui:advanced
			// +ui:label=Cloud
			cloud?: string
			// +usage=The Azure Resource Manager endpoint, for a Private cloud
			// +ui:advanced
			// +ui:label=Resource Manager Endpoint
			azureResourceManagerEndpoint?: string
			// Refused with a message naming where each belongs.
			[=~"^(activeDirectoryClientPassword)$"]: _
		}
		if type == "azure-pipelines" {
			// +usage=The Azure DevOps organization
			// +ui:label=Organization URL
			// +ui:placeholder=https://dev.azure.com/shop
			organizationURL?: =~"^https://"
			// +usage=The workload's environment variable holding the organization url, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Organization URL From Env
			organizationURLFromEnv?: string & =~"."
			// +usage=The agent pool; or give poolId
			// +ui:label=Pool Name
			poolName?: string
			// +usage=The agent pool's ID, in place of poolName
			// +ui:label=Pool ID
			poolId?: int & >=1
			// +usage=Queued jobs per replica
			// +ui:label=Target Queue Length
			targetPipelinesQueueLength: *1 | int & >=1
			// +usage=Queued jobs above which the workload scales up from zero
			// +ui:label=Activation Target Queue Length
			activationTargetPipelinesQueueLength: *0 | int & >=0
			// +usage=Capabilities these agents have, comma-separated, to count only the jobs that demand them
			// +ui:advanced
			// +ui:label=Demands
			demands?: string
			// +usage=The template agent's name, to count only jobs that would run on this template's agents
			// +ui:advanced
			// +ui:label=Parent
			parent?: string
			// +usage=Jobs to read from the pool's queue at most
			// +ui:advanced
			// +ui:label=Jobs To Fetch
			jobsToFetch: *250 | int & >=1
			// +usage=Read only the jobs not yet finished, which is quicker on a busy pool
			// +ui:advanced
			// +ui:label=Fetch Unfinished Jobs Only
			fetchUnfinishedJobsOnly: *false | bool
			// +usage=Count work in progress too, not only what's waiting: messages being processed for SQS, running jobs for Azure Pipelines
			// +ui:advanced
			// +ui:label=Scale On In-Flight
			scaleOnInFlight: *true | bool
			// +usage=Count a job only when these agents meet all its demands
			// +ui:advanced
			// +ui:label=Require All Demands
			requireAllDemands: *false | bool
			// +usage=Count a job only when its demands match these agents' exactly
			// +ui:advanced
			// +ui:label=Require All Demands And Ignore Others
			requireAllDemandsAndIgnoreOthers: *false | bool
			// +usage=Compare demands without regard to case
			// +ui:advanced
			// +ui:label=Case Insensitive Demands
			caseInsensitiveDemandsProcessing: *false | bool
			// +usage=The workload's environment variable holding personalAccessToken, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Personal Access Token From Env
			personalAccessTokenFromEnv?: string & =~"."
			// Refused with a message naming where each belongs.
			[=~"^(personalAccessToken)$"]: _
		}
		if type == "azure-queue" {
			// +usage=The queue. For Service Bus, give this or topicName and subscriptionName
			// +ui:label=Queue Name
			queueName: string & =~"."
			// +usage=Messages per replica
			// +ui:label=Queue Length
			queueLength: *5 | int & >=1
			// +usage=Messages above which the workload scales up from zero
			// +ui:label=Activation Queue Length
			activationQueueLength: *0 | int & >=0
			// +usage=Count all messages, or only those visible now
			// +ui:advanced
			// +ui:label=Queue Length Strategy
			// +ui:optionLabel=all:All
			// +ui:optionLabel=visibleonly:Visible Only
			queueLengthStrategy: *"all" | "visibleonly"
			// +usage=The storage account, with workload identity. Leave empty when authentication gives a connection string
			// +ui:label=Account Name
			accountName?: string
			// +usage=The storage endpoint suffix, outside Azure's public cloud
			// +ui:advanced
			// +ui:label=Endpoint Suffix
			// +ui:placeholder=core.chinacloudapi.cn
			endpointSuffix?: string
			// +usage=The workload's environment variable holding connection, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Connection From Env
			connectionFromEnv?: string & =~"."
			// Refused with a message naming where each belongs.
			[=~"^(connection)$"]: _
		}
		if type == "gcp-cloudtasks" {
			// +usage=The GCP project
			// +ui:label=Project ID
			projectId: string & =~"."
			// +usage=The queue. For Service Bus, give this or topicName and subscriptionName
			// +ui:label=Queue Name
			queueName: string & =~"."
			// +usage=The value per replica to scale on: messages, or messages a second, for RabbitMQ (20 by default); messages, or seconds, for Pub/Sub (10); pods for kubernetes-workload; tasks waiting for Cloud Tasks (100)
			// +ui:label=Value
			value: *100 | number
			// +usage=The value above which the workload scales up from zero: pods for kubernetes-workload, tasks for Cloud Tasks
			// +ui:label=Activation Value
			activationValue: *0 | number
			// +usage=Minutes of data each read covers
			// +ui:advanced
			// +ui:label=Filter Duration
			filterDuration?: int & >=1
			// +usage=The workload's environment variable holding credentials, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Credentials From Env
			credentialsFromEnv?: string & =~"."
			// +usage=The workload's environment variable holding the path to a service account's JSON key file
			// +ui:advanced
			// +ui:label=Credentials From Env File
			credentialsFromEnvFile?: string
			// Refused with a message naming where each belongs.
			[=~"^(credentials)$"]: _
		}
		if type == "gcp-spanner" {
			// +usage=The GCP project
			// +ui:label=Project ID
			projectId: string & =~"."
			// +usage=The Spanner instance
			// +ui:label=Instance ID
			instanceId: string & =~"."
			// +usage=The database: for Cosmos DB, the one holding the monitored container
			// +ui:label=Database ID
			databaseId: string & =~"."
			// +usage=The query: PromQL returning one number for prometheus; a Datadog metrics query read through Datadog's API for datadog; Kusto returning one number in its first column for Data Explorer, or one row, the value first and an optional threshold second, for Log Analytics; SQL returning one INT64 in its first column for Spanner
			// +ui:label=Query
			// +ui:placeholder=SELECT COUNT(*) FROM jobs WHERE state = 'waiting'
			query: string & =~"."
			// +usage=The value per replica to scale on: for DynamoDB, the items the query matches
			// +ui:label=Target Value
			targetValue: *5 | number
			// +usage=The value above which the workload scales up from zero: pods for kubernetes-workload, tasks for Cloud Tasks
			// +ui:label=Activation Value
			activationValue: *0 | number
			// +usage=The workload's environment variable holding credentials, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Credentials From Env
			credentialsFromEnv?: string & =~"."
			// +usage=The workload's environment variable holding the path to a service account's JSON key file
			// +ui:advanced
			// +ui:label=Credentials From Env File
			credentialsFromEnvFile?: string
			// Refused with a message naming where each belongs.
			[=~"^(credentials)$"]: _
		}
		if type == "gcp-stackdriver" {
			// +usage=The GCP project
			// +ui:label=Project ID
			projectId: string & =~"."
			// +usage=A Cloud Monitoring filter selecting one time series
			// +ui:label=Filter
			// +ui:placeholder=metric.type="storage.googleapis.com/network/received_bytes_count"
			filter: string & =~"."
			// +usage=The value per replica to scale on: for DynamoDB, the items the query matches
			// +ui:label=Target Value
			targetValue: *5 | number
			// +usage=The value above which the workload scales up from zero: for DynamoDB, the items the query matches
			// +ui:label=Activation Target Value
			activationTargetValue: *0 | number
			// +usage=The value to read when the series has no data. Leave empty to read no data as an error
			// +ui:advanced
			// +ui:label=Value If Null
			valueIfNull?: number
			// +usage=Minutes of data each read covers
			// +ui:advanced
			// +ui:label=Filter Duration
			filterDuration?: int & >=1
			// +usage=Seconds each aligned point covers, 60 or more
			// +ui:advanced
			// +ui:label=Alignment Period Seconds
			alignmentPeriodSeconds?: int & >=60
			// +usage=How points are aligned in each period, such as mean, max or sum
			// +ui:advanced
			// +ui:label=Alignment Aligner
			alignmentAligner?: string
			// +usage=How series are combined, such as mean, max or sum
			// +ui:advanced
			// +ui:label=Alignment Reducer
			alignmentReducer?: string
			// +usage=The workload's environment variable holding credentials, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Credentials From Env
			credentialsFromEnv?: string & =~"."
			// +usage=The workload's environment variable holding the path to a service account's JSON key file
			// +ui:advanced
			// +ui:label=Credentials From Env File
			credentialsFromEnvFile?: string
			// Refused with a message naming where each belongs.
			[=~"^(credentials)$"]: _
		}
		if type == "gcp-storage" {
			// +usage=The bucket
			// +ui:label=Bucket Name
			bucketName: string & =~"."
			// +usage=Objects per replica
			// +ui:label=Target Object Count
			targetObjectCount: *100 | int & >=1
			// +usage=Objects above which the workload scales up from zero
			// +ui:label=Activation Target Object Count
			activationTargetObjectCount: *0 | int & >=0
			// +usage=Count only blobs or objects whose names start with this
			// +ui:label=Prefix
			blobPrefix?: string
			// +usage=The folder delimiter in blob or object names: Azure Blob's defaults to /, and GCP Storage counts only objects up to it after the prefix, as a folder
			// +ui:advanced
			// +ui:label=Delimiter
			blobDelimiter?: string
			// +usage=Objects to count at most, which caps each read's cost
			// +ui:advanced
			// +ui:label=Max Bucket Items To Scan
			maxBucketItemsToScan: *1000 | int & >=1
			// +usage=The workload's environment variable holding credentials, which KEDA reads in its place
			// +ui:advanced
			// +ui:label=Credentials From Env
			credentialsFromEnv?: string & =~"."
			// +usage=The workload's environment variable holding the path to a service account's JSON key file
			// +ui:advanced
			// +ui:label=Credentials From Env File
			credentialsFromEnvFile?: string
			// Refused with a message naming where each belongs.
			[=~"^(credentials)$"]: _
		}
		if type == "other" {
			// +usage=Any KEDA scaler without a typed form here, such as postgresql or github-runner
			// +ui:label=Scaler
			scaler: #OtherScaler
			// +usage=The scaler's settings, as KEDA's scaler page names them. Secrets go in a TriggerAuthentication, named in authentication; a setting KEDA reads only from one is refused here. A key ending FromEnv reads the setting from the workload's environment variable it names
			// +ui:label=Metadata
			metadata: [string]: string
		}
	}

	// #Schedule is a cron window: KEDA's cron scaler holding replicas between start and end.
	#Schedule: {
		// +usage=Name of the window, unique among the schedules and triggers
		// +ui:label=Name
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=When the window opens: five-field cron, minute hour day month weekday
		// +ui:label=Start
		// +ui:type=Cron
		// +ui:placeholder=0 8 * * 1-5
		start: string
		// +usage=When it closes, five-field cron
		// +ui:label=End
		// +ui:type=Cron
		// +ui:placeholder=0 20 * * 1-5
		end: string
		// +usage=IANA time zone the times are in
		// +ui:label=Time Zone
		// +ui:placeholder=Europe/Dublin
		timezone: *"UTC" | string
		// +usage=Replicas to hold at least, inside the window
		// +ui:label=Replicas
		replicas: int & >=1
	}

	// #Triggers renders triggers and schedules as KEDA's, with every problem found in them.
	#Triggers: {
		triggers: [...#Trigger]
		schedules: [...#Schedule]

		let Five = "^\\S+(\\s+\\S+){4}$"
		let Six = "^\\S+(\\s+\\S+){5}$"
		// Keys KEDA lets either place hold, which are secrets all the same.
		let Secret = "^(password|apiKey|appKey|token|bearerToken|connection|connectionString|accessKey|secretKey|clientSecret)$|(Password|Secret|Token)$"

		_s: {
			in:  _
			out: "\(in)"
		}

		out: [for t in triggers {
			name: t.name
			type: [if t.type == "other" {t.scaler}, t.type][0]
			if t.authentication != _|_ {authenticationRef: {name: t.authentication.name, kind: t.authentication.kind}}
			if t.useCachedMetrics {useCachedMetrics: true}
			if t.type == "cpu" || t.type == "memory" {metricType: t.metricType}
			metadata: {
				if t.type == "cpu" || t.type == "memory" {
					value: (_s & {in: t.value}).out
					if t.containerName != _|_ {containerName: t.containerName}
				}
				if t.type == "prometheus" {
					serverAddress: t.serverAddress
					query:         t.query
					threshold:     (_s & {in: t.threshold}).out
					if t.activationThreshold != _|_ {activationThreshold: (_s & {in: t.activationThreshold}).out}
					if t.namespace != _|_ {namespace: t.namespace}
					ignoreNullValues: (_s & {in: t.ignoreNullValues}).out
					if t.unsafeSsl {unsafeSsl: "true"}
					if t.authMode != _|_ {authModes: t.authMode}
				}
				if t.type == "kafka" {
					bootstrapServers: t.bootstrapServers
					consumerGroup:    t.consumerGroup
					if t.topic != _|_ {topic: t.topic}
					lagThreshold:           (_s & {in: t.lagThreshold}).out
					activationLagThreshold: (_s & {in: t.activationLagThreshold}).out
					offsetResetPolicy:      t.offsetResetPolicy
					allowIdleConsumers:     (_s & {in: t.allowIdleConsumers}).out
					if t.sasl != "none" {sasl: t.sasl}
					if t.tls {tls: "enable"}
				}
				if t.type == "rabbitmq" {
					if t.host != _|_ {host: t.host}
					queueName: t.queueName
					mode:      *t.mode | "QueueLength"
					value:     (_s & {in: t.value}).out
					if t.activationValue != _|_ {activationValue: (_s & {in: t.activationValue}).out}
					protocol: t.protocol
					if t.vhostName != _|_ {vhostName: t.vhostName}
				}
				if t.type == "aws-sqs-queue" {
					queueURL:              t.queueURL
					awsRegion:             t.awsRegion
					queueLength:           (_s & {in: t.queueLength}).out
					activationQueueLength: (_s & {in: t.activationQueueLength}).out
					scaleOnInFlight:       (_s & {in: t.scaleOnInFlight}).out
					scaleOnDelayed:        (_s & {in: t.scaleOnDelayed}).out
					if t.identityOwner != _|_ {identityOwner: t.identityOwner}
					if t.awsEndpoint != _|_ {awsEndpoint: t.awsEndpoint}
				}
				if t.type == "redis" || t.type == "redis-streams" {
					address: t.address
					if t.databaseIndex != _|_ {databaseIndex: (_s & {in: t.databaseIndex}).out}
					if t.enableTLS {enableTLS: "true"}
				}
				if t.type == "redis" {
					listName:   t.listName
					listLength: (_s & {in: t.listLength}).out
					if t.activationListLength != _|_ {activationListLength: (_s & {in: t.activationListLength}).out}
				}
				if t.type == "redis-streams" {
					stream: t.stream
					if t.consumerGroup != _|_ {
						consumerGroup:       t.consumerGroup
						pendingEntriesCount: (_s & {in: t.target}).out
					}
					if t.consumerGroup == _|_ {streamLength: (_s & {in: t.target}).out}
				}
				if t.type == "gcp-pubsub" {
					if t.subscriptionName != _|_ {subscriptionName: t.subscriptionName}
					if t.topicName != _|_ {topicName: t.topicName}
					mode:  *t.mode | "SubscriptionSize"
					value: (_s & {in: t.value}).out
					if t.activationValue != _|_ {activationValue: (_s & {in: t.activationValue}).out}
				}
				if t.type == "azure-servicebus" {
					for k in ["queueName", "topicName", "subscriptionName", "namespace"] if t[k] != _|_ {(k): t[k]}
					messageCount: (_s & {in: t.messageCount}).out
					if t.activationMessageCount != _|_ {activationMessageCount: (_s & {in: t.activationMessageCount}).out}
				}
				if t.type == "nats-jetstream" {
					natsServerMonitoringEndpoint: t.natsServerMonitoringEndpoint
					if t.account != _|_ {account: t.account}
					stream:       t.stream
					consumer:     t.consumer
					lagThreshold: (_s & {in: t.lagThreshold}).out
					if t.activationLagThreshold != _|_ {activationLagThreshold: (_s & {in: t.activationLagThreshold}).out}
					if t.useHttps {useHttps: "true"}
				}
				if t.type == "metrics-api" {
					url:           t.url
					valueLocation: t.valueLocation
					targetValue:   (_s & {in: t.targetValue}).out
					if t.activationTargetValue != _|_ {activationTargetValue: (_s & {in: t.activationTargetValue}).out}
					format: t.format
					if t.authMode != _|_ {authMode: t.authMode}
					if t.unsafeSsl {unsafeSsl: "true"}
				}
				if t.type == "kubernetes-workload" {
					podSelector: t.podSelector
					value:       (_s & {in: t.value}).out
					if t.activationValue != _|_ {activationValue: (_s & {in: t.activationValue}).out}
				}
				if t.type == "datadog" if t.clusterAgent == _|_ {
					query:      t.query
					queryValue: (_s & {in: t.queryValue}).out
					if t.queryAggregator != _|_ {queryAggregator: t.queryAggregator}
					if t.activationQueryValue != _|_ {activationQueryValue: (_s & {in: t.activationQueryValue}).out}
					if t.age != _|_ {age: (_s & {in: t.age}).out}
				}
				if t.type == "datadog" if t.clusterAgent != _|_ {
					useClusterAgentProxy:   "true"
					datadogMetricName:      t.clusterAgent.metricName
					datadogMetricNamespace: t.clusterAgent.metricNamespace
					targetValue:            (_s & {in: t.clusterAgent.targetValue}).out
					if t.clusterAgent.activationTargetValue != _|_ {activationTargetValue: (_s & {in: t.clusterAgent.activationTargetValue}).out}
				}
				if t.type == "cron" {
					timezone:        t.timezone
					start:           t.start
					end:             t.end
					desiredReplicas: (_s & {in: t.replicas}).out
				}
				if t.type == "other" {t.metadata}
				if _vendor[t.type] != _|_ {
					let V = _vendor[t.type]
					for f, k in V.keys if t[f] != _|_ if V.join[f] == _|_ {(k): (_s & {in: t[f]}).out}
					for f, sep in V.join if t[f] != _|_ {(V.keys[f]): strings.Join(t[f], sep)}
				}
			}
		}, for s in schedules {
			name: s.name
			type: "cron"
			metadata: {timezone: s.timezone, start: s.start, end: s.end, desiredReplicas: (_s & {in: s.replicas}).out}
		}]

		_otherProblems: [for t in triggers if t.type == "other" {
			let S = _scalers[t.scaler]
			let Keys = strings.Join(S.keys, ", ")
			[
				for k, v in t.metadata
				let Base = strings.TrimSuffix(k, "FromEnv")
				for p in list.Take([
					if k =~ "FromEnv$" if !list.Contains(S.env, Base) {
						"trigger \(t.name): \(t.scaler) doesn't read \(Base) from the environment"
					},
					if k !~ "FromEnv$" if list.Contains(S.auth, k) {
						"trigger \(t.name): \(t.scaler) reads \(k) only from a TriggerAuthentication: put it in a Secret and name the TriggerAuthentication in authentication"
					},
					if k !~ "FromEnv$" if k =~ Secret {
						"trigger \(t.name): \(k) is a secret: put it in a Secret and name a TriggerAuthentication reading it in authentication, not in metadata"
					},
					if k !~ "FromEnv$" if !list.Contains(S.keys, k) {
						"trigger \(t.name): \(t.scaler) has no setting \(k); it reads \(Keys)"
					},
					if S.enums[k] != _|_ if !list.Contains(S.enums[k], v) {
						"trigger \(t.name): \(k) is \(v); \(t.scaler) takes \(strings.Join(S.enums[k], ", "))"
					},
				], 1) {p},
				for k in S.required if t.metadata[k] == _|_ if t.metadata["\(k)FromEnv"] == _|_ {
					"trigger \(t.name): \(t.scaler) needs \(k)"
				},
				for k in S.requiredUnlessAuth if t.authentication == _|_ if t.metadata[k] == _|_ if t.metadata["\(k)FromEnv"] == _|_ {
					"trigger \(t.name): \(t.scaler) needs \(k), in metadata or through authentication"
				},
			]
		}]

		// What _vendor says of each typed vendor trigger: settings refused in it, settings needed in it or elsewhere, and
		// settings that go together.
		_vendorProblems: [for t in triggers if _vendor[t.type] != _|_ {
			let V = _vendor[t.type]
			let Has = {for f, _ in V.keys if t[f] != _|_ {(f): true}}
			[
				for k, m in V.refuse if t[k] != _|_ {"trigger \(t.name): \(m)"},
				for n in V.needs if len([for a in n.any if Has[a] != _|_ {a}]) == 0 if !n.auth || t.authentication == _|_ {
					"trigger \(t.name): \(n.message)"
				},
				for r in V.exactlyOne if len([for a in r.fields if Has[a] != _|_ {a}]) != 1 {"trigger \(t.name): \(r.message)"},
				for r in V.together
				let N = len([for a in r.fields if Has[a] != _|_ {a}])
				if N != 0 if N != len(r.fields) {"trigger \(t.name): \(r.message)"},
				for r in V.sameLength if Has[r.fields[0]] != _|_ if Has[r.fields[1]] != _|_ if len(t[r.fields[0]]) != len(t[r.fields[1]]) {
					"trigger \(t.name): \(r.message)"
				},
			]
		}]

		// The modes each type with one takes.
		_modes: {rabbitmq: ["QueueLength", "MessageRate"], "gcp-pubsub": ["SubscriptionSize", "OldestUnackedMessageAge"]}

		let Names = [for t in triggers {t.name}, for s in schedules {s.name}]
		let Crons = [for t in triggers if t.type == "cron" {t}, for s in schedules {s}]
		problems: [
			for i, n in Names if list.Contains(list.Slice(Names, 0, i), n) {"trigger and schedule names must be unique: \(n) is used twice"},
			for c in Crons for k in ["start", "end"] if c[k] =~ Six {
				"\(c.name): \(k) \"\(c[k])\" has six fields; KEDA's cron takes five (minute hour day month weekday), without cronhpa's seconds"
			},
			for c in Crons for k in ["start", "end"] if c[k] !~ Five if c[k] !~ Six {
				"\(c.name): \(k) \"\(c[k])\" is not five-field cron (minute hour day month weekday)"
			},
			for t in triggers if t.type == "prometheus" if t.authMode != _|_ if t.authMode == "apiKey" {
				"trigger \(t.name): prometheus takes authMode basic, bearer, tls, custom or oauth, not apiKey"
			},
			for t in triggers if _modes[t.type] != _|_ if t.mode != _|_ if !list.Contains(_modes[t.type], t.mode) {
				"trigger \(t.name): \(t.type) takes mode \(strings.Join(_modes[t.type], " or ")), not \(t.mode)"
			},
			for t in triggers if t.type == "datadog" if t.clusterAgent == _|_ for k in ["query", "queryValue"] if t[k] == _|_ {
				"trigger \(t.name): datadog needs \(k), or clusterAgent to read a DatadogMetric"
			},
			for t in triggers if t.type == "datadog" if t.clusterAgent != _|_ for k in ["query", "queryValue", "queryAggregator", "activationQueryValue", "age"] if t[k] != _|_ {
				"trigger \(t.name): \(k) is for a query through Datadog's API; clusterAgent reads a DatadogMetric"
			},
			for t in triggers if t.useCachedMetrics if list.Contains(["cpu", "memory", "cron"], t.type) {
				"trigger \(t.name): useCachedMetrics doesn't apply to \(t.type), which KEDA doesn't poll"
			},
			for t in triggers if t.type == "rabbitmq" if t.host == _|_ if t.authentication == _|_ {
				"trigger \(t.name): rabbitmq needs host, or authentication giving it"
			},
			for t in triggers if t.type == "rabbitmq" if t.host != _|_ if t.host =~ "@" {
				"trigger \(t.name): host carries credentials; put the whole host in a Secret and read it through authentication"
			},
			for t in triggers if t.type == "kafka" if t.sasl != "none" if t.authentication == _|_ {
				"trigger \(t.name): sasl \(t.sasl) reads its user and password through authentication"
			},
			for t in triggers if t.type == "gcp-pubsub" if (t.subscriptionName == _|_) == (t.topicName == _|_) {
				"trigger \(t.name): gcp-pubsub reads exactly one of subscriptionName or topicName"
			},
			for t in triggers if t.type == "azure-servicebus" if (t.queueName == _|_) == (t.topicName == _|_) {
				"trigger \(t.name): azure-servicebus reads exactly one of queueName, or topicName with subscriptionName"
			},
			for t in triggers if t.type == "azure-servicebus" if t.topicName != _|_ if t.subscriptionName == _|_ {
				"trigger \(t.name): topicName needs subscriptionName"
			},
			for ps in _otherProblems for p in ps {p},
			for ps in _vendorProblems for p in ps {p},
		]
	}

	// _vendor is what KEDA 2.21.1's scaler schema and hack/keda-scalers/vendors/ say of each typed vendor trigger: its fields
	// and the KEDA settings they render as (keys), lists and their separators (join), settings refused in the trigger
	// and why (refuse), settings needed in the trigger or elsewhere (needs), and fields that go together.
	_vendor: {
		"aws-cloudwatch": {
			keys: {namespace: "namespace", metricName: "metricName", dimensionName: "dimensionName", dimensionValue: "dimensionValue", expression: "expression", targetMetricValue: "targetMetricValue", activationTargetMetricValue: "activationTargetMetricValue", minMetricValue: "minMetricValue", ignoreNullValues: "ignoreNullValues", metricCollectionTime: "metricCollectionTime", metricStat: "metricStat", metricUnit: "metricUnit", metricStatPeriod: "metricStatPeriod", metricEndTimeOffset: "metricEndTimeOffset", awsAccountId: "awsAccountId", awsRegion: "awsRegion", awsEndpoint: "awsEndpoint", identityOwner: "identityOwner"}
			join: {dimensionName: ";", dimensionValue: ";"}
			refuse: {}
			needs: [{any: ["targetMetricValue"], auth: false, message: "aws-cloudwatch needs targetMetricValue"}, {any: ["awsRegion"], auth: false, message: "aws-cloudwatch needs awsRegion"}]
			exactlyOne: [{fields: ["expression", "metricName"], message: "aws-cloudwatch reads exactly one of expression or metricName"}]
			together: [{fields: ["namespace", "metricName", "dimensionName", "dimensionValue"], message: "aws-cloudwatch reads namespace, metricName, dimensionName and dimensionValue together, or none of them"}]
			sameLength: [{fields: ["dimensionName", "dimensionValue"], message: "aws-cloudwatch needs as many dimensionName as dimensionValue"}]
		}
		"aws-dynamodb": {
			keys: {tableName: "tableName", keyConditionExpression: "keyConditionExpression", expressionAttributeNames: "expressionAttributeNames", expressionAttributeValues: "expressionAttributeValues", targetValue: "targetValue", activationTargetValue: "activationTargetValue", indexName: "indexName", filterExpression: "filterExpression", awsRegion: "awsRegion", awsEndpoint: "awsEndpoint", identityOwner: "identityOwner"}
			join: {}
			refuse: {}
			needs: [{any: ["tableName"], auth: false, message: "aws-dynamodb needs tableName"}, {any: ["keyConditionExpression"], auth: false, message: "aws-dynamodb needs keyConditionExpression"}, {any: ["expressionAttributeNames"], auth: false, message: "aws-dynamodb needs expressionAttributeNames"}, {any: ["expressionAttributeValues"], auth: false, message: "aws-dynamodb needs expressionAttributeValues"}, {any: ["targetValue"], auth: false, message: "aws-dynamodb needs targetValue"}, {any: ["awsRegion"], auth: false, message: "aws-dynamodb needs awsRegion"}]
			exactlyOne: []
			together: []
			sameLength: []
		}
		"aws-dynamodb-streams": {
			keys: {tableName: "tableName", shardCount: "shardCount", activationShardCount: "activationShardCount", awsRegion: "awsRegion", awsEndpoint: "awsEndpoint", identityOwner: "identityOwner"}
			join: {}
			refuse: {}
			needs: [{any: ["tableName"], auth: false, message: "aws-dynamodb-streams needs tableName"}, {any: ["awsRegion"], auth: false, message: "aws-dynamodb-streams needs awsRegion"}]
			exactlyOne: []
			together: []
			sameLength: []
		}
		"aws-kinesis-stream": {
			keys: {streamName: "streamName", shardCount: "shardCount", activationShardCount: "activationShardCount", awsRegion: "awsRegion", awsEndpoint: "awsEndpoint", identityOwner: "identityOwner"}
			join: {}
			refuse: {}
			needs: [{any: ["streamName"], auth: false, message: "aws-kinesis-stream needs streamName"}, {any: ["awsRegion"], auth: false, message: "aws-kinesis-stream needs awsRegion"}]
			exactlyOne: []
			together: []
			sameLength: []
		}
		"azure-app-insights": {
			keys: {metricId: "metricId", metricAggregationType: "metricAggregationType", metricAggregationTimespan: "metricAggregationTimespan", targetValue: "targetValue", activationTargetValue: "activationTargetValue", metricFilter: "metricFilter", applicationInsightsId: "applicationInsightsId", applicationInsightsIdFromEnv: "applicationInsightsIdFromEnv", tenantId: "tenantId", tenantIdFromEnv: "tenantIdFromEnv", clientId: "activeDirectoryClientId", clientIdFromEnv: "activeDirectoryClientIdFromEnv", ignoreNullValues: "ignoreNullValues", cloud: "cloud", appInsightsResourceURL: "appInsightsResourceURL", activeDirectoryClientPasswordFromEnv: "activeDirectoryClientPasswordFromEnv"}
			join: {}
			refuse: {activeDirectoryClientPassword: "azure-app-insights reads activeDirectoryClientPassword only from a TriggerAuthentication: put it in a Secret and name the TriggerAuthentication in authentication, or read it from the workload's environment with activeDirectoryClientPasswordFromEnv"}
			needs: [{any: ["metricId"], auth: false, message: "azure-app-insights needs metricId"}, {any: ["metricAggregationType"], auth: false, message: "azure-app-insights needs metricAggregationType"}, {any: ["metricAggregationTimespan"], auth: false, message: "azure-app-insights needs metricAggregationTimespan"}, {any: ["targetValue"], auth: false, message: "azure-app-insights needs targetValue"}, {any: ["applicationInsightsId", "applicationInsightsIdFromEnv"], auth: true, message: "azure-app-insights needs applicationInsightsId, in the trigger, as applicationInsightsIdFromEnv or through authentication"}, {any: ["tenantId", "tenantIdFromEnv"], auth: true, message: "azure-app-insights needs tenantId, in the trigger, as tenantIdFromEnv or through authentication"}]
			exactlyOne: []
			together: []
			sameLength: []
		}
		"azure-blob": {
			keys: {blobContainerName: "blobContainerName", blobCount: "blobCount", activationBlobCount: "activationBlobCount", blobPrefix: "blobPrefix", accountName: "accountName", blobDelimiter: "blobDelimiter", recursive: "recursive", globPattern: "globPattern", endpointSuffix: "endpointSuffix", connectionFromEnv: "connectionFromEnv"}
			join: {}
			refuse: {connection: "connection is a secret: put it in a Secret and name a TriggerAuthentication reading it in authentication, or read it from the workload's environment with connectionFromEnv"}
			needs: [{any: ["blobContainerName"], auth: false, message: "azure-blob needs blobContainerName"}]
			exactlyOne: []
			together: []
			sameLength: []
		}
		"azure-cosmosdb": {
			keys: {databaseId: "databaseId", containerId: "containerId", leaseDatabaseId: "leaseDatabaseId", leaseContainerId: "leaseContainerId", processorName: "processorName", changeFeedLagThreshold: "changeFeedLagThreshold", activationChangeFeedLagThreshold: "activationChangeFeedLagThreshold", endpoint: "endpoint", leaseEndpoint: "leaseEndpoint", connectionFromEnv: "connectionFromEnv", leaseConnectionFromEnv: "leaseConnectionFromEnv", cosmosDBKeyFromEnv: "cosmosDBKeyFromEnv", leaseCosmosDBKeyFromEnv: "leaseCosmosDBKeyFromEnv"}
			join: {}
			refuse: {clientId: "azure-cosmosdb reads clientId only from a TriggerAuthentication: put it in a Secret and name the TriggerAuthentication in authentication", clientSecret: "azure-cosmosdb reads clientSecret only from a TriggerAuthentication: put it in a Secret and name the TriggerAuthentication in authentication", connection: "connection is a secret: put it in a Secret and name a TriggerAuthentication reading it in authentication, or read it from the workload's environment with connectionFromEnv", cosmosDBKey: "azure-cosmosdb reads cosmosDBKey only from a TriggerAuthentication: put it in a Secret and name the TriggerAuthentication in authentication, or read it from the workload's environment with cosmosDBKeyFromEnv", leaseConnection: "leaseConnection is a secret: put it in a Secret and name a TriggerAuthentication reading it in authentication, or read it from the workload's environment with leaseConnectionFromEnv", leaseCosmosDBKey: "azure-cosmosdb reads leaseCosmosDBKey only from a TriggerAuthentication: put it in a Secret and name the TriggerAuthentication in authentication, or read it from the workload's environment with leaseCosmosDBKeyFromEnv", tenantId: "azure-cosmosdb reads tenantId only from a TriggerAuthentication: put it in a Secret and name the TriggerAuthentication in authentication"}
			needs: [{any: ["databaseId"], auth: false, message: "azure-cosmosdb needs databaseId"}, {any: ["containerId"], auth: false, message: "azure-cosmosdb needs containerId"}, {any: ["leaseDatabaseId"], auth: false, message: "azure-cosmosdb needs leaseDatabaseId"}, {any: ["leaseContainerId"], auth: false, message: "azure-cosmosdb needs leaseContainerId"}, {any: ["processorName"], auth: false, message: "azure-cosmosdb needs processorName"}]
			exactlyOne: []
			together: []
			sameLength: []
		}
		"azure-data-explorer": {
			keys: {endpoint: "endpoint", databaseName: "databaseName", query: "query", threshold: "threshold", activationThreshold: "activationThreshold", tenantId: "tenantId", tenantIdFromEnv: "tenantIdFromEnv", clientId: "clientId", clientIdFromEnv: "clientIdFromEnv"}
			join: {}
			refuse: {clientSecret: "azure-data-explorer reads clientSecret only from a TriggerAuthentication: put it in a Secret and name the TriggerAuthentication in authentication"}
			needs: [{any: ["endpoint"], auth: false, message: "azure-data-explorer needs endpoint"}, {any: ["databaseName"], auth: false, message: "azure-data-explorer needs databaseName"}, {any: ["query"], auth: false, message: "azure-data-explorer needs query"}, {any: ["threshold"], auth: false, message: "azure-data-explorer needs threshold"}]
			exactlyOne: []
			together: []
			sameLength: []
		}
		"azure-eventhub": {
			keys: {eventHubNamespace: "eventHubNamespace", eventHubNamespaceFromEnv: "eventHubNamespaceFromEnv", eventHubName: "eventHubName", eventHubNameFromEnv: "eventHubNameFromEnv", consumerGroup: "consumerGroup", unprocessedEventThreshold: "unprocessedEventThreshold", activationUnprocessedEventThreshold: "activationUnprocessedEventThreshold", storageAccountName: "storageAccountName", blobContainer: "blobContainer", checkpointStrategy: "checkpointStrategy", stalePartitionInfoThreshold: "stalePartitionInfoThreshold", connectionFromEnv: "connectionFromEnv", storageConnectionFromEnv: "storageConnectionFromEnv"}
			join: {}
			refuse: {connection: "azure-eventhub reads connection only from a TriggerAuthentication: put it in a Secret and name the TriggerAuthentication in authentication, or read it from the workload's environment with connectionFromEnv", storageConnection: "azure-eventhub reads storageConnection only from a TriggerAuthentication: put it in a Secret and name the TriggerAuthentication in authentication, or read it from the workload's environment with storageConnectionFromEnv"}
			needs: []
			exactlyOne: []
			together: []
			sameLength: []
		}
		"azure-log-analytics": {
			keys: {workspaceId: "workspaceId", workspaceIdFromEnv: "workspaceIdFromEnv", query: "query", threshold: "threshold", activationThreshold: "activationThreshold", tenantId: "tenantId", tenantIdFromEnv: "tenantIdFromEnv", clientId: "clientId", clientIdFromEnv: "clientIdFromEnv", clientSecretFromEnv: "clientSecretFromEnv", cloud: "cloud", logAnalyticsResourceURL: "logAnalyticsResourceURL", unsafeSsl: "unsafeSsl", timeout: "timeout"}
			join: {}
			refuse: {clientSecret: "clientSecret is a secret: put it in a Secret and name a TriggerAuthentication reading it in authentication, or read it from the workload's environment with clientSecretFromEnv"}
			needs: [{any: ["workspaceId", "workspaceIdFromEnv"], auth: true, message: "azure-log-analytics needs workspaceId, in the trigger, as workspaceIdFromEnv or through authentication"}, {any: ["query"], auth: false, message: "azure-log-analytics needs query"}, {any: ["threshold"], auth: false, message: "azure-log-analytics needs threshold"}]
			exactlyOne: []
			together: []
			sameLength: []
		}
		"azure-monitor": {
			keys: {resourceURI: "resourceURI", subscriptionId: "subscriptionId", resourceGroupName: "resourceGroupName", tenantId: "tenantId", metricName: "metricName", metricAggregationType: "metricAggregationType", targetValue: "targetValue", activationTargetValue: "activationTargetValue", metricNamespace: "metricNamespace", metricFilter: "metricFilter", metricInterval: "metricInterval", metricAggregationInterval: "metricAggregationInterval", clientId: "activeDirectoryClientId", clientIdFromEnv: "activeDirectoryClientIdFromEnv", activeDirectoryClientPasswordFromEnv: "activeDirectoryClientPasswordFromEnv", cloud: "cloud", azureResourceManagerEndpoint: "azureResourceManagerEndpoint"}
			join: {}
			refuse: {activeDirectoryClientPassword: "activeDirectoryClientPassword is a secret: put it in a Secret and name a TriggerAuthentication reading it in authentication, or read it from the workload's environment with activeDirectoryClientPasswordFromEnv"}
			needs: [{any: ["resourceURI"], auth: false, message: "azure-monitor needs resourceURI"}, {any: ["subscriptionId"], auth: false, message: "azure-monitor needs subscriptionId"}, {any: ["resourceGroupName"], auth: false, message: "azure-monitor needs resourceGroupName"}, {any: ["tenantId"], auth: false, message: "azure-monitor needs tenantId"}, {any: ["metricName"], auth: false, message: "azure-monitor needs metricName"}, {any: ["metricAggregationType"], auth: false, message: "azure-monitor needs metricAggregationType"}, {any: ["targetValue"], auth: false, message: "azure-monitor needs targetValue"}]
			exactlyOne: []
			together: []
			sameLength: []
		}
		"azure-pipelines": {
			keys: {organizationURL: "organizationURL", organizationURLFromEnv: "organizationURLFromEnv", poolName: "poolName", poolId: "poolID", targetPipelinesQueueLength: "targetPipelinesQueueLength", activationTargetPipelinesQueueLength: "activationTargetPipelinesQueueLength", demands: "demands", parent: "parent", jobsToFetch: "jobsToFetch", fetchUnfinishedJobsOnly: "fetchUnfinishedJobsOnly", scaleOnInFlight: "scaleOnInFlight", requireAllDemands: "requireAllDemands", requireAllDemandsAndIgnoreOthers: "requireAllDemandsAndIgnoreOthers", caseInsensitiveDemandsProcessing: "caseInsensitiveDemandsProcessing", personalAccessTokenFromEnv: "personalAccessTokenFromEnv"}
			join: {}
			refuse: {personalAccessToken: "azure-pipelines reads personalAccessToken only from a TriggerAuthentication: put it in a Secret and name the TriggerAuthentication in authentication, or read it from the workload's environment with personalAccessTokenFromEnv"}
			needs: [{any: ["organizationURL", "organizationURLFromEnv"], auth: true, message: "azure-pipelines needs organizationURL, in the trigger, as organizationURLFromEnv or through authentication"}]
			exactlyOne: [{fields: ["poolName", "poolId"], message: "azure-pipelines reads exactly one of poolName or poolId"}]
			together: []
			sameLength: []
		}
		"azure-queue": {
			keys: {queueName: "queueName", queueLength: "queueLength", activationQueueLength: "activationQueueLength", queueLengthStrategy: "queueLengthStrategy", accountName: "accountName", endpointSuffix: "endpointSuffix", connectionFromEnv: "connectionFromEnv"}
			join: {}
			refuse: {connection: "connection is a secret: put it in a Secret and name a TriggerAuthentication reading it in authentication, or read it from the workload's environment with connectionFromEnv"}
			needs: [{any: ["queueName"], auth: false, message: "azure-queue needs queueName"}]
			exactlyOne: []
			together: []
			sameLength: []
		}
		"gcp-cloudtasks": {
			keys: {projectId: "projectID", queueName: "queueName", value: "value", activationValue: "activationValue", filterDuration: "filterDuration", credentialsFromEnv: "credentialsFromEnv", credentialsFromEnvFile: "credentialsFromEnvFile"}
			join: {}
			refuse: {credentials: "credentials is a secret: put it in a Secret and name a TriggerAuthentication reading it in authentication, or read it from the workload's environment with credentialsFromEnv"}
			needs: [{any: ["projectId"], auth: false, message: "gcp-cloudtasks needs projectId"}, {any: ["queueName"], auth: false, message: "gcp-cloudtasks needs queueName"}]
			exactlyOne: []
			together: []
			sameLength: []
		}
		"gcp-spanner": {
			keys: {projectId: "projectId", instanceId: "instanceId", databaseId: "databaseId", query: "query", targetValue: "targetValue", activationValue: "activationValue", credentialsFromEnv: "credentialsFromEnv", credentialsFromEnvFile: "credentialsFromEnvFile"}
			join: {}
			refuse: {credentials: "credentials is a secret: put it in a Secret and name a TriggerAuthentication reading it in authentication, or read it from the workload's environment with credentialsFromEnv"}
			needs: [{any: ["projectId"], auth: false, message: "gcp-spanner needs projectId"}, {any: ["instanceId"], auth: false, message: "gcp-spanner needs instanceId"}, {any: ["databaseId"], auth: false, message: "gcp-spanner needs databaseId"}, {any: ["query"], auth: false, message: "gcp-spanner needs query"}]
			exactlyOne: []
			together: []
			sameLength: []
		}
		"gcp-stackdriver": {
			keys: {projectId: "projectId", filter: "filter", targetValue: "targetValue", activationTargetValue: "activationTargetValue", valueIfNull: "valueIfNull", filterDuration: "filterDuration", alignmentPeriodSeconds: "alignmentPeriodSeconds", alignmentAligner: "alignmentAligner", alignmentReducer: "alignmentReducer", credentialsFromEnv: "credentialsFromEnv", credentialsFromEnvFile: "credentialsFromEnvFile"}
			join: {}
			refuse: {credentials: "credentials is a secret: put it in a Secret and name a TriggerAuthentication reading it in authentication, or read it from the workload's environment with credentialsFromEnv"}
			needs: [{any: ["projectId"], auth: false, message: "gcp-stackdriver needs projectId"}, {any: ["filter"], auth: false, message: "gcp-stackdriver needs filter"}]
			exactlyOne: []
			together: []
			sameLength: []
		}
		"gcp-storage": {
			keys: {bucketName: "bucketName", targetObjectCount: "targetObjectCount", activationTargetObjectCount: "activationTargetObjectCount", blobPrefix: "blobPrefix", blobDelimiter: "blobDelimiter", maxBucketItemsToScan: "maxBucketItemsToScan", credentialsFromEnv: "credentialsFromEnv", credentialsFromEnvFile: "credentialsFromEnvFile"}
			join: {}
			refuse: {credentials: "credentials is a secret: put it in a Secret and name a TriggerAuthentication reading it in authentication, or read it from the workload's environment with credentialsFromEnv"}
			needs: [{any: ["bucketName"], auth: false, message: "gcp-storage needs bucketName"}]
			exactlyOne: []
			together: []
			sameLength: []
		}
	}

	// #OtherScaler is every scaler in KEDA 2.21.1's scaler schema a trigger of type other can name.
	#OtherScaler: "activemq" | "apache-kafka" | "arangodb" | "artemis-queue" | "aws-cloudwatch" | "aws-dynamodb" | "aws-dynamodb-streams" | "aws-kinesis-stream" | "aws-sqs-queue" | "azure-app-insights" | "azure-blob" | "azure-cosmosdb" | "azure-data-explorer" | "azure-eventhub" | "azure-log-analytics" | "azure-monitor" | "azure-pipelines" | "azure-queue" | "azure-servicebus" | "beanstalkd" | "cassandra" | "clickhouse" | "couchdb" | "cron" | "datadog" | "dynatrace" | "elastic-forecast" | "elasticsearch" | "etcd" | "external" | "external-push" | "forgejo-runner" | "gcp-cloudtasks" | "gcp-pubsub" | "gcp-spanner" | "gcp-stackdriver" | "gcp-storage" | "github-runner" | "graphite" | "huawei-cloudeye" | "ibmmq" | "influxdb" | "kafka" | "kubernetes-resource" | "kubernetes-workload" | "liiklus" | "loki" | "metrics-api" | "mongodb" | "mssql" | "mysql" | "nats-jetstream" | "new-relic" | "nsq" | "opensearch" | "openstack-metric" | "openstack-swift" | "postgresql" | "predictkube" | "prometheus" | "pulsar" | "rabbitmq" | "redis" | "redis-cluster" | "redis-cluster-streams" | "redis-sentinel" | "redis-sentinel-streams" | "redis-streams" | "selenium-grid" | "solace-direct-messaging" | "solace-event-queue" | "solarwinds" | "solr" | "splunk" | "splunk-observability" | "sumologic" | "temporal"

	// _scalers is what KEDA 2.21.1's scaler schema says of each: the settings read from metadata (keys), from the
	// workload's environment as <key>FromEnv (env), and only elsewhere (auth); those it needs, in metadata or, for
	// requiredUnlessAuth, through authentication; and the values a setting takes (enums).
	_scalers: {
		"activemq": {keys: ["activationTargetQueueSize", "brokerName", "corsHeader", "destinationName", "managementEndpoint", "password", "restAPITemplate", "targetQueueSize", "username"], env: ["managementEndpoint", "password", "username"], auth: [], required: [], requiredUnlessAuth: ["password", "username"], enums: {}}
		"apache-kafka": {keys: ["activationLagThreshold", "allowIdleConsumers", "awsRegion", "bootstrapServers", "consumerGroup", "ensureEvenDistributionOfPartitions", "excludePersistentLag", "lagThreshold", "limitToPartitionsWithLag", "offsetResetPolicy", "partitionLimitation", "sasl", "scaleToZeroOnInvalidOffset", "tls", "topic"], env: ["bootstrapServers", "consumerGroup", "topic"], auth: ["ca", "cert", "key", "keyPassword", "password", "username"], required: ["bootstrapServers", "consumerGroup"], requiredUnlessAuth: [], enums: {"offsetResetPolicy": ["earliest", "latest"], "sasl": ["none", "plaintext", "scram_sha256", "scram_sha512", "gssapi", "aws_msk_iam"], "tls": ["enable", "disable"]}}
		"arangodb": {keys: ["activationQueryValue", "apiKey", "authMode", "authModes", "collection", "connectionLimit", "dbName", "endpoints", "keyParamName", "method", "query", "queryValue", "unsafeSsl"], env: [], auth: ["bearerToken", "ca", "cert", "clientID", "clientSecret", "customAuthHeader", "customAuthValue", "endpointParams", "key", "oauthTokenURI", "password", "scope", "scopes", "token", "username"], required: ["collection", "query"], requiredUnlessAuth: ["dbName", "endpoints"], enums: {"authMode": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "authModes": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "method": ["header", "query"]}}
		"artemis-queue": {keys: ["activationQueueLength", "brokerAddress", "brokerName", "corsHeader", "managementEndpoint", "password", "queueLength", "queueName", "restApiTemplate", "unsafeSsl", "username"], env: ["password", "username"], auth: ["ca", "cert", "key", "keyPassword"], required: [], requiredUnlessAuth: ["password", "username"], enums: {}}
		"aws-cloudwatch": {keys: ["activationTargetMetricValue", "awsAccountId", "awsEndpoint", "awsRegion", "dimensionName", "dimensionValue", "expression", "identityOwner", "ignoreNullValues", "metricCollectionTime", "metricEndTimeOffset", "metricName", "metricStat", "metricStatPeriod", "metricUnit", "minMetricValue", "namespace", "targetMetricValue"], env: [], auth: [], required: ["minMetricValue", "targetMetricValue"], requiredUnlessAuth: ["awsRegion"], enums: {}}
		"aws-dynamodb": {keys: ["activationTargetValue", "awsEndpoint", "awsRegion", "expressionAttributeNames", "expressionAttributeValues", "filterExpression", "identityOwner", "indexName", "keyConditionExpression", "tableName", "targetValue"], env: [], auth: [], required: ["expressionAttributeNames", "expressionAttributeValues", "keyConditionExpression", "tableName"], requiredUnlessAuth: ["awsRegion"], enums: {}}
		"aws-dynamodb-streams": {keys: ["activationShardCount", "awsEndpoint", "awsRegion", "identityOwner", "shardCount", "tableName"], env: [], auth: [], required: ["tableName"], requiredUnlessAuth: ["awsRegion"], enums: {}}
		"aws-kinesis-stream": {keys: ["activationShardCount", "awsEndpoint", "awsRegion", "identityOwner", "shardCount", "streamName"], env: [], auth: [], required: ["streamName"], requiredUnlessAuth: ["awsRegion"], enums: {}}
		"aws-sqs-queue": {keys: ["activationQueueLength", "awsEndpoint", "awsRegion", "identityOwner", "queueLength", "queueURL", "scaleOnDelayed", "scaleOnInFlight"], env: ["queueURL"], auth: [], required: ["queueURL"], requiredUnlessAuth: ["awsRegion"], enums: {}}
		"azure-app-insights": {keys: ["activationTargetValue", "activeDirectoryClientId", "appInsightsResourceURL", "applicationInsightsId", "cloud", "ignoreNullValues", "metricAggregationTimespan", "metricAggregationType", "metricFilter", "metricId", "targetValue", "tenantId"], env: ["activeDirectoryClientId", "activeDirectoryClientPassword", "applicationInsightsId", "tenantId"], auth: ["activeDirectoryClientPassword"], required: ["metricAggregationTimespan", "metricAggregationType", "metricId"], requiredUnlessAuth: ["applicationInsightsId", "tenantId"], enums: {}}
		"azure-blob": {keys: ["accountName", "activationBlobCount", "blobContainerName", "blobCount", "blobDelimiter", "blobPrefix", "connection", "connectionFromEnv", "endpointSuffix", "globPattern", "recursive"], env: ["connection", "connectionFromEnv"], auth: [], required: ["blobContainerName"], requiredUnlessAuth: [], enums: {}}
		"azure-cosmosdb": {keys: ["activationChangeFeedLagThreshold", "changeFeedLagThreshold", "connection", "containerId", "databaseId", "endpoint", "leaseConnection", "leaseContainerId", "leaseDatabaseId", "leaseEndpoint", "processorName"], env: ["connection", "cosmosDBKey", "leaseConnection", "leaseCosmosDBKey"], auth: ["clientId", "clientSecret", "cosmosDBKey", "leaseCosmosDBKey", "tenantId"], required: ["containerId", "databaseId", "leaseContainerId", "leaseDatabaseId", "processorName"], requiredUnlessAuth: [], enums: {}}
		"azure-data-explorer": {keys: ["activationThreshold", "clientId", "databaseName", "endpoint", "query", "tenantId", "threshold"], env: ["clientId", "tenantId"], auth: ["clientSecret"], required: ["databaseName", "endpoint", "query", "threshold"], requiredUnlessAuth: [], enums: {}}
		"azure-eventhub": {keys: ["activationUnprocessedEventThreshold", "blobContainer", "checkpointStrategy", "consumerGroup", "eventHubName", "eventHubNamespace", "stalePartitionInfoThreshold", "storageAccountName", "unprocessedEventThreshold"], env: ["connection", "eventHubName", "eventHubNamespace", "storageConnection"], auth: ["connection", "storageConnection"], required: [], requiredUnlessAuth: [], enums: {}}
		"azure-log-analytics": {keys: ["activationThreshold", "clientId", "clientSecret", "cloud", "logAnalyticsResourceURL", "query", "tenantId", "threshold", "timeout", "unsafeSsl", "workspaceId"], env: ["clientId", "clientSecret", "tenantId", "workspaceId"], auth: [], required: ["query", "threshold"], requiredUnlessAuth: ["workspaceId"], enums: {}}
		"azure-monitor": {keys: ["activationTargetValue", "activeDirectoryClientId", "activeDirectoryClientPassword", "azureResourceManagerEndpoint", "cloud", "metricAggregationInterval", "metricAggregationType", "metricFilter", "metricInterval", "metricName", "metricNamespace", "resourceGroupName", "resourceURI", "subscriptionId", "targetValue", "tenantId"], env: ["activeDirectoryClientId", "activeDirectoryClientPassword"], auth: [], required: ["metricAggregationType", "metricName", "resourceGroupName", "resourceURI", "subscriptionId", "targetValue", "tenantId"], requiredUnlessAuth: [], enums: {}}
		"azure-pipelines": {keys: ["activationTargetPipelinesQueueLength", "caseInsensitiveDemandsProcessing", "demands", "fetchUnfinishedJobsOnly", "jobsToFetch", "organizationURL", "parent", "poolID", "poolName", "requireAllDemands", "requireAllDemandsAndIgnoreOthers", "scaleOnInFlight", "targetPipelinesQueueLength"], env: ["organizationURL", "personalAccessToken"], auth: ["personalAccessToken"], required: [], requiredUnlessAuth: ["organizationURL"], enums: {}}
		"azure-queue": {keys: ["accountName", "activationQueueLength", "connection", "endpointSuffix", "queueLength", "queueLengthStrategy", "queueName"], env: ["connection"], auth: [], required: ["queueName"], requiredUnlessAuth: [], enums: {"queueLengthStrategy": ["all", "visibleonly"]}}
		"azure-servicebus": {keys: ["activationMessageCount", "messageCount", "namespace", "operation", "queueName", "subscriptionName", "topicName", "useRegex"], env: ["connection"], auth: ["connection"], required: [], requiredUnlessAuth: [], enums: {"operation": ["sum", "max", "avg"]}}
		"beanstalkd": {keys: ["activationValue", "includeDelayed", "server", "timeout", "tube", "value"], env: [], auth: [], required: ["server", "tube", "value"], requiredUnlessAuth: [], enums: {}}
		"cassandra": {keys: ["activationTargetQueryValue", "clusterIPAddress", "consistency", "keyspace", "port", "protocolVersion", "query", "targetQueryValue", "username"], env: [], auth: ["ca", "cert", "key", "password", "tls"], required: ["clusterIPAddress", "keyspace", "query", "targetQueryValue", "username"], requiredUnlessAuth: [], enums: {}}
		"clickhouse": {keys: ["activationTargetQueryValue", "connMaxLifetime", "database", "host", "maxIdleConns", "maxOpenConns", "port", "query", "targetQueryValue", "username"], env: ["connectionString", "password", "username"], auth: ["ca", "cert", "connectionString", "key", "keyPassword", "password", "tls", "unsafeSsl"], required: ["query", "targetQueryValue"], requiredUnlessAuth: [], enums: {}}
		"couchdb": {keys: ["activationQueryValue", "connectionString", "dbName", "host", "password", "port", "query", "queryValue", "username"], env: ["connectionString", "password"], auth: [], required: [], requiredUnlessAuth: [], enums: {}}
		"cron": {keys: ["desiredReplicas", "end", "start", "timezone"], env: [], auth: [], required: ["desiredReplicas", "end", "start", "timezone"], requiredUnlessAuth: [], enums: {}}
		"datadog": {keys: ["activationQueryValue", "activationTargetValue", "age", "apiKey", "authMode", "authModes", "datadogMetricName", "datadogMetricNamespace", "hpaMetricName", "keyParamName", "lastAvailablePointOffset", "method", "metricUnavailableValue", "query", "queryAggregator", "queryValue", "targetValue", "timeWindowOffset", "timeout", "useClusterAgentProxy"], env: [], auth: ["appKey", "bearerToken", "ca", "cert", "clientID", "clientSecret", "customAuthHeader", "customAuthValue", "datadogMetricsService", "datadogMetricsServicePort", "datadogNamespace", "datadogSite", "endpointParams", "key", "oauthTokenURI", "password", "scope", "scopes", "token", "unsafeSsl", "username"], required: [], requiredUnlessAuth: [], enums: {"authMode": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "authModes": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "method": ["header", "query"], "queryAggregator": ["average", "max"]}}
		"dynatrace": {keys: ["activationThreshold", "from", "host", "metricSelector", "query", "queryPollingTries", "queryPollingWait", "queryTimeoutSeconds", "threshold"], env: [], auth: ["token"], required: ["threshold"], requiredUnlessAuth: ["host"], enums: {}}
		"elastic-forecast": {keys: ["activationTargetValue", "addresses", "apiKey", "byFieldValue", "cloudID", "index", "jobID", "lookAhead", "partitionFieldValue", "password", "targetValue", "unsafeSsl", "username"], env: ["password"], auth: [], required: ["jobID", "targetValue"], requiredUnlessAuth: [], enums: {}}
		"elasticsearch": {keys: ["activationTargetValue", "addresses", "apiKey", "cloudID", "ignoreNullValues", "index", "metricName", "parameters", "password", "query", "searchTemplateName", "targetValue", "unsafeSsl", "username", "valueLocation"], env: ["password"], auth: [], required: [], requiredUnlessAuth: ["index", "targetValue", "valueLocation"], enums: {}}
		"etcd": {keys: ["activationValue", "endpoints", "value", "watchKey", "watchProgressNotifyInterval"], env: ["password", "username"], auth: ["ca", "cert", "key", "keyPassword", "password", "tls", "username"], required: ["endpoints", "value", "watchKey"], requiredUnlessAuth: [], enums: {}}
		"external": {keys: ["enableTLS", "scalerAddress", "unsafeSsl"], env: [], auth: ["caCert", "tlsClientCert", "tlsClientKey"], required: ["scalerAddress"], requiredUnlessAuth: [], enums: {}}
		"external-push": {keys: ["enableTLS", "scalerAddress", "unsafeSsl"], env: [], auth: ["caCert", "tlsClientCert", "tlsClientKey"], required: ["scalerAddress"], requiredUnlessAuth: [], enums: {}}
		"forgejo-runner": {keys: ["address", "global", "labels", "org", "owner", "repo"], env: ["token"], auth: ["token"], required: ["address", "labels"], requiredUnlessAuth: [], enums: {}}
		"gcp-cloudtasks": {keys: ["activationValue", "credentials", "credentialsFromEnvFile", "filterDuration", "projectID", "queueName", "value"], env: ["credentials", "credentialsFromEnvFile"], auth: [], required: ["projectID", "queueName"], requiredUnlessAuth: [], enums: {}}
		"gcp-pubsub": {keys: ["activationValue", "aggregation", "credentials", "credentialsFromEnvFile", "mode", "subscriptionName", "timeHorizon", "topicName", "value", "valueIfNull"], env: ["credentials", "credentialsFromEnvFile", "subscriptionName", "topicName"], auth: [], required: [], requiredUnlessAuth: [], enums: {}}
		"gcp-spanner": {keys: ["activationValue", "credentials", "credentialsFromEnvFile", "databaseId", "instanceId", "projectId", "query", "targetValue"], env: ["credentials", "credentialsFromEnvFile"], auth: [], required: ["databaseId", "instanceId", "projectId", "query"], requiredUnlessAuth: [], enums: {}}
		"gcp-stackdriver": {keys: ["activationTargetValue", "alignmentAligner", "alignmentPeriodSeconds", "alignmentReducer", "credentials", "credentialsFromEnvFile", "filter", "filterDuration", "projectId", "targetValue", "valueIfNull"], env: ["credentials", "credentialsFromEnvFile"], auth: [], required: ["filter", "projectId"], requiredUnlessAuth: [], enums: {}}
		"gcp-storage": {keys: ["activationTargetObjectCount", "blobDelimiter", "blobPrefix", "bucketName", "credentials", "credentialsFromEnvFile", "maxBucketItemsToScan", "targetObjectCount"], env: ["credentials", "credentialsFromEnvFile"], auth: [], required: ["bucketName"], requiredUnlessAuth: [], enums: {}}
		"github-runner": {keys: ["apiKey", "applicationID", "authMode", "authModes", "enableEtags", "githubApiURL", "installationID", "keyParamName", "labels", "matchUnlabeledJobsWithUnlabeledRunners", "method", "noDefaultLabels", "owner", "repos", "runnerScope", "targetWorkflowQueueLength"], env: ["applicationID", "enableEtags", "githubApiURL", "installationID", "labels", "matchUnlabeledJobsWithUnlabeledRunners", "noDefaultLabels", "owner", "repos", "runnerScope", "targetWorkflowQueueLength"], auth: ["appKey", "bearerToken", "ca", "cert", "clientID", "clientSecret", "customAuthHeader", "customAuthValue", "endpointParams", "key", "oauthTokenURI", "password", "personalAccessToken", "scope", "scopes", "token", "username"], required: ["owner", "runnerScope"], requiredUnlessAuth: [], enums: {"authMode": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "authModes": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "method": ["header", "query"], "runnerScope": ["org", "ent", "repo"]}}
		"graphite": {keys: ["activationThreshold", "apiKey", "authMode", "authModes", "keyParamName", "method", "query", "queryTime", "serverAddress", "threshold"], env: [], auth: ["bearerToken", "ca", "cert", "clientID", "clientSecret", "customAuthHeader", "customAuthValue", "endpointParams", "key", "oauthTokenURI", "password", "scope", "scopes", "token", "username"], required: ["query", "queryTime", "serverAddress"], requiredUnlessAuth: [], enums: {"authMode": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "authModes": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "method": ["header", "query"]}}
		"huawei-cloudeye": {keys: ["activationTargetMetricValue", "dimensionName", "dimensionValue", "metricCollectionTime", "metricFilter", "metricName", "metricPeriod", "namespace", "targetMetricValue"], env: [], auth: [], required: ["dimensionName", "dimensionValue", "metricName", "namespace", "targetMetricValue"], requiredUnlessAuth: [], enums: {"metricFilter": ["average", "max", "min", "sum"]}}
		"ibmmq": {keys: ["activationQueueDepth", "host", "operation", "password", "queueDepth", "queueName", "queueNames", "unsafeSsl", "username"], env: ["password", "username"], auth: ["ca", "cert", "key", "keyPassword"], required: ["host", "queueName", "queueNames"], requiredUnlessAuth: ["password", "username"], enums: {"operation": ["max", "avg", "sum"]}}
		"influxdb": {keys: ["activationThresholdValue", "database", "influxVersion", "metricKey", "organizationName", "query", "queryType", "serverURL", "thresholdValue", "unsafeSsl"], env: ["organizationName"], auth: [], required: ["query"], requiredUnlessAuth: ["serverURL"], enums: {"influxVersion": ["2", "3"]}}
		"kafka": {keys: ["activationLagThreshold", "allowIdleConsumers", "awsRegion", "bootstrapServers", "consumerGroup", "ensureEvenDistributionOfPartitions", "excludePersistentLag", "fullMetadata", "lagThreshold", "limitToPartitionsWithLag", "offsetResetPolicy", "partitionLimitation", "sasl", "saslTokenProvider", "scaleToZeroOnInvalidOffset", "tls", "topic", "unsafeSsl", "version"], env: ["bootstrapServers", "consumerGroup", "topic"], auth: ["ca", "ccacheName", "cert", "kerberosConfig", "kerberosDisableFAST", "kerberosServiceName", "key", "keyPassword", "keytab", "oauthExtensions", "oauthTokenEndpointUri", "password", "realm", "scopes", "username"], required: ["bootstrapServers", "consumerGroup"], requiredUnlessAuth: [], enums: {"offsetResetPolicy": ["latest", "earliest"], "sasl": ["none", "plaintext", "scram_sha256", "scram_sha512", "oauthbearer", "gssapi"], "saslTokenProvider": ["bearer", "aws_msk_iam"], "tls": ["enable", "disable"]}}
		"kubernetes-resource": {keys: ["activationTargetValue", "format", "key", "resourceKind", "resourceName", "targetValue", "valueLocation", "valueType"], env: [], auth: [], required: ["key", "resourceKind", "resourceName", "targetValue"], requiredUnlessAuth: [], enums: {"format": ["number", "json", "yaml"], "resourceKind": ["ConfigMap", "Secret"], "valueType": ["float64", "int64", "quantity"]}}
		"kubernetes-workload": {keys: ["activationValue", "groupByNode", "podSelector", "value"], env: [], auth: [], required: ["podSelector"], requiredUnlessAuth: [], enums: {}}
		"liiklus": {keys: ["activationLagThreshold", "address", "group", "groupVersion", "lagThreshold", "topic"], env: [], auth: [], required: ["address", "group", "topic"], requiredUnlessAuth: [], enums: {}}
		"loki": {keys: ["activationThreshold", "apiKey", "authMode", "authModes", "ignoreNullValues", "keyParamName", "method", "query", "serverAddress", "tenantName", "threshold", "unsafeSsl"], env: [], auth: ["bearerToken", "ca", "cert", "clientID", "clientSecret", "customAuthHeader", "customAuthValue", "endpointParams", "key", "oauthTokenURI", "password", "scope", "scopes", "token", "username"], required: ["query", "serverAddress", "threshold"], requiredUnlessAuth: [], enums: {"authMode": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "authModes": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "method": ["header", "query"]}}
		"metrics-api": {keys: ["activationTargetValue", "aggregateFromKubeServiceEndpoints", "aggregationType", "apiKey", "authMode", "authModes", "format", "keyParamName", "method", "targetValue", "timeout", "unsafeSsl", "url", "valueLocation"], env: [], auth: ["bearerToken", "ca", "cert", "clientID", "clientSecret", "customAuthHeader", "customAuthValue", "endpointParams", "key", "oauthTokenURI", "password", "scope", "scopes", "token", "username"], required: ["url", "valueLocation"], requiredUnlessAuth: [], enums: {"aggregationType": ["average", "sum", "max", "min"], "authMode": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "authModes": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "format": ["prometheus", "json", "xml", "yaml"], "method": ["header", "query"]}}
		"mongodb": {keys: ["activationQueryValue", "collection", "connectionString", "dbName", "host", "password", "port", "query", "queryValue", "scheme", "username"], env: ["connectionString", "password"], auth: ["ca", "cert", "key", "keyPassword", "tls"], required: ["collection", "query", "queryValue"], requiredUnlessAuth: ["dbName"], enums: {}}
		"mssql": {keys: ["activationTargetValue", "database", "driverName", "host", "port", "query", "targetValue", "username"], env: ["connectionString", "password"], auth: ["connectionString", "password"], required: ["query", "targetValue"], requiredUnlessAuth: [], enums: {"driverName": ["sqlserver", "azuresql"]}}
		"mysql": {keys: ["activationQueryValue", "dbName", "host", "metricName", "port", "query", "queryValue", "username"], env: ["connectionString", "password", "username"], auth: ["connectionString", "password"], required: ["query", "queryValue"], requiredUnlessAuth: [], enums: {}}
		"nats-jetstream": {keys: ["account", "accountID", "activationLagThreshold", "consumer", "lagThreshold", "natsServerMonitoringEndpoint", "stream", "useHttps"], env: [], auth: [], required: ["consumer", "stream"], requiredUnlessAuth: ["natsServerMonitoringEndpoint"], enums: {}}
		"new-relic": {keys: ["account", "activationThreshold", "noDataError", "nrql", "queryKey", "region", "threshold"], env: [], auth: [], required: ["nrql", "threshold"], requiredUnlessAuth: ["account", "queryKey"], enums: {}}
		"nsq": {keys: ["activationDepthThreshold", "channel", "depthThreshold", "nsqLookupdHTTPAddresses", "topic", "unsafeSsl", "useHttps"], env: ["activationDepthThreshold", "channel", "depthThreshold", "nsqLookupdHTTPAddresses", "topic", "unsafeSsl", "useHttps"], auth: [], required: ["channel", "nsqLookupdHTTPAddresses", "topic"], requiredUnlessAuth: [], enums: {}}
		"opensearch": {keys: ["activationTargetValue", "addresses", "caCert", "clientCert", "clientKey", "enableTLS", "ignoreNullValues", "index", "metricName", "parameters", "password", "query", "searchTemplateName", "targetValue", "unsafeSsl", "username", "valueLocation"], env: ["password"], auth: [], required: [], requiredUnlessAuth: ["addresses", "index", "targetValue", "valueLocation"], enums: {}}
		"openstack-metric": {keys: ["activationThreshold", "aggregationMethod", "granularity", "metricID", "metricsURL", "threshold", "timeout"], env: [], auth: [], required: ["aggregationMethod", "granularity", "metricID", "metricsURL"], requiredUnlessAuth: [], enums: {}}
		"openstack-swift": {keys: ["activationObjectCount", "containerName", "objectCount", "objectDelimiter", "objectLimit", "objectPrefix", "onlyFiles", "swiftURL", "timeout"], env: [], auth: ["appCredentialID", "appCredentialSecret", "authURL", "password", "projectID", "regionName", "userID"], required: ["containerName"], requiredUnlessAuth: [], enums: {}}
		"postgresql": {keys: ["activationTargetQueryValue", "dbName", "host", "port", "query", "sslmode", "targetQueryValue", "userName"], env: ["connection", "password"], auth: ["connection", "password"], required: ["query"], requiredUnlessAuth: [], enums: {}}
		"predictkube": {keys: ["activationThreshold", "apiKey", "authMode", "authModes", "historyTimeWindow", "keyParamName", "method", "predictHorizon", "prometheusAddress", "query", "queryStep", "threshold"], env: [], auth: ["bearerToken", "ca", "cert", "clientID", "clientSecret", "customAuthHeader", "customAuthValue", "endpointParams", "key", "oauthTokenURI", "password", "scope", "scopes", "token", "username"], required: ["historyTimeWindow", "predictHorizon", "prometheusAddress", "query", "queryStep"], requiredUnlessAuth: [], enums: {"authMode": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "authModes": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "method": ["header", "query"]}}
		"prometheus": {keys: ["activationThreshold", "apiKey", "authMode", "authModes", "awsRegion", "customHeaders", "identityOwner", "ignoreNullValues", "keyParamName", "method", "namespace", "query", "queryParameters", "serverAddress", "threshold", "timeout", "unsafeSsl"], env: [], auth: ["bearerToken", "ca", "cert", "clientID", "clientSecret", "customAuthHeader", "customAuthValue", "endpointParams", "key", "oauthTokenURI", "password", "scope", "scopes", "token", "username"], required: ["query", "serverAddress", "threshold"], requiredUnlessAuth: [], enums: {"authMode": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "authModes": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "method": ["header", "query"]}}
		"pulsar": {keys: ["activationMsgBacklogThreshold", "adminURL", "apiKey", "authMode", "authModes", "isPartitionedTopic", "keyParamName", "method", "msgBacklogThreshold", "subscription", "tls", "topic"], env: ["adminURL", "subscription", "topic"], auth: ["bearerToken", "ca", "cert", "clientID", "clientSecret", "customAuthHeader", "customAuthValue", "endpointParams", "key", "oauthTokenURI", "password", "scope", "scopes", "token", "username"], required: ["adminURL", "subscription", "topic"], requiredUnlessAuth: [], enums: {"authMode": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "authModes": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "method": ["header", "query"]}}
		"rabbitmq": {keys: ["activationValue", "apiKey", "authMode", "authModes", "excludeUnacknowledged", "host", "keyParamName", "method", "mode", "operation", "pageSize", "protocol", "queueLength", "queueName", "timeout", "unsafeSsl", "useRegex", "value", "vhostName"], env: ["host", "password", "username"], auth: ["bearerToken", "ca", "cert", "clientID", "clientSecret", "customAuthHeader", "customAuthValue", "endpointParams", "key", "keyPassword", "oauthTokenURI", "password", "scope", "scopes", "tls", "token", "username", "workloadIdentityResource"], required: ["queueName"], requiredUnlessAuth: ["host"], enums: {"authMode": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "authModes": ["apiKey", "basic", "tls", "bearer", "custom", "oauth"], "method": ["header", "query"]}}
		"redis": {keys: ["activationListLength", "address", "addresses", "databaseIndex", "enableTLS", "host", "hosts", "listLength", "listName", "password", "port", "ports", "sentinelMaster", "sentinelPassword", "sentinelUsername", "unsafeSsl", "username"], env: ["address", "addresses", "host", "hosts", "password", "port", "ports", "sentinelMaster", "sentinelPassword", "sentinelUsername", "username"], auth: ["Cert", "ca", "cert", "key", "keyPassword", "tls"], required: ["listName"], requiredUnlessAuth: [], enums: {}}
		"redis-cluster": {keys: ["activationListLength", "address", "addresses", "databaseIndex", "enableTLS", "host", "hosts", "listLength", "listName", "password", "port", "ports", "sentinelMaster", "sentinelPassword", "sentinelUsername", "unsafeSsl", "username"], env: ["address", "addresses", "host", "hosts", "password", "port", "ports", "sentinelMaster", "sentinelPassword", "sentinelUsername", "username"], auth: ["Cert", "ca", "cert", "key", "keyPassword", "tls"], required: ["listName"], requiredUnlessAuth: [], enums: {}}
		"redis-cluster-streams": {keys: ["activationLagCount", "address", "addresses", "consumerGroup", "databaseIndex", "enableTLS", "host", "hosts", "lagCount", "password", "pendingEntriesCount", "port", "ports", "sentinelMaster", "sentinelPassword", "sentinelUsername", "stream", "streamLength", "unsafeSsl", "username"], env: ["address", "addresses", "host", "hosts", "password", "port", "ports", "sentinelMaster", "sentinelPassword", "sentinelUsername", "username"], auth: ["Cert", "ca", "cert", "key", "keyPassword", "tls"], required: ["stream"], requiredUnlessAuth: [], enums: {}}
		"redis-sentinel": {keys: ["activationListLength", "address", "addresses", "databaseIndex", "enableTLS", "host", "hosts", "listLength", "listName", "password", "port", "ports", "sentinelMaster", "sentinelPassword", "sentinelUsername", "unsafeSsl", "username"], env: ["address", "addresses", "host", "hosts", "password", "port", "ports", "sentinelMaster", "sentinelPassword", "sentinelUsername", "username"], auth: ["Cert", "ca", "cert", "key", "keyPassword", "tls"], required: ["listName"], requiredUnlessAuth: [], enums: {}}
		"redis-sentinel-streams": {keys: ["activationLagCount", "address", "addresses", "consumerGroup", "databaseIndex", "enableTLS", "host", "hosts", "lagCount", "password", "pendingEntriesCount", "port", "ports", "sentinelMaster", "sentinelPassword", "sentinelUsername", "stream", "streamLength", "unsafeSsl", "username"], env: ["address", "addresses", "host", "hosts", "password", "port", "ports", "sentinelMaster", "sentinelPassword", "sentinelUsername", "username"], auth: ["Cert", "ca", "cert", "key", "keyPassword", "tls"], required: ["stream"], requiredUnlessAuth: [], enums: {}}
		"redis-streams": {keys: ["activationLagCount", "address", "addresses", "consumerGroup", "databaseIndex", "enableTLS", "host", "hosts", "lagCount", "password", "pendingEntriesCount", "port", "ports", "sentinelMaster", "sentinelPassword", "sentinelUsername", "stream", "streamLength", "unsafeSsl", "username"], env: ["address", "addresses", "host", "hosts", "password", "port", "ports", "sentinelMaster", "sentinelPassword", "sentinelUsername", "username"], auth: ["Cert", "ca", "cert", "key", "keyPassword", "tls"], required: ["stream"], requiredUnlessAuth: [], enums: {}}
		"selenium-grid": {keys: ["activationThreshold", "browserName", "browserVersion", "capabilities", "enableManagedDownloads", "includeOngoingSessions", "nodeMaxSessions", "platformName", "sessionBrowserName", "unsafeSsl", "url"], env: ["accessToken", "authType", "password", "username"], auth: ["accessToken", "authType", "password", "username"], required: [], requiredUnlessAuth: ["url"], enums: {}}
		"solace-direct-messaging": {keys: ["activationAggregatedClientAverageTxByteRateTarget", "activationAggregatedClientAverageTxMsgRateTarget", "activationAggregatedClientTxByteRateTarget", "activationAggregatedClientTxMsgRateTarget", "aggregatedClientAverageTxByteRateTarget", "aggregatedClientAverageTxMsgRateTarget", "aggregatedClientTxByteRateTarget", "aggregatedClientTxMsgRateTarget", "clientNamePattern", "messageVpn", "queuedMessagesFactor", "solaceSempBaseURL", "unsafeSSL"], env: ["password", "username"], auth: ["password", "username"], required: ["clientNamePattern", "messageVpn", "solaceSempBaseURL"], requiredUnlessAuth: [], enums: {}}
		"solace-event-queue": {keys: ["activationMessageCountTarget", "activationMessageReceiveRateTarget", "activationMessageSpoolUsageTarget", "messageCountTarget", "messageReceiveRateTarget", "messageSpoolUsageTarget", "messageVpn", "password", "queueName", "solaceSempBaseURL", "username"], env: ["password", "username"], auth: [], required: ["messageVpn", "queueName", "solaceSempBaseURL"], requiredUnlessAuth: ["password", "username"], enums: {}}
		"solarwinds": {keys: ["activationValue", "aggregation", "filter", "host", "intervalS", "metricName", "targetValue"], env: [], auth: ["apiToken"], required: ["aggregation", "host", "intervalS", "metricName", "targetValue"], requiredUnlessAuth: [], enums: {"aggregation": ["COUNT", "MIN", "MAX", "AVG", "SUM", "LAST"]}}
		"solr": {keys: ["activationTargetQueryValue", "collection", "host", "password", "query", "targetQueryValue", "username"], env: [], auth: [], required: ["collection", "host", "targetQueryValue"], requiredUnlessAuth: ["password", "username"], enums: {}}
		"splunk": {keys: ["activationValue", "host", "savedSearchName", "targetValue", "unsafeSsl", "valueField"], env: [], auth: ["apiToken", "password", "username"], required: ["activationValue", "host", "savedSearchName", "targetValue", "valueField"], requiredUnlessAuth: [], enums: {}}
		"splunk-observability": {keys: ["activationTargetValue", "duration", "query", "queryAggregator", "targetValue"], env: [], auth: ["accessToken", "realm"], required: ["activationTargetValue", "duration", "query", "targetValue"], requiredUnlessAuth: [], enums: {"queryAggregator": ["min", "max", "avg", "sum", "count", "latest"]}}
		"sumologic": {keys: ["activationThreshold", "host", "ignoreNullValues", "logsPollingInterval", "maxRetries", "quantization", "query", "query.*", "queryAggregator", "queryType", "resultField", "resultQueryRowID", "rollup", "threshold", "timerange", "timezone", "unsafeSsl"], env: [], auth: ["accessID", "accessKey"], required: ["host", "queryType", "threshold", "timerange"], requiredUnlessAuth: [], enums: {"queryAggregator": ["Latest", "Avg", "Sum", "Count", "Min", "Max"], "queryType": ["logs", "metrics"], "rollup": ["Avg", "Sum", "Count", "Min", "Max"]}}
		"temporal": {keys: ["activationTargetQueueSize", "enableTLS", "endpoint", "includeRunningWorkflowCount", "minConnectTimeout", "namespace", "queueTypes", "targetQueueSize", "taskQueue", "tlsServerName", "unsafeSsl", "workerDeploymentBuildId", "workerDeploymentName", "workflowTaskQueueForCount"], env: ["apiKey", "endpoint", "namespace", "taskQueue", "workerDeploymentBuildId", "workerDeploymentName", "workflowTaskQueueForCount"], auth: ["apiKey", "ca", "cert", "key", "keyPassword"], required: ["endpoint", "taskQueue"], requiredUnlessAuth: [], enums: {}}
	}
	// --- end keda triggers ---
}
