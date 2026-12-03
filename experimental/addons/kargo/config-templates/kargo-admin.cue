metadata: {
	name:        "kargo-admin"
	alias:       "Kargo Admin Account"
	description: "The Kargo admin account's password hash and token signing key, as the Secret the kargo addon's adminSecret names. Create it in the kargo namespace"
	sensitive:   true
	scope:       "system"
}

template: {
	// The chart reads these keys into the API server's environment.
	output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		type: "Opaque"
		stringData: {
			ADMIN_ACCOUNT_PASSWORD_HASH:     parameter.passwordHash
			ADMIN_ACCOUNT_TOKEN_SIGNING_KEY: parameter.tokenSigningKey
		}
	}

	parameter: {
		// +usage=bcrypt hash of the admin password, as htpasswd -bnBC 10 "" YOUR-PASSWORD | tr -d ':\n' prints it
		// +ui:label=Password Hash
		passwordHash: =~"^\\$2[aby]?\\$[0-9]{2}\\$[./A-Za-z0-9]{53}$"
		// +usage=Key Kargo signs the admin's tokens with, 32 characters or more, such as openssl rand -base64 48 | tr -d '=+/' | head -c 32 prints. A new key signs out every admin session
		// +ui:label=Token Signing Key
		tokenSigningKey: =~"^.{32,}$"
	}
}
