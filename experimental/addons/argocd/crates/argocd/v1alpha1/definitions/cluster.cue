import (
	"encoding/json"
	"strings"
)

cluster: {
	type:        "component"
	description: "A cluster Argo CD may deploy to, signed in to with a cloud identity (EKS, GKE or AKS workload identity), written as Argo CD's cluster Secret with no credentials in it."
	attributes: {
		workload: {
			definition: {
				apiVersion: "v1"
				kind:       "Secret"
			}
			type: "secrets"
		}
		status: {
			// Argo CD records nothing on the Secret: it connects when an Application deploys to the cluster.
			healthPolicy: #"""
				isHealth: true
				"""#
			customStatus: #"""
				message: "Written: Argo CD connects when an Application deploys to it"
				"""#
			details: #"""
				server: parameter.server
				if parameter.auth != _|_ {auth: parameter.auth}
				if parameter.project != _|_ {project: parameter.project}
				"""#
		}
	}
}

template: {
	_name: *parameter.name | context.name

	_exec: {
		apiVersion: "client.authentication.k8s.io/v1beta1"
		command:    "argocd-k8s-auth"
	}

	_config: {
		if (parameter.auth & "aws") != _|_ {
			awsAuthConfig: {
				clusterName: parameter.aws.clusterName
				if parameter.aws.roleARN != _|_ {roleARN: parameter.aws.roleARN}
			}
		}
		if (parameter.auth & "gcp") != _|_ {
			execProviderConfig: _exec & {args: ["gcp"]}
		}
		if (parameter.auth & "azure") != _|_ {
			execProviderConfig: _exec & {
				args: ["azure"]
				env: {
					AAD_ENVIRONMENT_NAME: parameter.azure.environment
					AAD_LOGIN_METHOD:     "workloadidentity"
					AZURE_CLIENT_ID:      parameter.azure.clientID
					AZURE_TENANT_ID:      parameter.azure.tenantID
				}
			}
		}
		tlsClientConfig: {
			insecure: parameter.insecure
			if parameter.caData != _|_ {caData: parameter.caData}
			if parameter.serverName != _|_ {serverName: parameter.serverName}
		}
	}

	output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      context.name
			namespace: parameter.argoNamespace
			labels: {
				if parameter.labels != _|_ {parameter.labels}
				"argocd.argoproj.io/secret-type": "cluster"
			}
		}
		type: "Opaque"
		stringData: {
			name:   _name
			server: parameter.server
			config: json.Marshal(_config)
			if parameter.namespaces != _|_ {
				namespaces: strings.Join(parameter.namespaces, ",")
				clusterResources: "\(parameter.clusterResources)"
			}
			if parameter.project != _|_ {project: parameter.project}
		}
	}

	errs: [
		if parameter.auth == _|_ {"give auth: how Argo CD signs in, as aws, gcp or azure"},
		if parameter.labels != _|_ if parameter.labels["argocd.argoproj.io/secret-type"] != _|_ {"labels: argocd.argoproj.io/secret-type is set by the definition"},
		if parameter.namespaces == _|_ && parameter.clusterResources {"clusterResources is for a cluster limited to namespaces: give namespaces too"},
	]

	parameter: {
		// +usage=Cluster API server URL
		// +ui:label=Server
		// +ui:placeholder=https://ABCDEF.gr7.eu-west-1.eks.amazonaws.com
		server: =~"^https://.+"
		// +usage=Name Argo CD knows the cluster by, which an Application's destination.name gives. Default: the component's name
		// +ui:label=Name
		name?: string
		// +usage=How Argo CD signs in: aws (EKS, through IRSA or Pod Identity), gcp (GKE Workload Identity) or azure (AKS Workload Identity). Each needs Argo CD's own pods set up for that identity
		// +ui:label=Sign In With
		auth?: "aws" | "gcp" | "azure"
		if (auth & "aws") != _|_ {
			// +usage=EKS sign-in
			// +ui:label=AWS
			aws: {
				// +usage=EKS cluster name
				// +ui:label=Cluster Name
				// +ui:placeholder=prod-eu
				clusterName: string
				// +usage=IAM role to assume for the cluster. Without it, Argo CD signs in as its own role
				// +ui:label=Role ARN
				// +ui:placeholder=arn:aws:iam::111122223333:role/argocd-deployer
				roleARN?: =~"^arn:aws[a-z-]*:iam::[0-9]{12}:role/.+"
			}
		}
		if (auth & "azure") != _|_ {
			// +usage=AKS sign-in
			// +ui:label=Azure
			azure: {
				// +usage=Client ID of the managed identity or app registration Argo CD signs in as
				// +ui:label=Client ID
				clientID: string
				// +usage=Microsoft Entra tenant ID
				// +ui:label=Tenant ID
				tenantID: string
				// +usage=Azure cloud, as kubelogin names it. Default: AzurePublicCloud
				// +ui:label=Environment
				environment: *"AzurePublicCloud" | string
			}
		}
		// +usage=Base64 PEM of the CA that signed the API server's certificate. Without it, Argo CD trusts the system's CAs
		// +ui:label=CA Data
		caData?: =~"^[A-Za-z0-9+/=\\s]+$"
		// +usage=Server name to check the API server's certificate against, when it differs from the URL's host
		// +ui:advanced
		// +ui:label=TLS Server Name
		serverName?: string
		// +usage=Skip TLS verification of the API server. Only for testing
		// +ui:advanced
		// +ui:label=Insecure
		insecure: *false | bool
		// +usage=Labels on the cluster's Secret, which an ApplicationSet's clusters generator selects on
		// +ui:label=Labels
		labels?: [string]: string
		// +usage=Limit Argo CD to these namespaces on the cluster. Without it, the whole cluster
		// +ui:advanced
		// +ui:label=Namespaces
		namespaces?: [...string] & [_, ...]
		// +usage=With namespaces, still let Argo CD manage kinds without a namespace
		// +ui:advanced
		// +ui:label=Cluster Resources
		clusterResources: *false | bool
		// +usage=Argo CD project the cluster is scoped to. Without it, the cluster is global, and any project whose destinations name it may deploy to it
		// +ui:advanced
		// +ui:label=Project
		project?: string
		// +usage=Namespace Argo CD runs in, where it reads cluster Secrets
		// +ui:advanced
		// +ui:label=Argo CD Namespace
		argoNamespace: *"argocd" | string
	}
}
