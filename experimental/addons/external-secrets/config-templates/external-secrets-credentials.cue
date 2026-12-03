metadata: {
	name:        "external-secrets-credentials"
	alias:       "External Secrets Credentials"
	description: "Credentials a store signs in to its provider with, as a Secret keyed the way the external-secrets store component reads it: name the Config in the store's credentials. Create it in the store's namespace, or for a cluster store in the namespace its credentials name"
	sensitive:   true
	scope:       "project"
}

template: {
	// Each type's keys, as the store definition reads them.
	_keys: {
		"aws-access-key": ["access-key-id", "secret-access-key"]
		"azure-service-principal": ["client-id", "client-secret"]
		"gcp-service-account-key": ["secret-access-credentials"]
		"vault-token": ["token"]
		"vault-approle": ["secret-id"]
		"vault-userpass": ["password"]
		"kubernetes-token": ["token"]
		"onepassword-service-account": ["token"]
		basic: ["username", "password"]
	}

	output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      context.name
			namespace: context.namespace
			labels: "external-secrets.oam.dev/credentials-type": parameter.type
		}
		type: "Opaque"
		stringData: {for k in _keys[parameter.type] if parameter[k] != _|_ {(k): parameter[k]}}
	}

	parameter: {
		// +usage=What the credentials are: aws-access-key (an IAM user's key), azure-service-principal, gcp-service-account-key, vault-token, vault-approle or vault-userpass (for Vault or OpenBao), kubernetes-token (another cluster's service account token), onepassword-service-account, or basic (a username and password, for any other provider's secretRefs to name by key)
		// +ui:label=Type
		type: *"aws-access-key" | "azure-service-principal" | "gcp-service-account-key" | "vault-token" | "vault-approle" | "vault-userpass" | "kubernetes-token" | "onepassword-service-account" | "basic"

		if type == "aws-access-key" {
			// +usage=Access key ID. Prefer workload identity (the addon's podIdentity, or the store's own auth) where the cluster has it
			// +ui:label=Access Key ID
			"access-key-id": =~"^[A-Z0-9]{16,}$"
			// +usage=Secret access key
			// +ui:label=Secret Access Key
			"secret-access-key": =~"."
		}
		if type == "azure-service-principal" {
			// +usage=The service principal's application (client) ID
			// +ui:label=Client ID
			"client-id": =~"."
			// +usage=Its client secret
			// +ui:label=Client Secret
			"client-secret": =~"."
		}
		if type == "gcp-service-account-key" {
			// +usage=The service account's JSON key. Prefer workload identity where the cluster has it
			// +ui:label=Service Account Key
			"secret-access-credentials": =~"\"type\""
		}
		if type == "vault-token" {
			// +usage=The token
			// +ui:label=Token
			token: =~"."
		}
		if type == "kubernetes-token" {
			// +usage=The token
			// +ui:label=Token
			token: =~"."
		}
		if type == "onepassword-service-account" {
			// +usage=The token
			// +ui:label=Token
			token: =~"."
		}
		if type == "vault-approle" {
			// +usage=The AppRole's secret ID. Its role ID goes in the store's auth
			// +ui:label=Secret ID
			"secret-id": =~"."
		}
		if type == "vault-userpass" {
			// +usage=The password. Its username goes in the store's auth
			// +ui:label=Password
			password: =~"."
		}
		if type == "basic" {
			// +usage=User name
			// +ui:label=Username
			username: =~"."
			// +usage=Password
			// +ui:label=Password
			password: =~"."
		}
	}
}
