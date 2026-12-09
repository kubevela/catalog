// The typed AWS, GCP and Azure triggers, generated from KEDA's scaler schema and hack/keda-scalers/vendors/: each
// renders exactly the metadata KEDA reads, numbers and booleans as strings and renamed fields under KEDA's names, and
// refuses what belongs in a TriggerAuthentication.

import "vela/test"

_vas: {
	definition: "keda/v1alpha1/autoscaler"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop"}
}

_sj: {
	definition: "keda/v1alpha1/scaled-job"
	context: {name: "imports", namespace: "shop"}
}

// AWS

"aws-cloudwatch on a metric and its dimensions, the lists joined as KEDA reads them": test.#TraitRender & _vas & {
	parameter: triggers: [{
		name:              "backlog"
		type:              "aws-cloudwatch"
		namespace:         "AWS/SQS"
		metricName:        "ApproximateNumberOfMessagesVisible"
		dimensionName:     ["QueueName", "Env"]
		dimensionValue:    ["orders", "prod"]
		targetMetricValue: 2.5
		awsRegion:         "eu-west-1"
		authentication: name: "aws"
	}]
	expect: outputs: scaledobject: spec: triggers: [{
		name: "backlog"
		type: "aws-cloudwatch"
		authenticationRef: {name: "aws", kind: "TriggerAuthentication"}
		metadata: {
			namespace:            "AWS/SQS"
			metricName:           "ApproximateNumberOfMessagesVisible"
			dimensionName:        "QueueName;Env"
			dimensionValue:       "orders;prod"
			targetMetricValue:    "2.5"
			minMetricValue:       "0"
			ignoreNullValues:     "true"
			metricCollectionTime: "300"
			metricStat:           "Average"
			metricStatPeriod:     "300"
			metricEndTimeOffset:  "0"
			awsRegion:            "eu-west-1"
		} @exact()
	}]
}

"aws-cloudwatch on a Metrics Insights expression, against LocalStack": test.#TraitRender & _vas & {
	parameter: triggers: [{
		name:              "backlog"
		type:              "aws-cloudwatch"
		expression:        "SELECT MAX(ApproximateNumberOfMessagesVisible) FROM \"AWS/SQS\""
		targetMetricValue: 10
		awsRegion:         "us-east-1"
		awsEndpoint:       "http://localstack.aws.svc:4566"
		identityOwner:     "operator"
		ignoreNullValues:  false
		metricStatPeriod:  60
	}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: {
		expression:        "SELECT MAX(ApproximateNumberOfMessagesVisible) FROM \"AWS/SQS\""
		targetMetricValue: "10"
		awsEndpoint:       "http://localstack.aws.svc:4566"
		identityOwner:     "operator"
		ignoreNullValues:  "false"
		metricStatPeriod:  "60"
		namespace?:        _|_
	}}]
}

"refuses aws-cloudwatch with both an expression and a metric": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "backlog", type: "aws-cloudwatch", expression: "SELECT 1", namespace: "AWS/SQS", metricName: "M", dimensionName: ["Q"], dimensionValue: ["o"], targetMetricValue: 1, awsRegion: "eu-west-1"}]
	expect: error: =~"trigger backlog: aws-cloudwatch reads exactly one of expression or metricName"
}

"refuses aws-cloudwatch with a metric but no dimensions": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "backlog", type: "aws-cloudwatch", namespace: "AWS/SQS", metricName: "M", targetMetricValue: 1, awsRegion: "eu-west-1"}]
	expect: error: =~"trigger backlog: aws-cloudwatch reads namespace, metricName, dimensionName and dimensionValue together, or none of them"
}

"refuses aws-cloudwatch dimensions of different lengths": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "backlog", type: "aws-cloudwatch", namespace: "AWS/SQS", metricName: "M", dimensionName: ["Q", "E"], dimensionValue: ["o"], targetMetricValue: 1, awsRegion: "eu-west-1"}]
	expect: error: =~"trigger backlog: aws-cloudwatch needs as many dimensionName as dimensionValue"
}

"refuses aws-cloudwatch without its target": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "backlog", type: "aws-cloudwatch", expression: "SELECT 1", awsRegion: "eu-west-1"}]
	expect: error: =~"trigger backlog: aws-cloudwatch needs targetMetricValue"
}

