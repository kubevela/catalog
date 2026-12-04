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
	// +usage=Host path of the kubelet image credential provider config. EKS AL2023 nodes: /etc/eks/image-credential-provider/config.json.
	imageCredentialProviderConfig: *"" | string
	// +usage=Clients that connect to the shared database with a pod certificate, as namespace/serviceAccount=databaseUser.
	databaseClients: *["kagent/kagent-controller=kagent_owner_user", "kagent/kagent-controller=kagent_readwrite_user"] | [...string]
	// +usage=Image with openssl, used to generate the certificate authorities and signing keys.
	opensslImage: *"alpine/openssl:3.5.4" | string
	// +usage=Image with kubectl and jq, used by the bootstrap and database setup Jobs.
	kubectlImage: *"alpine/k8s:1.35.5" | string
}
