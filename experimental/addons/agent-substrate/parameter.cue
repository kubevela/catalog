parameter: {
	// +usage=OCI repository that hosts the Substrate Helm charts.
	chartRepo: *"oci://ghcr.io/kagent-dev/substrate/helm" | string
	// +usage=Version of the Substrate charts (substrate-crds, substrate-podcert, substrate-atelet, substrate).
	chartVersion: *"1.0.0" | string
	// +usage=Principals that own the install and may create atespaces. The kagent controller needs this.
	bootstrapOwners: *["spiffe://cluster.local/ns/kagent/sa/kagent-controller", "system:serviceaccount:ate-system:ate-client"] | [...string]
	// +usage=SPIFFE IDs allowed to send traffic to actors through the router.
	ingressAllowedSPIFFEIDs: *["spiffe://cluster.local/ns/kagent/sa/kagent-controller"] | [...string]
	// +usage=Namespaces whose Secrets an atespace's actors may be given by the Kubernetes credential provider.
	credentialNamespaces: *[{atespace: "kagent", allowedNamespaces: ["kagent"]}] | [...{atespace: string, allowedNamespaces: [...string]}]
	// +usage=Host directory with the node's kubelet image credential provider binaries. Set it together with imageCredentialProviderConfig so atelet can pull actor and skill images from a private registry. EKS AL2023 nodes: /etc/eks/image-credential-provider. Leave empty on nodes without a provider, such as Kind.
	imageCredentialProviderBinDir: *"" | string
	// +usage=Host path of the kubelet image credential provider config. EKS AL2023 nodes: /etc/eks/image-credential-provider/config.json. Set both or neither.
	imageCredentialProviderConfig: *"" | string
	// +usage=Clients that connect to the shared database with a pod certificate, as namespace/serviceAccount=databaseUser. This parameter accepts only kagent_owner_user and kagent_readwrite_user: Substrate's own users get their certificates from the substrate chart.
	databaseClients: *["kagent/kagent-controller=kagent_owner_user", "kagent/kagent-controller=kagent_readwrite_user"] | [...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?/[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*=(kagent_owner_user|kagent_readwrite_user)$"]
	// +usage=Image with openssl, used to generate the certificate authorities and signing keys.
	opensslImage: *"alpine/openssl:3.5.4@sha256:42c7389ef077aed0eb4e96d0abbd094083d701bbaff1313073b061c0c9cd8278" | string
	// +usage=Image with kubectl and jq, used by the bootstrap and database setup Jobs. kubectl 1.36 is within the supported version skew of Kubernetes 1.35 to 1.37.
	kubectlImage: *"alpine/k8s:1.36.7@sha256:43858221294d9744b8782bd5f7b11da782e9f635d3a7e07738800f8482a5a757" | string
}