"refuses an AWS identity owner KEDA doesn't know": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "backlog", type: "aws-cloudwatch", expression: "SELECT 1", targetMetricValue: 1, awsRegion: "eu-west-1", identityOwner: "keda"}]
	expect: error: =~"identityOwner"
}

"aws-dynamodb items a query matches": test.#TraitRender & _vas & {
	parameter: triggers: [{
		name:                      "waiting"
		type:                      "aws-dynamodb"
		tableName:                 "jobs"
		awsRegion:                 "eu-west-1"
		keyConditionExpression:    "#k = :v"
		expressionAttributeNames:  "{\"#k\": \"status\"}"
		expressionAttributeValues: "{\":v\": {\"S\": \"waiting\"}}"
		targetValue:               20
	}]
	expect: outputs: scaledobject: spec: triggers: [{type: "aws-dynamodb", metadata: {
		tableName:                 "jobs"
		awsRegion:                 "eu-west-1"
		keyConditionExpression:    "#k = :v"
		expressionAttributeNames:  "{\"#k\": \"status\"}"
		expressionAttributeValues: "{\":v\": {\"S\": \"waiting\"}}"
		targetValue:               "20"
		activationTargetValue:     "0"
	} @exact()}]
}

"refuses aws-dynamodb without its target, which KEDA defaults to nothing usable": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "waiting", type: "aws-dynamodb", tableName: "jobs", awsRegion: "eu-west-1", keyConditionExpression: "#k = :v", expressionAttributeNames: "{}", expressionAttributeValues: "{}"}]
	expect: error: =~"trigger waiting: aws-dynamodb needs targetValue"
}

"aws-dynamodb-streams shards": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "changes", type: "aws-dynamodb-streams", tableName: "orders", awsRegion: "eu-west-1", shardCount: 4}]
	expect: outputs: scaledobject: spec: triggers: [{type: "aws-dynamodb-streams", metadata: {
		tableName:            "orders"
		awsRegion:            "eu-west-1"
		shardCount:           "4"
		activationShardCount: "0"
	} @exact()}]
}

"aws-kinesis-stream shards, against LocalStack": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "clicks", type: "aws-kinesis-stream", streamName: "clicks", awsRegion: "us-east-1", awsEndpoint: "http://localstack.aws.svc:4566", activationShardCount: 1}]
	expect: outputs: scaledobject: spec: triggers: [{type: "aws-kinesis-stream", metadata: {
		streamName:           "clicks"
		awsRegion:            "us-east-1"
		awsEndpoint:          "http://localstack.aws.svc:4566"
		shardCount:           "2"
		activationShardCount: "1"
	} @exact()}]
}

"refuses aws-kinesis-stream without its region": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "clicks", type: "aws-kinesis-stream", streamName: "clicks"}]
	expect: error: =~"trigger clicks: aws-kinesis-stream needs awsRegion"
}

"refuses an AWS endpoint that isn't a URL": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "clicks", type: "aws-kinesis-stream", streamName: "clicks", awsRegion: "us-east-1", awsEndpoint: "localstack:4566"}]
	expect: error: =~"awsEndpoint"
}

"a ScaledJob drains an SQS queue on LocalStack, with keys through a trigger-auth": test.#ComponentRender & _sj & {
	parameter: {
		image: "ghcr.io/example/imports:1.0"
		triggers: [{
			name:     "imports"
			type:     "aws-sqs-queue"
			queueURL: "https://localstack.aws.svc:4566/000000000000/imports"
			awsRegion: "us-east-1"
			queueLength: 1
			authentication: name: "aws"
		}]
	}
	expect: output: spec: triggers: [{type: "aws-sqs-queue", authenticationRef: name: "aws", metadata: queueLength: "1"}]
}

"a ScaledJob on a Kinesis stream": test.#ComponentRender & _sj & {
	parameter: {
		image: "ghcr.io/example/imports:1.0"
		triggers: [{name: "clicks", type: "aws-kinesis-stream", streamName: "clicks", awsRegion: "us-east-1"}]
	}
	expect: output: spec: triggers: [{type: "aws-kinesis-stream", metadata: {streamName: "clicks", shardCount: "2"}}]
}

// GCP

"gcp-cloudtasks, its project under KEDA's projectID": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "tasks", type: "gcp-cloudtasks", projectId: "shop-prod", queueName: "emails", value: 50, authentication: name: "gcp"}]
	expect: outputs: scaledobject: spec: triggers: [{type: "gcp-cloudtasks", metadata: {
		projectID:       "shop-prod"
		queueName:       "emails"
		value:           "50"
		activationValue: "0"
	} @exact()}]
}

