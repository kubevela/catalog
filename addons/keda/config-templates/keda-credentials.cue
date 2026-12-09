metadata: {
	name:        "keda-credentials"
	alias:       "KEDA Scaler Credentials"
	description: "Credentials a KEDA scaler reads, as a Secret keyed by the names KEDA gives them, for the keda trigger-auth component to name. Create it in the namespace of the workloads that scale on it, or in KEDA's namespace for a cluster-wide trigger-auth"
	sensitive:   true
	scope:       "project"
}

template: {
	// Each type's keys are the parameter names KEDA reads from a TriggerAuthentication; trigger-auth reads the same table.
	_keys: {
		basic: ["username", "password"]
		bearer: ["bearerToken"]
		"api-key": ["apiKey"]
		tls: ["cert", "key", "ca", "keyPassword"]
		rabbitmq: ["host"]
		kafka: ["username", "password"]
		postgresql: ["connection"]
		redis: ["username", "password"]
		"azure-servicebus": ["connection"]
		"aws-access-key": ["awsAccessKeyID", "awsSecretAccessKey"]
		"gcp-service-account": ["GoogleApplicationCredentials"]
		datadog: ["apiKey", "appKey", "datadogSite"]
		github: ["personalAccessToken"]
		"azure-storage": ["connection"]
		"azure-eventhub": ["connection", "storageConnection"]
		"azure-cosmosdb": ["connection", "leaseConnection"]
		"azure-service-principal": ["tenantId", "clientId", "clientSecret"]
		"azure-pipelines": ["personalAccessToken"]
	}

	output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      context.name
			namespace: context.namespace
			labels: "keda.oam.dev/credentials-type": parameter.type
		}
		type: "Opaque"
		stringData: {
			if parameter.type == "other" {parameter.values}
			for k in *_keys[parameter.type] | [] if parameter[k] != _|_ {(k): parameter[k]}
			if parameter.type == "azure-cosmosdb" if parameter.leaseConnection == _|_ {leaseConnection: parameter.connection}
		}
	}

	parameter: {
		// +usage=What the credentials are: basic (a user and password), bearer (a token), api-key, tls (a client certificate), rabbitmq (the broker's URL with its user and password), kafka (a SASL user), postgresql or azure-servicebus (a connection string), redis, aws-access-key, gcp-service-account, datadog, github, an Azure storage account, Event Hubs, Cosmos DB, service principal or Pipelines token, or other for any scaler's keys by hand
		// +ui:label=Type
		// +ui:optionLabel=basic:Basic
		// +ui:optionLabel=bearer:Bearer Token
		// +ui:optionLabel=api-key:API Key
		// +ui:optionLabel=tls:TLS Client Certificate
		// +ui:optionLabel=rabbitmq:RabbitMQ
		// +ui:optionLabel=kafka:Kafka SASL
		// +ui:optionLabel=postgresql:PostgreSQL
		// +ui:optionLabel=redis:Redis
		// +ui:optionLabel=azure-servicebus:Azure Service Bus
		// +ui:optionLabel=aws-access-key:AWS Access Key
		// +ui:optionLabel=gcp-service-account:GCP Service Account
		// +ui:optionLabel=datadog:Datadog
		// +ui:optionLabel=github:GitHub
		// +ui:optionLabel=azure-storage:Azure Storage Account
		// +ui:optionLabel=azure-eventhub:Azure Event Hubs
		// +ui:optionLabel=azure-cosmosdb:Azure Cosmos DB
		// +ui:optionLabel=azure-service-principal:Azure Service Principal
		// +ui:optionLabel=azure-pipelines:Azure Pipelines
		// +ui:optionLabel=other:Other
		type: *"basic" | "bearer" | "api-key" | "tls" | "rabbitmq" | "kafka" | "postgresql" | "redis" | "azure-servicebus" | "aws-access-key" | "gcp-service-account" | "datadog" | "github" | "azure-storage" | "azure-eventhub" | "azure-cosmosdb" | "azure-service-principal" | "azure-pipelines" | "other"

		if type == "basic" || type == "kafka" {
			// +usage=User name
			// +ui:label=Username
			username: =~"."
			// +usage=Password
			// +ui:label=Password
			// +ui:type=Password
			password: =~"."
		}
		if type == "redis" {
			// +usage=User name, for Redis ACLs. Leave empty for the default user
			// +ui:label=Username
			username?: string
			// +usage=Password
			// +ui:label=Password
			// +ui:type=Password
			password: =~"."
		}
		if type == "bearer" {
			// +usage=The token, without Bearer in front
			// +ui:label=Bearer Token
			// +ui:type=Password
			bearerToken: =~"."
		}
		if type == "api-key" {
			// +usage=The API key
			// +ui:label=API Key
			// +ui:type=Password
			apiKey: =~"."
		}
		if type == "tls" {
			// +usage=Client certificate, PEM
			// +ui:label=Certificate
			// +ui:type=TextArea
			cert: =~"BEGIN CERTIFICATE"
			// +usage=Its private key, PEM
			// +ui:label=Key
			// +ui:type=TextArea
			key: =~"PRIVATE KEY"
			// +usage=CA certificate to check the server with, PEM
			// +ui:label=CA
			// +ui:type=TextArea
			ca?: =~"BEGIN CERTIFICATE"
			// +usage=The key's password, when it's encrypted
			// +ui:label=Key Password
			// +ui:type=Password
			keyPassword?: string
		}
		if type == "rabbitmq" {
			// +usage=The broker's URL with its user and password, such as amqp://shop:PASSWORD@rabbitmq.queues.svc:5672/
			// +ui:label=Host
			// +ui:type=Password
			host: =~"^(amqps?|https?)://[^@]+@"
		}
		if type == "postgresql" || type == "azure-servicebus" {
			// +usage=The connection string, such as postgresql://shop:PASSWORD@postgres.db.svc:5432/shop?sslmode=require
			// +ui:label=Connection
			// +ui:type=Password
			connection: =~"."
		}
		if type == "aws-access-key" {
			// +usage=Access key ID. Prefer pod identity (trigger-auth's podIdentity) where the cluster has it
			// +ui:label=Access Key ID
			awsAccessKeyID: =~"^[A-Z0-9]{16,}$"
			// +usage=Secret access key
			// +ui:label=Secret Access Key
			// +ui:type=Password
			awsSecretAccessKey: =~"."
		}
		if type == "gcp-service-account" {
			// +usage=The service account's JSON key. Prefer pod identity (trigger-auth's podIdentity) where the cluster has it
			// +ui:label=Credentials JSON
			// +ui:type=TextArea
			GoogleApplicationCredentials: =~"\"type\""
		}
		if type == "datadog" {
			// +usage=Datadog API key
			// +ui:label=API Key
			// +ui:type=Password
			apiKey: =~"."
			// +usage=Datadog application key
			// +ui:label=App Key
			// +ui:type=Password
			appKey: =~"."
			// +usage=Your Datadog site, such as datadoghq.eu. Default: datadoghq.com
			// +ui:label=Site
			datadogSite?: string
		}
		if type == "azure-storage" {
			// +usage=The storage account's connection string, for azure-blob and azure-queue triggers. Prefer workload identity (trigger-auth's podIdentity, with the trigger's accountName) where the cluster has it
			// +ui:label=Connection String
			// +ui:type=Password
			connection: =~"AccountName=|UseDevelopmentStorage=true"
		}
		if type == "azure-eventhub" {
			// +usage=The Event Hubs connection string, for the namespace or the event hub
			// +ui:label=Event Hubs Connection String
			// +ui:type=Password
			connection: =~"Endpoint=sb://"
			// +usage=The connection string of the storage account holding the checkpoints
			// +ui:label=Storage Connection String
			// +ui:type=Password
			storageConnection: =~"AccountName=|UseDevelopmentStorage=true"
		}
		if type == "azure-cosmosdb" {
			// +usage=The connection string of the account holding the monitored container
			// +ui:label=Connection String
			// +ui:type=Password
			connection: =~"AccountEndpoint="
			// +usage=The connection string of the account holding the lease container. Default: the connection string above
			// +ui:label=Lease Connection String
			// +ui:type=Password
			leaseConnection?: =~"AccountEndpoint="
		}
		if type == "azure-service-principal" {
			// +usage=The Microsoft Entra tenant ID, for azure-app-insights, azure-cosmosdb, azure-data-explorer, azure-log-analytics and azure-monitor triggers. Prefer workload identity (trigger-auth's podIdentity) where the cluster has it
			// +ui:label=Tenant ID
			tenantId: =~"^[0-9a-fA-F-]{36}$"
			// +usage=The service principal's client (application) ID
			// +ui:label=Client ID
			clientId: =~"^[0-9a-fA-F-]{36}$"
			// +usage=The client secret
			// +ui:label=Client Secret
			// +ui:type=Password
			clientSecret: =~"."
		}
		if type == "azure-pipelines" {
			// +usage=A personal access token that can read the organization's agent pools
			// +ui:label=Personal Access Token
			// +ui:type=Password
			personalAccessToken: =~"."
		}
		if type == "github" {
			// +usage=A personal access token, or a fine-grained token, that can read the repositories' workflow runs
			// +ui:label=Token
			// +ui:type=Password
			personalAccessToken: =~"."
		}
		if type == "other" {
			// +usage=Each key KEDA reads, by the name KEDA's scaler page gives it in the TriggerAuthentication section, and its value
			// +ui:label=Values
			values: [string]: string
		}
	}
}
