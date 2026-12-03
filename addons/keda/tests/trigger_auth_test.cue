import "vela/test"

_ta: {
	definition: "keda/v1alpha1/trigger-auth"
	context: {name: "rabbitmq", namespace: "shop"}
}

"reads a keda-credentials Config's Secret by the keys its type has": test.#ComponentRender & _ta & {
	parameter: credentials: {secret: "rabbitmq", type: "rabbitmq"}
	expect: output: {
		apiVersion: "keda.sh/v1alpha1"
		kind:       "TriggerAuthentication"
		metadata: {name: "rabbitmq", namespace: "shop"}
		spec: {secretTargetRef: [{parameter: "host", name: "rabbitmq", key: "host"}]} @exact()
	}
}

"basic credentials read the user and the password": test.#ComponentRender & _ta & {
	parameter: credentials: {secret: "prometheus", type: "basic"}
	expect: output: spec: secretTargetRef: [
		{parameter: "username", name: "prometheus", key: "username"},
		{parameter: "password", name: "prometheus", key: "password"},
	]
}

"alsoRead takes the keys a type has only sometimes": test.#ComponentRender & _ta & {
	parameter: credentials: {secret: "kafka-tls", type: "tls", alsoRead: ["ca"]}
	expect: output: spec: secretTargetRef: [
		{parameter: "cert", name: "kafka-tls", key: "cert"},
		{parameter: "key", name: "kafka-tls", key: "key"},
		{parameter: "ca", name: "kafka-tls", key: "ca"},
	]
}

"type other reads the keys alsoRead names": test.#ComponentRender & _ta & {
	parameter: credentials: {secret: "mongo", type: "other", alsoRead: ["connectionString"]}
	expect: output: spec: secretTargetRef: [{parameter: "connectionString", name: "mongo", key: "connectionString"}]
}

"refuses type other without the keys to read": test.#ComponentRender & _ta & {
	parameter: credentials: {secret: "mongo", type: "other"}
	expect: error: =~"credentials of type other need alsoRead"
}

"scope cluster makes a ClusterTriggerAuthentication, with no namespace": test.#ComponentRender & _ta & {
	parameter: {scope: "cluster", credentials: {secret: "datadog", type: "datadog"}}
	expect: output: {
		kind: "ClusterTriggerAuthentication"
		metadata: name: "rabbitmq"
		spec: secretTargetRef: [{parameter: "apiKey"}, {parameter: "appKey"}]
	}
}

"Secrets and ConfigMaps of your own, beside a Config": test.#ComponentRender & _ta & {
	parameter: {
		credentials: {secret: "rabbitmq", type: "rabbitmq"}
		secrets: [{parameter: "ca", name: "rabbitmq-ca", key: "ca.crt"}]
		configMaps: [{parameter: "vhostName", name: "rabbitmq-settings", key: "vhost"}]
	}
	expect: output: spec: {
		secretTargetRef: [{parameter: "host", name: "rabbitmq", key: "host"}, {parameter: "ca", name: "rabbitmq-ca", key: "ca.crt"}]
		configMapTargetRef: [{parameter: "vhostName", name: "rabbitmq-settings", key: "vhost"}]
	}
}

"values from the scaled workload's environment": test.#ComponentRender & _ta & {
	parameter: env: [{parameter: "host", name: "RABBITMQ_URL", containerName: "worker"}]
	expect: output: spec: {env: [{parameter: "host", name: "RABBITMQ_URL", containerName: "worker"}]} @exact()
}

"refuses env on a cluster-wide trigger-auth": test.#ComponentRender & _ta & {
	parameter: {scope: "cluster", env: [{parameter: "host", name: "RABBITMQ_URL"}]}
	expect: error: =~"env reads the scaled workload's environment"
}

"AWS pod identity with a role to assume": test.#ComponentRender & _ta & {
	parameter: podIdentity: {provider: "aws", roleArn: "arn:aws:iam::111122223333:role/shop-sqs"}
	expect: output: spec: {podIdentity: {provider: "aws", roleArn: "arn:aws:iam::111122223333:role/shop-sqs"} @exact()} @exact()
}

"Azure workload identity": test.#ComponentRender & _ta & {
	parameter: podIdentity: {provider: "azure-workload", identityId: "00000000-0000-0000-0000-000000000001"}
	expect: output: spec: podIdentity: {provider: "azure-workload", identityId: "00000000-0000-0000-0000-000000000001"} @exact()
}

"refuses an AWS pod identity field with another provider": test.#ComponentRender & _ta & {
	parameter: podIdentity: {provider: "gcp", roleArn: "arn:aws:iam::111122223333:role/shop-sqs"}
	expect: error: =~"podIdentity.roleArn is for provider aws, not gcp"
}

"refuses an Azure pod identity field with another provider": test.#ComponentRender & _ta & {
	parameter: podIdentity: {provider: "aws", identityTenantId: "00000000-0000-0000-0000-000000000002"}
	expect: error: =~"podIdentity.identityTenantId is for provider azure-workload, not aws"
}

"Vault as KEDA's operator, with KEDA 2.21's own token": test.#ComponentRender & _ta & {
	parameter: vault: {
		address: "https://vault.vault.svc:8200"
		role:    "keda"
		secrets: [{parameter: "host", path: "secret/data/shop/rabbitmq", key: "url"}]
	}
	expect: output: spec: hashiCorpVault: {
		address:        "https://vault.vault.svc:8200"
		authentication: "kubernetes"
		role:           "keda"
		mount:          "kubernetes"
		secrets: [{parameter: "host", path: "secret/data/shop/rabbitmq", key: "url", type: "secretV2"}]
	} @exact()
}

"Vault as a ServiceAccount of the workload's": test.#ComponentRender & _ta & {
	parameter: vault: {
		address:            "https://vault.vault.svc:8200"
		role:               "shop"
		serviceAccountName: "vault-login"
		secrets: [{parameter: "host", path: "secret/data/shop/rabbitmq", key: "url"}]
	}
	expect: output: spec: hashiCorpVault: credential: {serviceAccountName: "vault-login"} @exact()
}

"bound service account tokens": test.#ComponentRender & _ta & {
	parameter: boundServiceAccountTokens: [{parameter: "bearerToken", serviceAccountName: "metrics-reader"}]
	expect: output: spec: {boundServiceAccountToken: [{parameter: "bearerToken", serviceAccountName: "metrics-reader"}]} @exact()
}

"refuses a trigger-auth with nothing to read": test.#ComponentRender & _ta & {
	expect: error: =~"trigger-auth needs credentials, secrets, configMaps, env, podIdentity, vault or boundServiceAccountTokens"
}

"names who uses it": test.#ComponentStatus & _ta & {
	parameter: credentials: {secret: "rabbitmq", type: "rabbitmq"}
	observed: output: status: {scaledobjects: "worker", scaledjobs: "thumbnails"}
	expect: {healthy: true, message: "Used by worker, thumbnails", details: {kind: "TriggerAuthentication", scaledObjects: "worker", scaledJobs: "thumbnails"}}
}

"says when nothing uses it yet": test.#ComponentStatus & _ta & {
	parameter: credentials: {secret: "rabbitmq", type: "rabbitmq"}
	observed: output: status: {}
	expect: {healthy: true, message: "Not used by any ScaledObject or ScaledJob yet"}
}
