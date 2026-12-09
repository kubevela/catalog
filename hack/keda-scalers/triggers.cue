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
	//keda:vendor-option-labels
	// +ui:optionLabel=other:Other KEDA Scaler
	type: "cpu" | "memory" | "prometheus" | "kafka" | "rabbitmq" | "aws-sqs-queue" | "redis" | "redis-streams" | "gcp-pubsub" | "azure-servicebus" | "nats-jetstream" | "metrics-api" | "kubernetes-workload" | "datadog" | "cron" | "other"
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
	//keda:vendor-fields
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
