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
		// +usage=What the credentials are for, which sets the keys asked for below. The guide lists the provider each type signs in to
		// +ui:label=Type
		// +ui:optionLabel=aws-access-key:AWS access key
		// +ui:optionLabel=azure-service-principal:Azure service principal
		// +ui:optionLabel=gcp-service-account-key:Google Cloud service account key
		// +ui:optionLabel=vault-token:Vault or OpenBao token
		// +ui:optionLabel=vault-approle:Vault or OpenBao AppRole
		// +ui:optionLabel=vault-userpass:Vault or OpenBao username and password
		// +ui:optionLabel=kubernetes-token:Kubernetes service account token
		// +ui:optionLabel=onepassword-service-account:1Password service account
		// +ui:optionLabel=basic:Username and password
		type: *"aws-access-key" | "azure-service-principal" | "gcp-service-account-key" | "vault-token" | "vault-approle" | "vault-userpass" | "kubernetes-token" | "onepassword-service-account" | "basic"

		if type == "aws-access-key" {
			// +usage=Access key ID. Prefer workload identity (the addon's podIdentity, or the store's own auth) where the cluster has it
			// +ui:label=Access Key ID
			"access-key-id": =~"^[A-Z0-9]{16,}$"
			// +usage=Secret access key
			// +ui:label=Secret Access Key
			// +ui:type=Password
			"secret-access-key": =~"."
		}
		if type == "azure-service-principal" {
			// +usage=The service principal's application (client) ID
			// +ui:label=Client ID
			"client-id": =~"."
			// +usage=Its client secret
			// +ui:label=Client Secret
			// +ui:type=Password
			"client-secret": =~"."
		}
		if type == "gcp-service-account-key" {
			// +usage=The service account's JSON key. Prefer workload identity where the cluster has it
			// +ui:label=Service Account Key
			// +ui:type=Password
			"secret-access-credentials": =~"\"type\""
		}
		if type == "vault-token" {
			// +usage=The token
			// +ui:label=Token
			// +ui:type=Password
			token: =~"."
		}
		if type == "kubernetes-token" {
			// +usage=The token
			// +ui:label=Token
			// +ui:type=Password
			token: =~"."
		}
		if type == "onepassword-service-account" {
			// +usage=The token
			// +ui:label=Token
			// +ui:type=Password
			token: =~"."
		}
		if type == "vault-approle" {
			// +usage=The AppRole's secret ID. Its role ID goes in the store's auth
			// +ui:label=Secret ID
			// +ui:type=Password
			"secret-id": =~"."
		}
		if type == "vault-userpass" {
			// +usage=The password. Its username goes in the store's auth
			// +ui:label=Password
			// +ui:type=Password
			password: =~"."
		}
		if type == "basic" {
			// +usage=User name
			// +ui:label=Username
			username: =~"."
			// +usage=Password
			// +ui:label=Password
			// +ui:type=Password
			password: =~"."
		}
	}
}
