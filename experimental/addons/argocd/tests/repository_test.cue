import "vela/test"

_repo: {
	definition: "../crates/argocd/v1alpha1/definitions/repository"
	context: {name: "config", namespace: "team-a"}
}

"a Git repository: Argo CD's repository Secret, with no credentials in it": test.#ComponentRender & _repo & {
	parameter: url: "https://github.com/my-org/config"
	expect: output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {name: "config", namespace: "argocd", labels: "argocd.argoproj.io/secret-type": "repository"}
		stringData: {
			url:                       "https://github.com/my-org/config"
			type:                      "git"
			name:                      "config"
			project?:                  _|_
			proxy?:                    _|_
			noProxy?:                  _|_
			insecure?:                 _|_
			useAzureWorkloadIdentity?: _|_
			username?:                 _|_
			password?:                 _|_
			sshPrivateKey?:            _|_
			githubAppPrivateKey?:      _|_
		}
		data?: _|_
	}
}

"a Helm repository for one project, through a proxy": test.#ComponentRender & _repo & {
	parameter: {
		url:           "https://stefanprodan.github.io/podinfo"
		type:          "helm"
		name:          "podinfo"
		project:       "team-a"
		proxy:         "http://proxy.internal:3128"
		noProxy:       ".internal"
		insecure:      true
		argoNamespace: "argo"
	}
	expect: output: {
		metadata: namespace: "argo"
		stringData: {url: "https://stefanprodan.github.io/podinfo", type: "helm", name: "podinfo", project: "team-a", proxy: "http://proxy.internal:3128", noProxy: ".internal", insecure: "true"}
	}
}

"an OCI registry signed in to as Argo CD's Azure workload identity": test.#ComponentRender & _repo & {
	parameter: {url: "oci://myregistry.azurecr.io/charts", type: "oci", azureWorkloadIdentity: true}
	expect: output: stringData: {url: "oci://myregistry.azurecr.io/charts", type: "oci", useAzureWorkloadIdentity: "true"}
}

"an SSH Git URL": test.#ComponentRender & _repo & {
	parameter: url: "git@github.com:my-org/config.git"
	expect: output: stringData: {url: "git@github.com:my-org/config.git", type: "git"}
}

"refuses an oci:// URL that is not type oci": test.#ComponentRender & _repo & {
	parameter: url: "oci://ghcr.io/my-org/charts"
	expect: error: =~"an oci:// url is type oci"
}

"refuses type oci without an oci:// URL": test.#ComponentRender & _repo & {
	parameter: {url: "https://ghcr.io/my-org/charts", type: "oci"}
	expect: error: =~"an oci repository's url starts oci://"
}

"refuses a helm repository over SSH": test.#ComponentRender & _repo & {
	parameter: {url: "ssh://git@github.com/my-org/charts", type: "helm"}
	expect: error: =~"a helm repository's url starts https://"
}

"refuses an unknown type": test.#ComponentRender & _repo & {
	parameter: {url: "https://github.com/my-org/config", type: "svn"}
	expect: error: =~"svn"
}

"refuses a URL with no scheme": test.#ComponentRender & _repo & {
	parameter: url: "github.com/my-org/config"
	expect: error: =~"github.com/my-org/config"
}

"healthy once written, naming the repository": test.#ComponentStatus & _repo & {
	parameter: {url: "https://stefanprodan.github.io/podinfo", type: "helm", project: "team-a"}
	observed: output: {}
	expect: {
		healthy: true
		message: "Written: Argo CD connects when an Application syncs from it"
		details: {url: "https://stefanprodan.github.io/podinfo", type: "helm", project: "team-a"}
	}
}

"names a Git repository by default": test.#ComponentStatus & _repo & {
	parameter: url: "https://github.com/my-org/config"
	observed: output: {}
	expect: details: {url: "https://github.com/my-org/config", type: "git", project?: _|_}
}