"gcp-spanner on a query, its key from the workload's environment": test.#TraitRender & _vas & {
	parameter: triggers: [{
		name:               "jobs"
		type:               "gcp-spanner"
		projectId:          "shop-prod"
		instanceId:         "main"
		databaseId:         "jobs"
		query:              "SELECT COUNT(*) FROM jobs WHERE state = 'waiting'"
		credentialsFromEnv: "GOOGLE_CREDENTIALS_JSON"
	}]
	expect: outputs: scaledobject: spec: triggers: [{type: "gcp-spanner", metadata: {
		projectId:          "shop-prod"
		instanceId:         "main"
		databaseId:         "jobs"
		query:              "SELECT COUNT(*) FROM jobs WHERE state = 'waiting'"
		targetValue:        "5"
		activationValue:    "0"
		credentialsFromEnv: "GOOGLE_CREDENTIALS_JSON"
	} @exact()}]
}

"refuses a GCP service account key written into the trigger": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "jobs", type: "gcp-spanner", projectId: "p", instanceId: "i", databaseId: "d", query: "SELECT 1", credentials: "{\"type\": \"service_account\"}"}]
	expect: error: =~"trigger jobs: credentials is a secret: put it in a Secret and name a TriggerAuthentication reading it in authentication, or read it from the workload's environment with credentialsFromEnv"
}

"gcp-stackdriver on a filter": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "bytes", type: "gcp-stackdriver", projectId: "shop-prod", filter: "metric.type=\"storage.googleapis.com/network/received_bytes_count\"", targetValue: 1000, valueIfNull: 0, alignmentPeriodSeconds: 60}]
	expect: outputs: scaledobject: spec: triggers: [{type: "gcp-stackdriver", metadata: {
		projectId:              "shop-prod"
		filter:                 "metric.type=\"storage.googleapis.com/network/received_bytes_count\""
		targetValue:            "1000"
		activationTargetValue:  "0"
		valueIfNull:            "0"
		alignmentPeriodSeconds: "60"
	} @exact()}]
}

"refuses a Stackdriver alignment period under a minute": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "bytes", type: "gcp-stackdriver", projectId: "p", filter: "f", alignmentPeriodSeconds: 30}]
	expect: error: =~"alignmentPeriodSeconds"
}

"gcp-storage objects under a prefix": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "uploads", type: "gcp-storage", bucketName: "uploads", blobPrefix: "incoming/", targetObjectCount: 10}]
	expect: outputs: scaledobject: spec: triggers: [{type: "gcp-storage", metadata: {
		bucketName:                  "uploads"
		blobPrefix:                  "incoming/"
		targetObjectCount:           "10"
		activationTargetObjectCount: "0"
		maxBucketItemsToScan:        "1000"
	} @exact()}]
}

"refuses gcp-storage without its bucket": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "uploads", type: "gcp-storage"}]
	expect: error: =~"trigger uploads: gcp-storage needs bucketName"
}

// Azure

"azure-app-insights, with the client ID under KEDA's activeDirectoryClientId": test.#TraitRender & _vas & {
	parameter: triggers: [{
		name:                      "requests"
		type:                      "azure-app-insights"
		metricId:                  "requests/count"
		metricAggregationType:     "avg"
		metricAggregationTimespan: "0:5"
		targetValue:               100
		applicationInsightsId:     "a1b2c3"
		tenantId:                  "00000000-0000-0000-0000-000000000000"
		clientId:                  "11111111-1111-1111-1111-111111111111"
		authentication: name: "azure"
	}]
	expect: outputs: scaledobject: spec: triggers: [{type: "azure-app-insights", metadata: {
		metricId:                  "requests/count"
		metricAggregationType:     "avg"
		metricAggregationTimespan: "0:5"
		targetValue:               "100"
		activationTargetValue:     "0"
		applicationInsightsId:     "a1b2c3"
		tenantId:                  "00000000-0000-0000-0000-000000000000"
		activeDirectoryClientId:   "11111111-1111-1111-1111-111111111111"
		ignoreNullValues:          "false"
	} @exact()}]
}

"azure-app-insights reads its IDs through authentication when the trigger leaves them out": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "requests", type: "azure-app-insights", metricId: "requests/count", metricAggregationType: "avg", metricAggregationTimespan: "0:5", targetValue: 100, authentication: name: "azure"}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: {applicationInsightsId?: _|_, tenantId?: _|_}}]
}

