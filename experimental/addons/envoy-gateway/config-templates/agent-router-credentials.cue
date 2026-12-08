metadata: {
	name:        "agent-router-credentials"
	alias:       "Agent Router Credentials"
	description: "A model provider's credentials, as the Secret an agent-router/v1alpha1/backend component names in credentialsSecret. Create it in the namespace of the Application that uses it"
	sensitive:   true
	scope:       "project"
}

template: {
	output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		type: "Opaque"
		// The keys Agent Router reads for each kind of credential.
		stringData: {
			if parameter.type == "api-key" {apiKey: parameter.apiKey}
			if parameter.type == "aws" {
				credentials: """
					[default]
					aws_access_key_id = \(parameter.awsAccessKeyID)
					aws_secret_access_key = \(parameter.awsSecretAccessKey)

					"""
			}
			if parameter.type == "azure" {"client-secret": parameter.azureClientSecret}
			if parameter.type == "gcp" {"service_account.json": parameter.gcpServiceAccountKey}
		}
	}

	parameter: {
		// +usage=What the credentials are: an API key (OpenAI, Anthropic, Cohere, Azure OpenAI, or an OpenAI-compatible server), an AWS access key, an Azure application's client secret, or a GCP service account key
		// +ui:label=Type
		// +ui:optionLabel=api-key:API key
		// +ui:optionLabel=aws:AWS access key
		// +ui:optionLabel=azure:Azure client secret
		// +ui:optionLabel=gcp:GCP service account key
		type: *"api-key" | "aws" | "azure" | "gcp"
		// Each field is declared whatever the type, since a config template's schema keeps only the branch its defaults take.
		// +usage=The API key, for type api-key
		// +ui:label=API Key
		// +ui:type=Password
		// +ui:showWhen=type == "api-key"
		apiKey?: =~"."
		// +usage=The access key's ID, for type aws
		// +ui:label=Access Key ID
		// +ui:showWhen=type == "aws"
		awsAccessKeyID?: =~"."
		// +usage=The access key's secret, for type aws
		// +ui:label=Secret Access Key
		// +ui:type=Password
		// +ui:showWhen=type == "aws"
		awsSecretAccessKey?: =~"."
		// +usage=The Microsoft Entra ID application's client secret, for type azure. Its client and tenant IDs go on the backend, under azureIdentity
		// +ui:label=Client Secret
		// +ui:type=Password
		// +ui:showWhen=type == "azure"
		azureClientSecret?: =~"."
		// +usage=The service account's JSON key file, whole, for type gcp
		// +ui:label=Service Account Key
		// +ui:type=TextArea
		// +ui:showWhen=type == "gcp"
		gcpServiceAccountKey?: =~"^\\s*\\{"
	}
}
