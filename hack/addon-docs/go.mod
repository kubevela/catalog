module github.com/kubevela/catalog/hack/addon-docs

go 1.27.1

// Set by pin-kubevela.sh: KubeVela's newest tag (including pre-releases), and its replace block.
require github.com/oam-dev/kubevela v1.12.0-alpha.4

replace (
	cloud.google.com/go => cloud.google.com/go v0.100.2
	github.com/distribution/distribution/v3 => github.com/distribution/distribution/v3 v3.1.2
	github.com/docker/docker-credential-helpers => github.com/docker/docker-credential-helpers v0.7.0
	github.com/go-kit/kit => github.com/go-kit/kit v0.12.0
	github.com/moby/sys/user => github.com/moby/sys/user v0.4.1
	github.com/sigstore/timestamp-authority/v2 => github.com/sigstore/timestamp-authority/v2 v2.1.4
	github.com/wercker/stern => github.com/oam-dev/stern v1.13.3-0.20261007155744-2c166cd8b945
	sigs.k8s.io/apiserver-network-proxy/konnectivity-client => sigs.k8s.io/apiserver-network-proxy/konnectivity-client v0.0.36
)
