import (
	"encoding/json"
	"vela/test"
)

_cluster: {
	definition: "../crates/argocd/v1alpha1/definitions/cluster"
	context: {name: "prod-eu", namespace: "platform"}
}

_eks: {
	server: "https://ABCDEF.gr7.eu-west-1.eks.amazonaws.com"
	auth:   "aws"
	aws: clusterName: "prod-eu"
}

"an EKS cluster through IRSA or Pod Identity: Argo CD's cluster Secret, with no credentials in it": test.#ComponentRender & _cluster & {
	parameter: _eks & {aws: roleARN: "arn:aws:iam::111122223333:role/argocd-deployer", caData: "LS0tLS1CRUdJTi4uLg=="}
	expect: output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {name: "prod-eu", namespace: "argocd", labels: "argocd.argoproj.io/secret-type": "cluster"}
		stringData: {
			name:              "prod-eu"
			server:            "https://ABCDEF.gr7.eu-west-1.eks.amazonaws.com"
			config:            json.Marshal({awsAuthConfig: {clusterName: "prod-eu", roleARN: "arn:aws:iam::111122223333:role/argocd-deployer"}, tlsClientConfig: {insecure: false, caData: "LS0tLS1CRUdJTi4uLg=="}})
			namespaces?:       _|_
			clusterResources?: _|_
			project?:          _|_
		}
		data?: _|_
	}
}

"EKS as Argo CD's own role": test.#ComponentRender & _cluster & {
	parameter: _eks
	expect: output: stringData: config: json.Marshal({awsAuthConfig: clusterName: "prod-eu", tlsClientConfig: insecure: false})
}

"a GKE cluster through Workload Identity, named, labelled and limited to namespaces": test.#ComponentRender & _cluster & {
	parameter: {
		server:     "https://34.0.0.1"
		auth:       "gcp"
		name:       "gke-prod"
		caData:     "LS0tLS1CRUdJTi4uLg=="
		labels: env: "prod"
		namespaces: ["web", "jobs"]
		project:       "team-a"
		argoNamespace: "argo"
	}
	expect: output: {
		metadata: {namespace: "argo", labels: {env: "prod", "argocd.argoproj.io/secret-type": "cluster"}}
		stringData: {
			name:             "gke-prod"
			config:           json.Marshal({execProviderConfig: {apiVersion: "client.authentication.k8s.io/v1beta1", args: ["gcp"], command: "argocd-k8s-auth"}, tlsClientConfig: {insecure: false, caData: "LS0tLS1CRUdJTi4uLg=="}})
			namespaces:       "web,jobs"
			clusterResources: "false"
			project:          "team-a"
		}
	}
}

"an AKS cluster through Workload Identity": test.#ComponentRender & _cluster & {
	parameter: {
		server: "https://prod-dns-abc.hcp.westeurope.azmk8s.io:443"
		auth:   "azure"
		azure: {clientID: "00000000-0000-0000-0000-000000000001", tenantID: "00000000-0000-0000-0000-000000000002"}
		serverName: "prod-dns-abc.hcp.westeurope.azmk8s.io"
		namespaces: ["web"]
		clusterResources: true
	}
	expect: output: stringData: {
		config: json.Marshal({
			execProviderConfig: {
				apiVersion: "client.authentication.k8s.io/v1beta1"
				args: ["azure"]
				command: "argocd-k8s-auth"
				env: {
					AAD_ENVIRONMENT_NAME: "AzurePublicCloud"
					AAD_LOGIN_METHOD:     "workloadidentity"
					AZURE_CLIENT_ID:      "00000000-0000-0000-0000-000000000001"
					AZURE_TENANT_ID:      "00000000-0000-0000-0000-000000000002"
				}
			}
			tlsClientConfig: {insecure: false, serverName: "prod-dns-abc.hcp.westeurope.azmk8s.io"}
		})
		namespaces:       "web"
		clusterResources: "true"
	}
}

"refuses no sign-in": test.#ComponentRender & _cluster & {
	parameter: server: "https://10.0.0.1:6443"
	expect: error: =~"give auth: how Argo CD signs in, as aws, gcp or azure"
}

"refuses an unknown sign-in": test.#ComponentRender & _cluster & {
	parameter: {server: "https://10.0.0.1:6443", auth: "token"}
	expect: error: =~"token"
}

"refuses EKS without its cluster name": test.#ComponentRender & _cluster & {
	parameter: {server: "https://ABCDEF.gr7.eu-west-1.eks.amazonaws.com", auth: "aws"}
	expect: error: =~"clusterName"
}

"refuses a malformed role ARN": test.#ComponentRender & _cluster & {
	parameter: _eks & {aws: roleARN: "argocd-deployer"}
	expect: error: =~"argocd-deployer"
}

"refuses a plain-HTTP server": test.#ComponentRender & _cluster & {
	parameter: {server: "http://10.0.0.1:6443", auth: "gcp"}
	expect: error: =~"http://10.0.0.1:6443"
}

"refuses setting the secret-type label": test.#ComponentRender & _cluster & {
	parameter: _eks & {labels: "argocd.argoproj.io/secret-type": "repository"}
	expect: error: =~"labels: argocd.argoproj.io/secret-type is set by the definition"
}

"refuses clusterResources without namespaces": test.#ComponentRender & _cluster & {
	parameter: _eks & {clusterResources: true}
	expect: error: =~"clusterResources is for a cluster limited to namespaces: give namespaces too"
}

"healthy once written, naming the server and sign-in": test.#ComponentStatus & _cluster & {
	parameter: _eks & {project: "team-a"}
	observed: output: {}
	expect: {
		healthy: true
		message: "Written: Argo CD connects when an Application deploys to it"
		details: {server: "https://ABCDEF.gr7.eu-west-1.eks.amazonaws.com", auth: "aws", project: "team-a"}
	}
}

"takes caData as base64 split over lines": test.#ComponentRender & _cluster & {
	parameter: {server: "https://10.0.0.1:6443", auth: "gcp", caData: "LS0tLS1C\nRUdJTi4uLg=="}
	expect: error?: _|_
}

"refuses caData that isn't base64": test.#ComponentRender & _cluster & {
	parameter: {server: "https://10.0.0.1:6443", auth: "gcp", caData: "-----BEGIN CERTIFICATE-----"}
	expect: error: =~"caData"
}