"refuses azure-app-insights with no application ID anywhere": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "requests", type: "azure-app-insights", metricId: "requests/count", metricAggregationType: "avg", metricAggregationTimespan: "0:5", targetValue: 100, tenantId: "t"}]
	expect: error: =~"trigger requests: azure-app-insights needs applicationInsightsId, in the trigger, as applicationInsightsIdFromEnv or through authentication"
}

"azure-app-insights takes its application ID from the workload's environment": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "requests", type: "azure-app-insights", metricId: "requests/count", metricAggregationType: "avg", metricAggregationTimespan: "0:5", targetValue: 100, applicationInsightsIdFromEnv: "APPINSIGHTS_ID", tenantIdFromEnv: "AZURE_TENANT_ID"}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: {applicationInsightsIdFromEnv: "APPINSIGHTS_ID", tenantIdFromEnv: "AZURE_TENANT_ID"}}]
}

"refuses an Application Insights timespan that isn't hours:minutes": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "requests", type: "azure-app-insights", metricId: "requests/count", metricAggregationType: "avg", metricAggregationTimespan: "5m", targetValue: 100, authentication: name: "azure"}]
	expect: error: =~"metricAggregationTimespan"
}

"refuses the service principal's password in azure-app-insights, which KEDA reads only from a TriggerAuthentication": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "requests", type: "azure-app-insights", metricId: "requests/count", metricAggregationType: "avg", metricAggregationTimespan: "0:5", targetValue: 100, authentication: name: "azure", activeDirectoryClientPassword: "s3cret"}]
	expect: error: =~"trigger requests: azure-app-insights reads activeDirectoryClientPassword only from a TriggerAuthentication: put it in a Secret and name the TriggerAuthentication in authentication"
}

"azure-blob blobs in a container on Azurite": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "uploads", type: "azure-blob", blobContainerName: "uploads", blobCount: 3, recursive: true, authentication: name: "azurite"}]
	expect: outputs: scaledobject: spec: triggers: [{type: "azure-blob", metadata: {
		blobContainerName:   "uploads"
		blobCount:           "3"
		activationBlobCount: "0"
		blobDelimiter:       "/"
		recursive:           "true"
	} @exact()}]
}

"refuses an Azure Storage connection string written into the trigger": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "uploads", type: "azure-blob", blobContainerName: "uploads", connection: "DefaultEndpointsProtocol=https;AccountName=shop;AccountKey=abc"}]
	expect: error: =~"trigger uploads: connection is a secret: put it in a Secret and name a TriggerAuthentication reading it in authentication, or read it from the workload's environment with connectionFromEnv"
}

"azure-blob reads the connection string from the workload's environment": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "uploads", type: "azure-blob", blobContainerName: "uploads", connectionFromEnv: "STORAGE_CONNECTION"}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: connectionFromEnv: "STORAGE_CONNECTION"}]
}

"azure-cosmosdb change feed lag": test.#TraitRender & _vas & {
	parameter: triggers: [{
		name:             "orders"
		type:             "azure-cosmosdb"
		databaseId:       "shop"
		containerId:      "orders"
		leaseDatabaseId:  "shop"
		leaseContainerId: "leases"
		processorName:    "order-processor"
		authentication: name: "cosmos"
	}]
	expect: outputs: scaledobject: spec: triggers: [{type: "azure-cosmosdb", metadata: {
		databaseId:                       "shop"
		containerId:                      "orders"
		leaseDatabaseId:                  "shop"
		leaseContainerId:                 "leases"
		processorName:                    "order-processor"
		changeFeedLagThreshold:           "100"
		activationChangeFeedLagThreshold: "0"
	} @exact()}]
}

"refuses a Cosmos DB key written into the trigger": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "orders", type: "azure-cosmosdb", databaseId: "d", containerId: "c", leaseDatabaseId: "d", leaseContainerId: "l", processorName: "p", cosmosDBKey: "k"}]
	expect: error: =~"trigger orders: azure-cosmosdb reads cosmosDBKey only from a TriggerAuthentication"
}

"refuses the lease account's connection string written into the trigger": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "orders", type: "azure-cosmosdb", databaseId: "d", containerId: "c", leaseDatabaseId: "d", leaseContainerId: "l", processorName: "p", leaseConnection: "AccountEndpoint=x"}]
	expect: error: =~"trigger orders: leaseConnection is a secret"
}

