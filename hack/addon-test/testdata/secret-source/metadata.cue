scenarios: "external-secrets": {
	label: "Credentials from External Secrets"
	when:  parameter.secretSource == "external-secrets"
	example: parameter: {secretSource: "external-secrets", secretStore: name: "platform", adminCredentials: key: "widget/admin"}
}

dependencies: [{name: "external-secrets", version: ">=1.0.0", scenario: "external-secrets"}]
