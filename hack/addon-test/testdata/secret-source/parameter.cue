parameter: {
	// +usage=The admin's username
	// +ui:section=Credentials
	// +ui:label=Admin Username
	adminUsername: *"admin" | string
	// +usage=Keep the admin's Secret when the addon is disabled
	// +ui:section=Credentials
	// +ui:label=Keep Admin Secret
	keepAdmin: *false | bool
	if secretSource == "external-secrets" {
		// +usage=Where the admin's credentials live in the store
		// +ui:section=Credentials
		// +ui:label=Admin Credentials
		adminCredentials: {
			// +usage=The store's key holding them
			// +ui:label=Key
			key: =~"."
			// +usage=The property within it holding the username
			// +ui:label=Username Property
			usernameProperty: *"username" | =~"."
			// +usage=The property within it holding the password
			// +ui:label=Password Property
			passwordProperty: *"password" | =~"."
		}
	}

	// --- shared secret source parameters: synced from hack/addon-secret-source/parameter.cue, do not edit ---
// +usage=Where the addon's credentials come from: config, a Secret named beside each credential that you make before or after enabling, by hand or as a Config in VelaUX or with vela config create (the default), or external-secrets, synced from a secret store by External Secrets. external-secrets needs the external-secrets addon 1.0.0 or later, and the store on every cluster this addon installs to
// +ui:section=Credentials
// +ui:label=Secret Source
// +ui:optionLabel=config:Secret or Config
// +ui:optionLabel=external-secrets:External Secrets
secretSource: *"config" | "external-secrets"
if secretSource == "external-secrets" {
	// +usage=The store the credentials come from. Each one's remote key is set beside the credential it replaces
	// +ui:section=Credentials
	// +ui:label=Secret Store
	secretStore: {
		// +usage=The store's name
		// +ui:label=Name
		// +ui:placeholder=platform
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=ClusterSecretStore, or a SecretStore in the namespace the credentials go to
		// +ui:label=Kind
		kind: *"ClusterSecretStore" | "SecretStore"
		// +usage=How often External Secrets reads the store again, as a duration such as 1h or 15m. A rotated credential reaches the addon's Secret at the next read
		// +ui:label=Refresh Interval
		refreshInterval: *"1h" | =~"^([0-9]+(\\.[0-9]+)?(ms|s|m|h))+$"
	}
}
	// --- end shared secret source parameters ---
}