"azure-data-explorer on a Kusto query": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "backlog", type: "azure-data-explorer", endpoint: "https://shop.westeurope.kusto.windows.net", databaseName: "ops", query: "Jobs | where State == 'waiting' | count", threshold: 10, authentication: name: "azure"}]
	expect: outputs: scaledobject: spec: triggers: [{type: "azure-data-explorer", metadata: {
		endpoint:            "https://shop.westeurope.kusto.windows.net"
		databaseName:        "ops"
		query:               "Jobs | where State == 'waiting' | count"
		threshold:           "10"
		activationThreshold: "0"
	} @exact()}]
}

"refuses a client secret in azure-data-explorer": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "backlog", type: "azure-data-explorer", endpoint: "https://x.kusto.windows.net", databaseName: "ops", query: "q", threshold: 1, clientSecret: "s"}]
	expect: error: =~"trigger backlog: azure-data-explorer reads clientSecret only from a TriggerAuthentication"
}

"azure-eventhub with workload identity": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "events", type: "azure-eventhub", eventHubNamespace: "shop-events", eventHubName: "orders", storageAccountName: "shopcheckpoints", blobContainer: "checkpoints", checkpointStrategy: "blobMetadata", authentication: name: "azure"}]
	expect: outputs: scaledobject: spec: triggers: [{type: "azure-eventhub", metadata: {
		eventHubNamespace:                   "shop-events"
		eventHubName:                        "orders"
		consumerGroup:                       "$Default"
		unprocessedEventThreshold:           "64"
		activationUnprocessedEventThreshold: "0"
		storageAccountName:                  "shopcheckpoints"
		blobContainer:                       "checkpoints"
		checkpointStrategy:                  "blobMetadata"
		stalePartitionInfoThreshold:         "10000"
	} @exact()}]
}

"refuses an Event Hubs storage connection string in the trigger": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "events", type: "azure-eventhub", storageConnection: "AccountName=x"}]
	expect: error: =~"trigger events: azure-eventhub reads storageConnection only from a TriggerAuthentication: put it in a Secret and name the TriggerAuthentication in authentication, or read it from the workload's environment with storageConnectionFromEnv"
}

"azure-log-analytics on a workspace query": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "errors", type: "azure-log-analytics", workspaceId: "w-1", query: "AppErrors | count", threshold: 5, timeout: "30s", authentication: name: "azure"}]
	expect: outputs: scaledobject: spec: triggers: [{type: "azure-log-analytics", metadata: {
		workspaceId:         "w-1"
		query:               "AppErrors | count"
		threshold:           "5"
		activationThreshold: "0"
		cloud:               "azurePublicCloud"
		unsafeSsl:           "false"
		timeout:             "30s"
	} @exact()}]
}

"refuses a Log Analytics client secret written into the trigger, though KEDA would read it": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "errors", type: "azure-log-analytics", workspaceId: "w", query: "q", threshold: 1, clientSecret: "s"}]
	expect: error: =~"trigger errors: clientSecret is a secret"
}

"azure-monitor on a resource's metric, the client ID under KEDA's name": test.#TraitRender & _vas & {
	parameter: triggers: [{
		name:                  "ready"
		type:                  "azure-monitor"
		resourceURI:           "Microsoft.ContainerService/managedClusters/shop"
		subscriptionId:        "sub"
		resourceGroupName:     "shop-rg"
		tenantId:              "tenant"
		metricName:            "kube_pod_status_ready"
		metricAggregationType: "Average"
		targetValue:           5
		clientId:              "client"
		authentication: name: "azure"
	}]
	expect: outputs: scaledobject: spec: triggers: [{type: "azure-monitor", metadata: {
		resourceURI:             "Microsoft.ContainerService/managedClusters/shop"
		subscriptionId:          "sub"
		resourceGroupName:       "shop-rg"
		tenantId:                "tenant"
		metricName:              "kube_pod_status_ready"
		metricAggregationType:   "Average"
		targetValue:             "5"
		activationTargetValue:   "0"
		activeDirectoryClientId: "client"
	} @exact()}]
}

"refuses azure-monitor without its subscription": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "ready", type: "azure-monitor", resourceURI: "r", resourceGroupName: "g", tenantId: "t", metricName: "m", metricAggregationType: "Average", targetValue: 1}]
	expect: error: =~"trigger ready: azure-monitor needs subscriptionId"
}

