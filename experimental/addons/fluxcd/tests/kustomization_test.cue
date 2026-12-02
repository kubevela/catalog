import "vela/test"

_ks: {
	definition: "../crates/fluxcd/v1alpha1/definitions/kustomization"
	context: {name: "podinfo", namespace: "apps"}
}

"manifests from a Git branch, with a GitRepository of its own": test.#ComponentRender & _ks & {
	parameter: {git: url: "https://github.com/stefanprodan/podinfo", path: "./kustomize"}
	expect: {
		output: {
			apiVersion: "kustomize.toolkit.fluxcd.io/v1"
			kind:       "Kustomization"
			metadata: name: "podinfo"
			spec: {
				interval: "10m"
				sourceRef: {kind: "GitRepository", name: "podinfo", namespace?: _|_}
				path:  "./kustomize"
				prune: true
				wait:  false
				targetNamespace?: _|_
				suspend?:         _|_
				force?:           _|_
			}
		}
		outputs: source: {
			apiVersion: "source.toolkit.fluxcd.io/v1"
			kind:       "GitRepository"
			metadata: name: "podinfo"
			spec: {url: "https://github.com/stefanprodan/podinfo", interval: "10m", ref: {branch: "main"} @exact()}
		} @exact()
	}
}

"the most precise Git ref wins, as Flux reads them": test.#ComponentRender & _ks & {
	parameter: git: {url: "https://github.com/stefanprodan/podinfo", tag: "6.9.2", commit: "0123abcd", secretRef: "git-creds"}
	expect: outputs: source: spec: {ref: {commit: "0123abcd"} @exact(), secretRef: name: "git-creds"}
}

"a semver range of tags": test.#ComponentRender & _ks & {
	parameter: git: {url: "https://github.com/stefanprodan/podinfo", semver: "^6", tag: "6.0.0"}
	expect: outputs: source: spec: ref: {semver: "^6"} @exact()
}

"an OCI artifact of manifests": test.#ComponentRender & _ks & {
	parameter: oci: {url: "oci://ghcr.io/stefanprodan/manifests/podinfo", semver: "^6"}
	expect: {
		output: spec: sourceRef: {kind: "OCIRepository", name: "podinfo"}
		outputs: source: {
			apiVersion: "source.toolkit.fluxcd.io/v1"
			kind:       "OCIRepository"
			spec: {url: "oci://ghcr.io/stefanprodan/manifests/podinfo", ref: {semver: "^6"} @exact()}
		}
	}
}

"an OCI artifact defaults to latest": test.#ComponentRender & _ks & {
	parameter: oci: url: "oci://ghcr.io/stefanprodan/manifests/podinfo"
	expect: outputs: source: spec: ref: {tag: "latest"} @exact()
}

"a source you already have is named, and nothing else is made": test.#ComponentRender & _ks & {
	parameter: {sourceRef: {name: "platform", namespace: "flux-system"}, path: "./apps/podinfo"}
	expect: {
		output: spec: sourceRef: {kind: "GitRepository", name: "platform", namespace: "flux-system"}
		outputs: {} @exact()
	}
}

"substitutions, decryption and the rest pass through": test.#ComponentRender & _ks & {
	parameter: {
		git: url: "https://github.com/stefanprodan/podinfo"
		targetNamespace: "web"
		wait:            true
		timeout:         "5m"
		substitute: cluster: "prod"
		decryptionSecret: "sops-age"
		dependsOn: ["infra"]
		force:   true
		suspend: true
		prune:   false
	}
	expect: output: spec: {
		targetNamespace: "web"
		wait:            true
		timeout:         "5m"
		postBuild: substitute: cluster: "prod"
		decryption: {provider: "sops", secretRef: name: "sops-age"}
		dependsOn: [{name: "infra"}]
		force:   true
		suspend: true
		prune:   false
	}
}

"refuses two sources": test.#ComponentRender & _ks & {
	parameter: {git: url: "https://github.com/a/b", oci: url: "oci://ghcr.io/a/b"}
	expect: error: =~"give one of git, oci or sourceRef"
}

"refuses no source": test.#ComponentRender & _ks & {
	parameter: path: "./"
	expect: error: =~"give a git repository, an oci artifact, or a sourceRef"
}

"refuses a Git URL Flux can't clone": test.#ComponentRender & _ks & {
	parameter: git: url: "github.com/stefanprodan/podinfo"
	expect: error: =~#"invalid value "github.com/stefanprodan/podinfo""#
}

"healthy once Ready, with the revision it applied": test.#ComponentStatus & _ks & {
	parameter: git: url: "https://github.com/stefanprodan/podinfo"
	observed: {
		output: status: {
			conditions: [{type: "Ready", status: "True", reason: "ReconciliationSucceeded", message: "Applied revision: main@sha1:abc"}]
			lastAppliedRevision:   "main@sha1:abc"
			lastAttemptedRevision: "main@sha1:abc"
			inventory: entries: [{id: "a"}, {id: "b"}]
		}
		outputs: source: status: conditions: [{type: "Ready", status: "True"}]
	}
	expect: {
		healthy: true
		message: "Ready"
		details: {lastAppliedRevision: "main@sha1:abc", lastAttemptedRevision: "main@sha1:abc", objects: "2"}
	}
}

"not healthy while its source fails, saying why": test.#ComponentStatus & _ks & {
	parameter: git: url: "https://github.com/a/missing"
	observed: {
		output: status: conditions: [{type: "Ready", status: "False", reason: "ArtifactFailed"}]
		outputs: source: status: conditions: [{type: "Ready", status: "False", reason: "GitOperationFailed", message: "failed to checkout: repository not found"}]
	}
	expect: {healthy: false, message: "Source: failed to checkout: repository not found"}
}

"not healthy while the build fails, with Flux's message": test.#ComponentStatus & _ks & {
	parameter: sourceRef: name: "platform"
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "BuildFailed", message: "kustomization path not found"}]
	expect: {healthy: false, message: "kustomization path not found"}
}

"an ExternalArtifact from an ArtifactGenerator, as the source": test.#ComponentRender & _ks & {
	parameter: {sourceRef: {kind: "ExternalArtifact", name: "podinfo-prod"}, path: "./"}
	expect: {
		output: spec: sourceRef: {kind: "ExternalArtifact", name: "podinfo-prod"}
		outputs: {} @exact()
	}
}
