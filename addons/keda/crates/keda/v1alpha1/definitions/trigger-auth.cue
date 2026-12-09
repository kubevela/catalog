"trigger-auth": {
	type:        "component"
	alias:       "KEDA Trigger Authentication"
	description: "Credentials for KEDA's scalers, as a TriggerAuthentication (or, with scope cluster, a ClusterTriggerAuthentication): from a keda-credentials Config's Secret, other Secrets or ConfigMaps, the workload's environment, a cloud pod identity, HashiCorp Vault, a bound service account token or the Datadog Cluster Agent. Triggers name it in authentication."
	attributes: {
		workload: type: "autodetects.core.oam.dev"
		status: {
			customStatus: #"""
				_s: *context.output.status | {}
				_used: [for k in ["scaledobjects", "scaledjobs"] if _s[k] != _|_ if _s[k] != "" {_s[k]}]
				message: [
					if len(_used) == 2 {"Used by \(_used[0]), \(_used[1])"},
					if len(_used) == 1 {"Used by \(_used[0])"},
					"Not used by any ScaledObject or ScaledJob yet",
				][0]
				"""#
			details: #"""
				kind: context.output.kind
				if context.output.status.scaledobjects != _|_ {scaledObjects: context.output.status.scaledobjects}
				if context.output.status.scaledjobs != _|_ {scaledJobs: context.output.status.scaledjobs}
				"""#
		}
	}
}

template: {
	// The keys a keda-credentials Config of each type writes, by the parameter names KEDA reads; the config template
	// holds the same table.
	_keys: {
		basic: ["username", "password"]
		bearer: ["bearerToken"]
		"api-key": ["apiKey"]
		tls: ["cert", "key"]
		rabbitmq: ["host"]
		kafka: ["username", "password"]
		postgresql: ["connection"]
		redis: ["password"]
		"azure-servicebus": ["connection"]
		"aws-access-key": ["awsAccessKeyID", "awsSecretAccessKey"]
		"gcp-service-account": ["GoogleApplicationCredentials"]
		datadog: ["apiKey", "appKey"]
		github: ["personalAccessToken"]
		"azure-storage": ["connection"]
		"azure-eventhub": ["connection", "storageConnection"]
		"azure-cosmosdb": ["connection", "leaseConnection"]
		"azure-service-principal": ["tenantId", "clientId", "clientSecret"]
		"azure-pipelines": ["personalAccessToken"]
	}
	// Further names a type's keys are read as, where KEDA's scalers differ: azure-app-insights and azure-monitor read
	// a service principal as activeDirectoryClientId and activeDirectoryClientPassword.
	_as: "azure-service-principal": {activeDirectoryClientId: "clientId", activeDirectoryClientPassword: "clientSecret"}
	_c: *parameter.credentials | {}
	_read: [
		if parameter.credentials != _|_ if _c.type != "other" for k in _keys[_c.type] {k},
		if parameter.credentials != _|_ for k in *_c.alsoRead | [] {k},
	]
	_readAs: [if parameter.credentials != _|_ if _as[_c.type] != _|_ for p, k in _as[_c.type] {{parameter: p, key: k}}]
	_dd: *parameter.datadogClusterAgent | {}
	// The Cluster Agent connection's settings, which KEDA reads only from a TriggerAuthentication and so from a
	// ConfigMap; none is secret.
	_ddSettings: {
		authModes:                 "bearer"
		datadogNamespace:          _dd.namespace
		datadogMetricsService:     _dd.service
		datadogMetricsServicePort: "\(_dd.port)"
		unsafeSsl:                 "\(_dd.unsafeSsl)"
	}
	// Each pod identity field and the provider it is for.
	_forProvider: {roleArn: "aws", identityOwner: "aws", identityId: "azure-workload", identityTenantId: "azure-workload"}
	_sources: [for k in ["credentials", "secrets", "configMaps", "env", "podIdentity", "vault", "boundServiceAccountTokens", "datadogClusterAgent"] if parameter[k] != _|_ {k}]

	errs: [
		if len(_sources) == 0 {"trigger-auth needs credentials, secrets, configMaps, env, podIdentity, vault, boundServiceAccountTokens or datadogClusterAgent"},
		if parameter.credentials != _|_ if len(_read) == 0 {"credentials of type other need alsoRead: the keys the Secret holds, by the names KEDA reads"},
		if parameter.scope == "cluster" if parameter.env != _|_ {"env reads the scaled workload's environment, which a cluster-wide trigger-auth has no one workload for"},
		if parameter.podIdentity != _|_ for f, p in _forProvider if parameter.podIdentity[f] != _|_ if parameter.podIdentity.provider != p {
			"podIdentity.\(f) is for provider \(p), not \(parameter.podIdentity.provider)"
		},
	]

	output: {
		apiVersion: "keda.sh/v1alpha1"
		kind: [if parameter.scope == "cluster" {"ClusterTriggerAuthentication"}, "TriggerAuthentication"][0]
		metadata: {
			name: context.name
			if parameter.scope == "namespace" {namespace: context.namespace}
		}
		spec: {
			if parameter.credentials != _|_ || parameter.secrets != _|_ {
				secretTargetRef: [
					for k in _read {parameter: k, name: _c.secret, key: k},
					for a in _readAs {parameter: a.parameter, name: _c.secret, key: a.key},
					for s in *parameter.secrets | [] {parameter: s.parameter, name: s.name, key: s.key},
				]
			}
			if parameter.configMaps != _|_ || parameter.datadogClusterAgent != _|_ {
				configMapTargetRef: [
					for c in *parameter.configMaps | [] {parameter: c.parameter, name: c.name, key: c.key},
					if parameter.datadogClusterAgent != _|_ for k, _ in _ddSettings {parameter: k, name: "\(context.name)-datadog-cluster-agent", key: k},
				]
			}
			if parameter.env != _|_ {
				env: [for e in parameter.env {
					parameter: e.parameter
					name:      e.name
					if e.containerName != _|_ {containerName: e.containerName}
				}]
			}
			if parameter.podIdentity != _|_ {
				podIdentity: {
					provider: parameter.podIdentity.provider
					if parameter.podIdentity.roleArn != _|_ {roleArn: parameter.podIdentity.roleArn}
					if parameter.podIdentity.identityOwner != _|_ {identityOwner: parameter.podIdentity.identityOwner}
					if parameter.podIdentity.identityId != _|_ {identityId: parameter.podIdentity.identityId}
					if parameter.podIdentity.identityTenantId != _|_ {identityTenantId: parameter.podIdentity.identityTenantId}
				}
			}
			if parameter.vault != _|_ {
				hashiCorpVault: {
					address:        parameter.vault.address
					authentication: "kubernetes"
					role:           parameter.vault.role
					mount:          parameter.vault.mount
					if parameter.vault.namespace != _|_ {namespace: parameter.vault.namespace}
					if parameter.vault.serviceAccountName != _|_ {credential: serviceAccountName: parameter.vault.serviceAccountName}
					secrets: [for s in parameter.vault.secrets {
						parameter: s.parameter
						path:      s.path
						key:       s.key
						type:      s.type
					}]
				}
			}
			if parameter.boundServiceAccountTokens != _|_ || parameter.datadogClusterAgent != _|_ {
				boundServiceAccountToken: [
					for b in *parameter.boundServiceAccountTokens | [] {parameter: b.parameter, serviceAccountName: b.serviceAccountName},
					if parameter.datadogClusterAgent != _|_ {parameter: "bearerToken", serviceAccountName: _dd.serviceAccountName},
				]
			}
		}
	}

	if parameter.datadogClusterAgent != _|_ {
		outputs: "datadog-cluster-agent": {
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {name: "\(context.name)-datadog-cluster-agent", namespace: context.namespace}
			data: _ddSettings
		}
	}

	#SecretRef: {
		// +usage=The name KEDA reads it as, from the scaler's TriggerAuthentication section, such as password or bearerToken
		// +ui:label=Parameter
		parameter: =~"."
		// +usage=The Secret's name
		// +ui:label=Secret
		// +ui:type=SecretSelect
		name: =~"."
		// +usage=The key holding the value
		// +ui:label=Key
		// +ui:type=SecretKeySelect
		key: =~"."
	}

	#ConfigMapRef: {
		// +usage=The name KEDA reads it as, from the scaler's TriggerAuthentication section, such as host or vhostName
		// +ui:label=Parameter
		parameter: =~"."
		// +usage=The ConfigMap's name
		// +ui:label=ConfigMap
		name: =~"."
		// +usage=The key holding the value
		// +ui:label=Key
		key: =~"."
	}

	parameter: {
		// +usage=namespace makes a TriggerAuthentication, for triggers in its namespace; cluster a ClusterTriggerAuthentication, for triggers anywhere, reading Secrets from KEDA's own namespace
		// +ui:label=Scope
		scope: *"namespace" | "cluster"
		// +usage=A keda-credentials Config: the Secret it wrote, read by the keys its type has
		// +ui:label=Credentials
		credentials?: {
			// +usage=The keda-credentials Config's name, which is the name of its Secret
			// +ui:label=Config
			// +ui:optionsFrom=configs:keda-credentials
			secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=The Config's type, which says the keys its Secret holds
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
			type: "basic" | "bearer" | "api-key" | "tls" | "rabbitmq" | "kafka" | "postgresql" | "redis" | "azure-servicebus" | "aws-access-key" | "gcp-service-account" | "datadog" | "github" | "azure-storage" | "azure-eventhub" | "azure-cosmosdb" | "azure-service-principal" | "azure-pipelines" | "other"
			// +usage=Keys to read beyond those the type always has: ca or keyPassword for tls, username for redis, datadogSite for datadog, or every key for other
			// +ui:label=Also Read
			alsoRead?: [...string]
		}
		// +usage=Values from Secrets of your own, key by key
		// +ui:advanced
		// +ui:label=Secrets
		// +ui:itemLabel=parameter
		secrets?: [...#SecretRef]
		// +usage=Values from ConfigMaps, key by key, for settings that aren't secret
		// +ui:advanced
		// +ui:label=Config Maps
		// +ui:itemLabel=parameter
		configMaps?: [...#ConfigMapRef]
		// +usage=Values from the scaled workload's environment variables
		// +ui:advanced
		// +ui:label=Env
		// +ui:itemLabel=parameter
		env?: [...{
			// +usage=The name KEDA reads it as
			// +ui:label=Parameter
			parameter: =~"."
			// +usage=The environment variable
			// +ui:label=Name
			name: =~"."
			// +usage=The container to read it from. Default: the first
			// +ui:label=Container
			containerName?: string
		}]
		// +usage=A cloud identity the scaler signs in with, rather than keys: AWS (IRSA or EKS Pod Identity), Azure Workload Identity or GCP Workload Identity. KEDA's operator needs it too: set the keda addon's podIdentity
		// +ui:label=Pod Identity
		podIdentity?: {
			// +usage=aws, azure-workload or gcp
			// +ui:label=Provider
			// +ui:optionLabel=aws:AWS
			// +ui:optionLabel=azure-workload:Azure Workload Identity
			// +ui:optionLabel=gcp:GCP
			provider: "aws" | "azure-workload" | "gcp"
			if provider == "aws" {
				// +usage=The IAM role to assume. Leave empty to use KEDA's own
				// +ui:label=Role ARN
				roleArn?: =~"^arn:aws"
				// +usage=Without roleArn, whose role: keda uses KEDA's, workload the scaled workload's
				// +ui:label=Identity Owner
				// +ui:optionLabel=keda:KEDA
				// +ui:optionLabel=workload:Workload
				identityOwner?: "keda" | "workload"
			}
			if provider == "azure-workload" {
				// +usage=The managed identity's client ID, if not KEDA's
				// +ui:label=Identity ID
				identityId?: string
				// +usage=Its tenant ID, if not KEDA's
				// +ui:label=Identity Tenant ID
				identityTenantId?: string
			}
		}
		// +usage=Values from HashiCorp Vault, signing in with Kubernetes auth
		// +ui:advanced
		// +ui:label=Vault
		vault?: {
			// +usage=Vault's address
			// +ui:label=Address
			// +ui:placeholder=https://vault.vault.svc:8200
			address: =~"^https?://"
			// +usage=The Vault role bound to the ServiceAccount
			// +ui:label=Role
			role: =~"."
			// +usage=Where Kubernetes auth is mounted
			// +ui:advanced
			// +ui:label=Mount
			mount: *"kubernetes" | string
			// +usage=The Vault Enterprise namespace
			// +ui:advanced
			// +ui:label=Namespace
			namespace?: string
			// +usage=A ServiceAccount in the scaled workload's namespace to sign in as. Leave empty to sign in as KEDA's operator, whose token KEDA 2.21 gives the audience vault. A named one needs an entry in the keda addon's tokenAudiences
			// +ui:label=Service Account
			serviceAccountName?: =~"."
			// +usage=Each value to read
			// +ui:label=Secrets
			// +ui:itemLabel=parameter
			secrets: [...{
				// +usage=The name KEDA reads it as
				// +ui:label=Parameter
				parameter: =~"."
				// +usage=The secret's path, such as secret/data/shop/rabbitmq
				// +ui:label=Path
				path: =~"."
				// +usage=The key in it
				// +ui:label=Key
				key: =~"."
				// +usage=secretV2 (KV version 2), secret (KV version 1) or pki
				// +ui:label=Type
				// +ui:optionLabel=secretV2:KV Version 2
				// +ui:optionLabel=secret:KV Version 1
				// +ui:optionLabel=pki:PKI
				type: *"secretV2" | "secret" | "pki"
			}] & [_, ...]
		}
		// +usage=Short-lived tokens for a ServiceAccount in the trigger-auth's namespace, for scalers whose endpoint checks Kubernetes tokens. From KEDA 2.21 each ServiceAccount needs an entry in the keda addon's tokenAudiences, naming the audience its endpoint accepts
		// +ui:advanced
		// +ui:label=Bound Service Account Tokens
		// +ui:itemLabel=parameter
		boundServiceAccountTokens?: [...{
			// +usage=The name KEDA reads it as, such as bearerToken
			// +ui:label=Parameter
			parameter: =~"."
			// +usage=The ServiceAccount, in the trigger-auth's namespace
			// +ui:label=Service Account
			serviceAccountName: =~"."
		}]
		// +usage=The Datadog Cluster Agent's metrics API, for datadog triggers with clusterAgent: KEDA reads each DatadogMetric through it, signing in with a token for serviceAccountName. Its settings go in a ConfigMap named after this component
		// +ui:advanced
		// +ui:label=Datadog Cluster Agent
		datadogClusterAgent?: {
			// +usage=The Cluster Agent's namespace
			// +ui:label=Namespace
			namespace: *"datadog" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=The Service in front of the Cluster Agent's metrics API
			// +ui:label=Service
			service: *"datadog-cluster-agent-metrics-api" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=The Service's port. Default: 8443
			// +ui:label=Port
			port: *8443 | int & >=1 & <=65535
			// +usage=Skip checking the Cluster Agent's certificate, which is self-signed unless you give it one
			// +ui:label=Unsafe SSL
			unsafeSsl: *false | bool
			// +usage=A ServiceAccount in the trigger-auth's namespace that may read DatadogMetrics through the Cluster Agent; KEDA signs in with a short-lived token for it, which from KEDA 2.21 needs an entry in the keda addon's tokenAudiences
			// +ui:label=Service Account
			serviceAccountName: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		}
	}
}