"azure-pipelines jobs queued for a pool, by ID under KEDA's poolID": test.#ComponentRender & _sj & {
	parameter: {
		image: "ghcr.io/example/azp-agent:1.0"
		triggers: [{name: "agents", type: "azure-pipelines", organizationURL: "https://dev.azure.com/shop", poolId: 12, authentication: name: "azure-devops"}]
	}
	expect: output: spec: triggers: [{type: "azure-pipelines", metadata: {
		organizationURL:                      "https://dev.azure.com/shop"
		poolID:                               "12"
		targetPipelinesQueueLength:           "1"
		activationTargetPipelinesQueueLength: "0"
		jobsToFetch:                          "250"
		fetchUnfinishedJobsOnly:              "false"
		scaleOnInFlight:                      "true"
		requireAllDemands:                    "false"
		requireAllDemandsAndIgnoreOthers:     "false"
		caseInsensitiveDemandsProcessing:     "false"
	} @exact()}]
}

"refuses azure-pipelines naming a pool both ways": test.#ComponentRender & _sj & {
	parameter: {
		image: "ghcr.io/example/azp-agent:1.0"
		triggers: [{name: "agents", type: "azure-pipelines", organizationURL: "https://dev.azure.com/shop", poolId: 12, poolName: "linux", authentication: name: "azure-devops"}]
	}
	expect: error: =~"trigger agents: azure-pipelines reads exactly one of poolName or poolId"
}

"refuses a Pipelines token written into the trigger": test.#ComponentRender & _sj & {
	parameter: {
		image: "ghcr.io/example/azp-agent:1.0"
		triggers: [{name: "agents", type: "azure-pipelines", organizationURL: "https://dev.azure.com/shop", poolName: "linux", personalAccessToken: "pat"}]
	}
	expect: error: =~"trigger agents: azure-pipelines reads personalAccessToken only from a TriggerAuthentication"
}

"refuses azure-pipelines with no organization anywhere": test.#ComponentRender & _sj & {
	parameter: {
		image: "ghcr.io/example/azp-agent:1.0"
		triggers: [{name: "agents", type: "azure-pipelines", poolName: "linux"}]
	}
	expect: error: =~"trigger agents: azure-pipelines needs organizationURL, in the trigger, as organizationURLFromEnv or through authentication"
}

"azure-queue messages visible now, on Azurite": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "jobs", type: "azure-queue", queueName: "jobs", queueLength: 2, queueLengthStrategy: "visibleonly", authentication: name: "azurite"}]
	expect: outputs: scaledobject: spec: triggers: [{type: "azure-queue", metadata: {
		queueName:             "jobs"
		queueLength:           "2"
		activationQueueLength: "0"
		queueLengthStrategy:   "visibleonly"
	} @exact()}]
}

"refuses an Azure Queue length strategy KEDA doesn't know": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "jobs", type: "azure-queue", queueName: "jobs", queueLengthStrategy: "visible"}]
	expect: error: =~"queueLengthStrategy"
}

"azure-queue with workload identity names the account": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "jobs", type: "azure-queue", queueName: "jobs", accountName: "shopqueues", authentication: name: "azure"}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: accountName: "shopqueues"}]
}

"a vendor trigger beside cpu, in one ScaledObject": test.#TraitRender & _vas & {
	parameter: triggers: [
		{name: "cpu", type: "cpu", value: 70},
		{name: "clicks", type: "aws-kinesis-stream", streamName: "clicks", awsRegion: "us-east-1"},
	]
	expect: outputs: scaledobject: spec: triggers: [{type: "cpu"}, {type: "aws-kinesis-stream"}]
}

"aws-sqs-queue against LocalStack, through awsEndpoint": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "imports", type: "aws-sqs-queue", queueURL: "https://sqs.us-east-1.amazonaws.com/000000000000/imports", awsRegion: "us-east-1", awsEndpoint: "http://localstack.aws.svc:4566"}]
	expect: outputs: scaledobject: spec: triggers: [{metadata: awsEndpoint: "http://localstack.aws.svc:4566"}]
}

"refuses an SQS endpoint that isn't a URL": test.#TraitRender & _vas & {
	parameter: triggers: [{name: "imports", type: "aws-sqs-queue", queueURL: "https://sqs.us-east-1.amazonaws.com/000000000000/imports", awsRegion: "us-east-1", awsEndpoint: "localstack:4566"}]
	expect: error: =~"awsEndpoint"
}
