import (
	"list"
	"strings"
)

component: {
	type:        "component"
	alias:       "Dapr Component"
	description: "A Dapr Component of a kind with no definition of its own: HTTP middleware, a binary store, or any alpha component, its metadata checked against components-contrib's schema. Credentials come from a Secret or a secret store by reference."
	attributes: {
		workload: {
			definition: {
				apiVersion: "dapr.io/v1alpha1"
				kind:       "Component"
			}
			type: "components.dapr.io"
		}
		status: {
			// A Component carries no status: Dapr reports one it can't load in the sidecars that use it.
			healthPolicy: "isHealth: context.output != _|_"
			customStatus: #"""
				import "strings"

				_s: *context.output.spec | {}
				_scopes: *context.output.scopes | []
				message: [
					if len(_scopes) > 0 {"\(*_s.type | "") \(*_s.version | ""), for \(strings.Join(_scopes, ", ")). Sidecars load it when they start"},
					"\(*_s.type | "") \(*_s.version | ""), for every app in the namespace. Sidecars load it when they start",
				][0]
				"""#
			details: #"""
				import "strings"

				$s: *context.output.spec | {}
				type:    *$s.type | ""
				version: *$s.version | ""
				if context.output.scopes != _|_ {
					scopes: strings.Join(context.output.scopes, ",")
				}
				if context.output.auth != _|_ {
					secretStore: context.output.auth.secretStore
				}
				"""#
		}
	}
}

template: {
	// _type is Dapr's spec.type.
	_type: [if parameter.type == "other" if parameter.otherType != _|_ {parameter.otherType}, parameter.type][0]
	_values: *parameter.metadata | {}
	_refs: *parameter.secretRefs | {}

	output: {
		apiVersion: "dapr.io/v1alpha1"
		kind:       "Component"
		metadata: name: context.name
		spec: {
			type:    _type
			version: parameter._version
			metadata: list.Concat([
				[for k in list.SortStrings([for n, _ in _values {n}])
					let V = _values[k] {
						name: k
						if (V & {...}) != _|_ {secretKeyRef: {name: V.name, key: V.key}}
						if (V & {...}) == _|_ {value: "\(V)"}
					}],
				[for k in list.SortStrings([for n, _ in _refs {n}]) {
					name: k
					secretKeyRef: {name: _refs[k].name, key: _refs[k].key}
				}],
			])
			if parameter.initTimeout != _|_ {initTimeout: parameter.initTimeout}
			if parameter.ignoreErrors {ignoreErrors: true}
		}
		if parameter.secretStore != _|_ {auth: secretStore: parameter.secretStore}
		if parameter.scopes != _|_ {scopes: parameter.scopes}
	}

	// _known is what the schema says of an alpha component named by type other, at its version.
	_known: [if parameter.type == "other" if parameter.otherType != _|_ if _other[parameter.otherType] != _|_ if _other[parameter.otherType][parameter._version] != _|_ {
		_other[parameter.otherType][parameter._version]
	}, {}][0]
	_unknown: [if _known.keys != _|_ for k, _ in _values if !list.Contains(_known.keys, k) if len([for p in *_known.patterns | [] if k =~ p {p}]) == 0 {k}]
	_missing: [if _known.required != _|_ for k in _known.required if _values[k] == _|_ if _refs[k] == _|_ {k}]
	_inline: [if _known.sensitive != _|_ for k in _known.sensitive if _values[k] != _|_ if (_values[k] & {...}) == _|_ {k}]
	_twice: [for k, _ in _refs if _values[k] != _|_ {k}]

	errs: [
		if parameter.type == "other" if parameter.otherType == _|_ {
			"type other needs otherType, the Dapr component type, such as lock.redis"
		},
		if parameter.type == "other" if parameter.otherType != _|_ if _other[parameter.otherType] == _|_ {
			"\(parameter.otherType) isn't an alpha component components-contrib describes: a stable or beta one has a type of its own, here or in the state-store, pubsub, binding, secret-store and config-store definitions, and a name resolution component belongs in a Configuration"
		},
		if parameter.type == "other" if parameter.otherType != _|_ if _other[parameter.otherType] != _|_ if _other[parameter.otherType][parameter._version] == _|_ {
			"\(parameter.otherType) has no version \(parameter._version): it has \(strings.Join([for v, _ in _other[parameter.otherType] {v}], ", "))"
		},
		if parameter.type != "other" if parameter.otherType != _|_ {
			"otherType names a type only for type other"
		},
		if parameter.type != "other" if parameter.version != _|_ if !list.Contains(_versions[parameter.type], parameter.version) {
			"\(parameter.type) has no version \(parameter.version): it has \(strings.Join(_versions[parameter.type], ", "))"
		},
		if len(_unknown) > 0 {
			"\(_type) \(parameter._version) has no metadata \(strings.Join(_unknown, ", "))"
		},
		if len(_missing) > 0 {
			"\(_type) \(parameter._version) needs metadata \(strings.Join(_missing, ", "))"
		},
		if len(_inline) > 0 {
			"\(strings.Join(_inline, ", ")) of \(_type) holds a credential: give it as a secret reference, {name, key}, never inline"
		},
		if len(_twice) > 0 {
			"\(strings.Join(_twice, ", ")) is given in both metadata and secretRefs: give it once"
		},
	]

	// #SecretRef names a secret by reference: a Kubernetes Secret in the Component's namespace, or a secret in the
	// secret store secretStore names. Its value never passes through the Application.
	#SecretRef: {
		// +usage=The Secret's name, or the secret's name in the secret store
		// +ui:label=Secret
		name: =~"^[a-zA-Z0-9]([-._a-zA-Z0-9/]*[a-zA-Z0-9])?$"
		// +usage=The key within it
		// +ui:label=Key
		key: string & !=""
	}

	parameter: {
		// --- dapr components: synced from components-contrib by hack/dapr-components/sync.sh, do not edit ---
		// +usage=The kind of component: a stable or beta middleware or binary store in components-contrib 1.19.3, each with its metadata below, or other for an alpha component of any kind, named in otherType. State stores, pub/sub brokers, bindings, secret stores and configuration stores have definitions of their own
		// +ui:label=Type
		// +ui:optionLabel=binarystore.in-memory:Binary Store: In-memory
		// +ui:optionLabel=middleware.http.bearer:Middleware: Bearer Token Authentication
		// +ui:optionLabel=middleware.http.ratelimit:Middleware: Rate Limiting
		// +ui:optionLabel=other:Other (an alpha component)
		type: *"other" | "binarystore.in-memory" | "middleware.http.bearer" | "middleware.http.ratelimit"
		// +usage=The component's version, where it has more than one. Default: its newest
		// +ui:advanced
		// +ui:label=Version
		version?: =~"^v[0-9]+$"
		// _version is the version the component is written at.
		_version: [if version != _|_ {version}, if _versions[type] != _|_ {_versions[type][0]}, if type == "other" if otherType != _|_ if _other[otherType] != _|_ {[for v, _ in _other[otherType] {v}][0]}, "v1"][0]
		// +usage=The component's metadata, its fields as components-contrib 1.19.3 describes them for the type chosen. A sensitive field takes only a secret reference, a Secret's name and key, or a secret store's with secretStore
		// +ui:label=Metadata
		metadata: close({
			if type == "binarystore.in-memory" {
				// +usage=An optional prefix prepended to all file names stored by this component.
				// +ui:label=Prefix
				// +ui:placeholder=myprefix
				prefix?: string
				// +usage=Maximum size of a single file that can be stored, as a byte size quantity. Default: 4Mi
				// +ui:label=Max Size
				// +ui:placeholder=8388608" (as bytes), "1Ki", "8Mi", "1Gi
				maxSize?: string
				// +usage=Maximum combined size of all files held by the store, as a byte size quantity. Default: 512Mi
				// +ui:label=Max Total Size
				// +ui:placeholder=1073741824" (as bytes), "512Mi", "1Gi
				maxTotalSize?: string
			}
			if type == "middleware.http.bearer" {
				// +usage=The URL of the JSON Web Key Set (JWKS) endpoint
				// +ui:label=JWKS URL
				// +ui:placeholder=https://accounts.google.com/.well-known/jwks.json
				jwksURL: string
				// +usage=The expected issuer of the JWT tokens
				// +ui:label=Issuer
				// +ui:placeholder=https://accounts.google.com
				issuer: string
				// +usage=The expected audience of the JWT tokens
				// +ui:label=Audience
				// +ui:placeholder=my-app
				audience: string
			}
			if type == "middleware.http.ratelimit" {
				// +usage=Maximum number of requests allowed per second
				// +ui:label=Max Requests Per Second
				maxRequestsPerSecond: number
			}
			if type == "other" {[string]: string | number | bool | #SecretRef}
		})
		// --- end dapr components ---
		// +usage=For type other, the Dapr component type, such as lock.redis or conversation.openai, one components-contrib describes
		// +ui:label=Other Type
		// +ui:placeholder=lock.redis
		// +ui:showWhen=type == "other"
		otherType?: =~"^[a-z]+(\\.[a-z0-9-]+)+$"
		// +usage=Metadata read from a secret rather than written in: each a Secret's name and key, or a secret store's with secretStore. Any field may come from one, beside the sensitive fields metadata already takes this way
		// +ui:advanced
		// +ui:label=Secret References
		secretRefs?: [string]: #SecretRef
		// +usage=The secret store that secret references name secrets in, a secret store Component in the namespace. Default: the namespace's Kubernetes Secrets
		// +ui:advanced
		// +ui:label=Secret Store
		// +ui:placeholder=vault
		secretStore?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=App ids that may load the component. Default: every app in the namespace
		// +ui:label=Scopes
		scopes?: [...=~"^[a-zA-Z0-9]([-._a-zA-Z0-9]*[a-zA-Z0-9])?$"]
		// +usage=How long a sidecar waits for the component to initialise before giving up, as a duration such as 30s. Default: Dapr's, 5s
		// +ui:advanced
		// +ui:label=Init Timeout
		// +ui:type=Duration
		initTimeout?: =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
		// +usage=Let a sidecar start even if the component fails to load
		// +ui:advanced
		// +ui:label=Ignore Errors
		ignoreErrors: *false | bool
	}

	// --- dapr component schema: synced from components-contrib by hack/dapr-components/sync.sh, do not edit ---
	// _versions are each component's versions in components-contrib 1.19.3, newest first.
	_versions: {
		"binarystore.in-memory": ["v1"]
		"middleware.http.bearer": ["v1"]
		"middleware.http.ratelimit": ["v1"]
	}

	// _other is what components-contrib 1.19.3 says of each alpha component, by version: the metadata keys it reads,
	// those it needs (required) and those holding a credential (sensitive), which take only a secret reference.
	_other: {
		"binarystore.aws.s3": "v1": {keys: ["accessKey", "assumeRoleArn", "awsRegion", "bucket", "disableSSL", "endpoint", "forcePathStyle", "insecureSSL", "partSize", "prefix", "region", "secretKey", "sessionName", "sessionToken", "trustAnchorArn", "trustProfileArn"], required: ["bucket"], sensitive: ["accessKey", "secretKey", "sessionToken"]}
		"binarystore.azure.blobstorage": "v1": {keys: ["accountKey", "accountName", "connectionString", "containerName", "disableEntityManagement", "endpoint", "partSize", "prefix", "publicAccessLevel", "retryCount"], required: ["containerName"], sensitive: ["accountKey", "connectionString"]}
		"binarystore.azure.datalake": "v1": {keys: ["accountKey", "accountName", "connectionString", "disableEntityManagement", "endpoint", "fileSystemName", "partSize", "prefix", "retryCount"], required: ["fileSystemName"], sensitive: ["accountKey", "connectionString"]}
		"binarystore.gcp.bucket": "v1": {keys: ["authProviderX509CertURL", "authURI", "bucket", "clientEmail", "clientID", "clientX509CertURL", "partSize", "prefix", "privateKey", "privateKeyID", "projectID", "tokenURI", "type"], required: ["bucket"], sensitive: ["privateKey", "privateKeyID"]}
		"binarystore.oci.objectstorage": "v1": {keys: ["bucketName", "compartmentOCID", "configFileAuthentication", "configFilePath", "configFileProfile", "fingerPrint", "instancePrincipalAuthentication", "namespace", "partSize", "prefix", "privateKey", "region", "tenancyOCID", "userOCID"], required: ["bucketName", "compartmentOCID"], sensitive: ["privateKey"]}
		"bindings.alicloud.dingtalk.webhook": "v1": {keys: ["direction", "id", "route", "secret", "url"], required: ["id", "url"], sensitive: []}
		"bindings.alicloud.oss": "v1": {keys: ["accessKey", "accessKeyID", "accessKeySecret", "bucket", "endpoint", "objectKey"], required: ["bucket", "endpoint", "objectKey"], sensitive: ["accessKey", "accessKeyID", "accessKeySecret"]}
		"bindings.alicloud.sls": "v1": {keys: ["accessKeyID", "accessKeySecret", "endpoint", "logstore", "project", "source", "topic"], required: ["endpoint", "logstore", "project", "source", "topic"], sensitive: ["accessKeyID", "accessKeySecret"]}
		"bindings.apns": "v1": {keys: ["development", "key-id", "private-key", "team-id"], required: [], sensitive: ["private-key"]}
		"bindings.aws.kinesis": "v1": {keys: ["accessKey", "consumerName", "direction", "endpoint", "mode", "partitionKey", "region", "route", "secretKey", "sessionToken", "streamName"], required: ["streamName"], sensitive: ["accessKey", "secretKey", "sessionToken"]}
		"bindings.aws.sns": "v1": {keys: ["accessKey", "assumeRoleArn", "awsRegion", "endpoint", "region", "secretKey", "sessionName", "sessionToken", "topicArn", "trustAnchorArn", "trustProfileArn"], required: ["topicArn"], sensitive: ["accessKey", "secretKey", "sessionToken"]}
		"bindings.aws.sqs": "v1": {keys: ["accessKey", "direction", "endpoint", "queueName", "region", "route", "secretKey", "sessionToken"], required: ["queueName"], sensitive: ["accessKey", "secretKey", "sessionToken"]}
		"bindings.azure.cosmosdb.gremlinapi": "v1": {keys: ["masterKey", "url", "username"], required: ["url"], sensitive: ["masterKey"]}
		"bindings.azure.openai": "v1": {keys: ["apiKey", "azureCertificate", "azureCertificateFile", "azureCertificatePassword", "azureClientId", "azureClientSecret", "azureEnvironment", "azureTenantId", "endpoint"], required: ["endpoint"], sensitive: ["apiKey", "azureCertificate", "azureCertificatePassword", "azureClientSecret"]}
		"bindings.azure.signalr": "v1": {keys: ["accessKey", "azureCertificate", "azureCertificateFile", "azureCertificatePassword", "azureClientId", "azureClientSecret", "azureEnvironment", "azureTenantId", "connectionString", "endpoint", "hub"], required: [], sensitive: ["accessKey", "azureCertificate", "azureCertificatePassword", "azureClientSecret", "connectionString"]}
		"bindings.cloudflare.queues": "v1": {keys: ["cfAPIToken", "cfAccountID", "key", "queueName", "timeoutInSeconds", "workerName", "workerUrl"], required: ["queueName"], sensitive: ["cfAPIToken", "key"]}
		"bindings.commercetools": "v1": {keys: ["clientID", "clientSecret", "projectKey", "provider", "region", "scopes"], required: ["projectKey", "provider", "region", "scopes"], sensitive: ["clientSecret"]}
		"bindings.dubbo": "v1": {keys: ["group", "interfaceName", "methodName", "providerHostname", "providerPort", "version"], required: ["interfaceName", "methodName"], sensitive: []}
		"bindings.gcp.bucket": "v1": {keys: ["authProviderX509CertURL", "authURI", "bucket", "clientEmail", "clientID", "clientX509CertURL", "contentType", "decodeBase64", "encodeBase64", "privateKey", "privateKeyID", "projectID", "signTTL", "tokenURI", "type"], required: ["bucket"], sensitive: ["privateKey", "privateKeyID"]}
		"bindings.gcp.pubsub": "v1": {keys: ["authProviderX509CertURL", "authURI", "clientEmail", "clientID", "clientX509CertURL", "direction", "privateKey", "privateKeyID", "projectID", "route", "subscription", "tokenURI", "topic", "type"], required: ["topic"], sensitive: ["privateKey", "privateKeyID"]}
		"bindings.graphql": "v1": {keys: ["endpoint"], required: ["endpoint"], sensitive: []}
		"bindings.huawei.obs": "v1": {keys: ["accessKey", "bucket", "endpoint", "region", "secretKey"], required: ["bucket", "endpoint"], sensitive: ["accessKey", "secretKey"]}
		"bindings.influx": "v1": {keys: ["bucket", "measurement", "org", "token", "url"], required: ["bucket", "measurement", "org", "url"], sensitive: ["token"]}
		"bindings.kitex": "v1": {keys: ["destService", "hostPorts", "methodName", "serviceName"], required: ["destService", "hostPorts", "methodName", "serviceName"], sensitive: []}
		"bindings.kubernetes": "v1": {keys: ["direction", "kubeconfigPath", "namespace", "resyncPeriodInSec", "route"], required: [], sensitive: []}
		"bindings.mysql": "v1": {keys: ["connMaxIdleTime", "connMaxLifetime", "maxIdleConns", "maxOpenConns", "pemPath", "url"], required: ["url"], sensitive: []}
		"bindings.postmark": "v1": {keys: ["accountToken", "emailBcc", "emailCc", "emailFrom", "emailTo", "serverToken", "subject"], required: ["accountToken", "serverToken"], sensitive: []}
		"bindings.rocketmq": "v1": {keys: ["accessKey", "accessProto", "consumerBatchSize", "consumerGroup", "consumerThreadNums", "direction", "endpoint", "instanceId", "nameServer", "nameServerDomain", "retries", "route", "secretKey", "topics"], required: ["topics"], sensitive: ["accessKey", "secretKey"]}
		"bindings.sftp": "v1": {keys: ["address", "fileName", "hostPublicKey", "insecureIgnoreHostKey", "knownHostsFile", "password", "privateKey", "privateKeyPassphrase", "rootPath", "sequentialMode", "username"], required: ["address", "rootPath"], sensitive: ["password", "privateKey", "privateKeyPassphrase"]}
		"bindings.smtp": "v1": {keys: ["emailBCC", "emailCC", "emailFrom", "emailTo", "host", "password", "port", "priority", "skipTLSVerify", "subject", "user"], required: ["emailFrom", "emailTo", "host", "subject"], sensitive: ["password"]}
		"bindings.sqlserver": "v1": {keys: ["azureCertificate", "azureCertificateFile", "azureCertificatePassword", "azureClientId", "azureClientSecret", "azureEnvironment", "azureTenantId", "connMaxIdleTime", "connMaxLifetime", "connectionString", "maxIdleConns", "maxOpenConns", "useAzureAD"], required: [], sensitive: ["azureCertificate", "azureCertificatePassword", "azureClientSecret", "connectionString"]}
		"bindings.twilio.sendgrid": "v1": {keys: ["apiKey", "dynamicTemplateData", "dynamicTemplateId", "emailBcc", "emailCc", "emailFrom", "emailFromName", "emailTo", "emailToName", "subject"], required: ["emailFrom", "emailTo", "subject"], sensitive: ["apiKey"]}
		"bindings.wasm": "v1": {keys: ["strictSandbox", "url"], required: ["url"], sensitive: []}
		"configuration.azure.appconfig": "v1": {keys: ["azureCertificate", "azureCertificateFile", "azureCertificatePassword", "azureClientId", "azureClientSecret", "azureEnvironment", "azureTenantId", "connectionString", "host", "maxRetries", "maxRetryDelay", "requesttimeout", "retryDelay", "subscribePollInterval"], required: [], sensitive: ["azureCertificate", "azureCertificatePassword", "azureClientSecret", "connectionString"]}
		"configuration.kubernetes": "v1": {keys: ["configMapName", "kubeconfigPath", "resyncPeriod"], required: ["configMapName"], sensitive: []}
		"conversation.anthropic": "v1": {keys: ["apiType", "cacheTTL", "endpoint", "key", "maxTokens", "model"], required: [], sensitive: ["key"]}
		"conversation.aws.bedrock": "v1": {keys: ["accessKey", "assumeRoleArn", "awsRegion", "endpoint", "maxTokens", "model", "region", "responseCacheTTL", "secretKey", "sessionName", "sessionToken", "trustAnchorArn", "trustProfileArn"], required: [], sensitive: ["accessKey", "secretKey", "sessionToken"]}
		"conversation.deepseek": "v1": {keys: ["endpoint", "key", "maxTokens", "model"], required: [], sensitive: ["key"]}
		"conversation.echo": "v1": {keys: ["maxTokens"], required: [], sensitive: []}
		"conversation.googleai": "v1": {keys: ["cacheTTL", "key", "maxTokens", "model"], required: [], sensitive: ["key"]}
		"conversation.huggingface": "v1": {keys: ["cacheTTL", "endpoint", "key", "maxTokens", "model"], required: [], sensitive: ["key"]}
		"conversation.mistral": "v1": {keys: ["cacheTTL", "key", "maxTokens", "model"], required: [], sensitive: ["key"]}
		"conversation.ollama": "v1": {keys: ["cacheTTL", "endpoint", "maxTokens", "model"], required: [], sensitive: []}
		"conversation.openai": "v1": {keys: ["apiType", "apiVersion", "cacheTTL", "endpoint", "key", "maxTokens", "model", "useLegacyMaxTokensField", "useResponsesAPI"], required: [], sensitive: ["key"]}
		"crypto.azure.keyvault": "v1": {keys: ["azureCertificate", "azureCertificateFile", "azureCertificatePassword", "azureClientId", "azureClientSecret", "azureEnvironment", "azureTenantId", "requestTimeout", "vaultName"], required: ["vaultName"], sensitive: ["azureCertificate", "azureCertificatePassword", "azureClientSecret"]}
		"crypto.jwks": "v1": {keys: ["jwks", "minRefreshInterval", "requestTimeout"], required: ["jwks"], sensitive: []}
		"crypto.kubernetes.secrets": "v1": {keys: ["defaultNamespace", "kubeconfigPath"], required: [], sensitive: []}
		"crypto.localstorage": "v1": {keys: ["path"], required: ["path"], sensitive: []}
		"lock.redis": "v1": {keys: ["clientCert", "clientKey", "dialTimeout", "enableTLS", "failover", "idleCheckFrequency", "idleTimeout", "insecureSkipTLSVerify", "keyPrefix", "maxConnAge", "maxRetries", "maxRetryBackoff", "minIdleConns", "oidcAudience", "oidcCACert", "oidcClientAssertionCert", "oidcClientAssertionKey", "oidcClientID", "oidcKid", "oidcResource", "oidcScopes", "oidcTokenEndpoint", "poolSize", "poolTimeout", "processingTimeout", "readTimeout", "redeliverInterval", "redisDB", "redisHost", "redisMaxRetries", "redisMaxRetryInterval", "redisMinRetryInterval", "redisPassword", "redisPort", "redisType", "redisUsername", "sentinelMasterName", "sentinelPassword", "sentinelUsername", "useEntraID", "useOIDC", "writeTimeout"], required: ["redisHost"], sensitive: ["clientCert", "clientKey", "oidcClientAssertionKey", "redisPassword", "sentinelPassword"]}
		"middleware.http.oauth2": "v1": {keys: ["authHeaderName", "authURL", "clientID", "clientSecret", "forceHTTPS", "pathFilter", "redirectURL", "scopes", "tokenURL"], required: [], sensitive: ["clientSecret"]}
		"middleware.http.oauth2clientcredentials": "v1": {keys: ["authStyle", "clientID", "clientSecret", "endpointParamsQuery", "headerName", "pathFilter", "scopes", "tokenURL"], required: ["headerName"], sensitive: ["clientSecret"]}
		"middleware.http.opa": "v1": {keys: ["defaultStatus", "includedHeaders", "readBody", "rego"], required: ["rego"], sensitive: []}
		"middleware.http.routeralias": "v1": {keys: ["routes"], required: [], sensitive: []}
		"middleware.http.routerchecker": "v1": {keys: ["rule"], required: ["rule"], sensitive: []}
		"middleware.http.sentinel": "v1": {keys: ["appName", "circuitBreakerRules", "flowRules", "hotSpotParamRules", "isolationRules", "logDir", "systemRules"], required: ["appName"], sensitive: []}
		"middleware.http.wasm": "v1": {keys: ["guestConfig", "url"], required: ["url"], sensitive: []}
		"pubsub.rocketmq": "v1": {keys: ["accessKey", "allowedTopics", "autoCommit", "consumeConcurrentlyMaxSpan", "consumeMessageBatchMaxSize", "consumeOrderly", "consumeTimeout", "consumeTimestamp", "consumerBatchSize", "consumerGroup", "consumerID", "consumerModel", "consumerPullTimeout", "content-type", "fromWhere", "groupName", "instanceName", "logLevel", "maxReconsumeTimes", "mspProperties", "nameServer", "nameServerDomain", "nameSpace", "producerGroup", "producerQueueSelector", "protectedTopics", "publishingScopes", "pullBatchSize", "pullInterval", "pullThresholdForQueue", "pullThresholdForTopic", "pullThresholdSizeForQueue", "pullThresholdSizeForTopic", "retries", "secretKey", "securityToken", "sendTimeOut", "sendTimeOutSec", "subscriptionScopes"], required: [], sensitive: ["accessKey", "securityToken"]}
		"search.in-memory": "v1": {keys: ["indexingDelay"], required: [], sensitive: []}
		"search.meilisearch": "v1": {keys: ["apiKey", "host", "timeout"], required: ["host"], sensitive: ["apiKey"]}
		"secretstores.alicloud.parameterstore": "v1": {keys: ["accessKeyId", "accessKeySecret", "path", "regionId", "securityToken", "version_id"], required: [], sensitive: ["securityToken"]}
		"secretstores.aws.parameterstore": "v1": {keys: ["accessKey", "assumeRoleArn", "awsRegion", "prefix", "region", "secretKey", "sessionName", "sessionToken", "trustAnchorArn", "trustProfileArn"], required: [], sensitive: ["accessKey", "secretKey", "sessionToken"]}
		"secretstores.gcp.secretmanager": "v1": {keys: ["authProviderX509CertURL", "authURI", "clientEmail", "clientID", "clientX509CertURL", "privateKey", "privateKeyID", "projectID", "tokenURI", "type"], required: [], sensitive: ["privateKey", "privateKeyID"]}
		"secretstores.huaweicloud.csms": "v1": {keys: ["accessKey", "region", "secretAccessKey", "version_id"], required: [], sensitive: ["accessKey"]}
		"secretstores.tencentcloud.ssm": "v1": {keys: ["VersionID", "region", "secretId", "secretKey", "token"], required: [], sensitive: ["token"]}
		"state.aerospike": "v1": {keys: ["hosts", "keyPrefix", "namespace", "set"], required: ["hosts", "namespace"], sensitive: []}
		"state.alicloud.tablestore": "v1": {keys: ["accessKey", "accessKeyID", "endpoint", "instanceName", "keyPrefix", "tableName"], required: ["endpoint", "instanceName", "tableName"], sensitive: ["accessKey"]}
		"state.coherence": "v1": {keys: ["ignoreInvalidCerts", "keyPrefix", "nearCacheMemory", "nearCacheTTL", "nearCacheUnits", "requestTimeout", "scopeName", "serverAddress", "tlsCertsPath", "tlsClientCertPath", "tlsClientKey", "tlsEnabled"], required: ["serverAddress"], sensitive: []}
		"state.couchbase": "v1": {keys: ["bucketName", "couchbaseURL", "keyPrefix", "numReplicasDurablePersistence", "numReplicasDurableReplication", "password", "username"], required: [], sensitive: ["password"]}
		"state.etcd": "v1": {keys: ["ca", "cert", "endpoints", "key", "keyPrefix", "keyPrefixPath", "maxTxnOps", "tlsEnable"], required: ["endpoints"], sensitive: []}
		"state.hashicorp.consul": "v1": {keys: ["aclToken", "datacenter", "httpAddr", "keyPrefix", "keyPrefixPath", "scheme"], required: ["aclToken", "datacenter", "httpAddr", "keyPrefixPath", "scheme"], sensitive: []}
		"state.hazelcast": "v1": {keys: ["hazelcastMap", "hazelcastServers", "keyPrefix"], required: ["hazelcastMap", "hazelcastServers"], sensitive: []}
		"state.jetstream": "v1": {keys: ["bucket", "jwt", "keyPrefix", "name", "natsURL", "seedKey"], required: ["bucket", "natsURL"], sensitive: []}
		"state.oci.objectstorage": "v1": {keys: ["bucketName", "compartmentOCID", "configFileAuthentication", "configFilePath", "configFileProfile", "fingerPrint", "instancePrincipalAuthentication", "keyPrefix", "namespace", "privateKey", "region", "tenancyOCID", "userOCID"], required: ["bucketName", "compartmentOCID"], sensitive: ["privateKey"]}
		"state.oracledatabase": "v1": {keys: ["bulkGetChunkSize", "connMaxIdleTime", "connMaxLifetime", "connectionString", "keyPrefix", "maxIdleConns", "maxOpenConns", "oracleWalletLocation", "tableName"], required: [], sensitive: ["connectionString"]}
		"state.ravendb": "v1": {keys: ["CertPath", "DatabaseName", "EnableTTL", "KeyPath", "ServerURL", "TTLFrequency", "connectionString", "keyPrefix"], required: [], sensitive: ["connectionString"]}
		"state.zookeeper": "v1": {keys: ["keyPrefix", "keyPrefixPath", "maxBufferSize", "maxConnBufferSize", "servers", "sessionTimeout"], required: ["servers", "sessionTimeout"], sensitive: []}
		"vector.in-memory": "v1": {keys: ["indexingDelay"], required: [], sensitive: []}
		"vector.meilisearch": "v1": {keys: ["apiKey", "host", "timeout"], required: ["host"], sensitive: ["apiKey"]}
	}
	// --- end dapr component schema ---
}
