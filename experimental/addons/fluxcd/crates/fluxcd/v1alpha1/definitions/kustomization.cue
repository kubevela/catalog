kustomization: {
	type:        "component"
	description: "Manifests from a Git repository or OCI artifact applied and kept in sync by Flux: a Kustomization, from a source it adds or one you already have."
	attributes: {
		workload: {
			definition: {
				apiVersion: "kustomize.toolkit.fluxcd.io/v1"
				kind:       "Kustomization"
			}
			type: "kustomizations.kustomize.toolkit.fluxcd.io"
		}
		status: {
			healthPolicy: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				isHealth: len([for c in _ready if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				_source: [if context.outputs.source.status.conditions != _|_ for c in context.outputs.source.status.conditions if c.type == "Ready" if c.status == "False" {c}]
				message: [
					for c in _source if c.message != _|_ {"Source: \(c.message)"},
					for c in _ready if c.status == "True" {"Ready"},
					for c in _ready if c.message != _|_ if c.message != "" {c.message},
					for c in _ready if c.reason != _|_ {c.reason},
					"Waiting for Flux",
				][0]
				"""#
			details: #"""
				if context.output.status.lastAppliedRevision != _|_ {lastAppliedRevision: context.output.status.lastAppliedRevision}
				if context.output.status.lastAttemptedRevision != _|_ {lastAttemptedRevision: context.output.status.lastAttemptedRevision}
				if context.output.status.inventory.entries != _|_ {objects: "\(len(context.output.status.inventory.entries))"}
				"""#
		}
	}
}

template: {
	_kind: [
		if parameter.git != _|_ {"GitRepository"},
		if parameter.oci != _|_ {"OCIRepository"},
		if parameter.sourceRef != _|_ {parameter.sourceRef.kind},
		"GitRepository",
	][0]

	output: {
		apiVersion: "kustomize.toolkit.fluxcd.io/v1"
		kind:       "Kustomization"
		metadata: name: context.name
		spec: {
			interval: parameter.interval
			sourceRef: {
				kind: _kind
				if parameter.sourceRef == _|_ {name: context.name}
				if parameter.sourceRef != _|_ {
					name: parameter.sourceRef.name
					if parameter.sourceRef.namespace != _|_ {namespace: parameter.sourceRef.namespace}
				}
			}
			path:  parameter.path
			prune: parameter.prune
			wait:  parameter.wait
			if parameter.targetNamespace != _|_ {targetNamespace: parameter.targetNamespace}
			if parameter.timeout != _|_ {timeout: parameter.timeout}
			if parameter.suspend {suspend: true}
			if parameter.force {force: true}
			if parameter.dependsOn != _|_ {dependsOn: [for d in parameter.dependsOn {name: d}]}
			if parameter.substitute != _|_ {postBuild: substitute: parameter.substitute}
			if parameter.decryptionSecret != _|_ {decryption: {provider: "sops", secretRef: name: parameter.decryptionSecret}}
		}
	}

	outputs: {
		if parameter.git != _|_ {
			source: {
				apiVersion: "source.toolkit.fluxcd.io/v1"
				kind:       "GitRepository"
				metadata: name: context.name
				spec: {
					url:      parameter.git.url
					interval: parameter.interval
					ref:      _gitRef
					if parameter.git.secretRef != _|_ {secretRef: name: parameter.git.secretRef}
				}
			}
		}
		if parameter.oci != _|_ {
			source: {
				apiVersion: "source.toolkit.fluxcd.io/v1"
				kind:       "OCIRepository"
				metadata: name: context.name
				spec: {
					url:      parameter.oci.url
					interval: parameter.interval
					ref: [
						if parameter.oci.digest != _|_ {{digest: parameter.oci.digest}},
						if parameter.oci.semver != _|_ {{semver: parameter.oci.semver}},
						{tag: parameter.oci.tag},
					][0]
					if parameter.oci.secretRef != _|_ {secretRef: name: parameter.oci.secretRef}
				}
			}
		}
	}

	// One ref: the most precise one given, as Flux would read them.
	_gitRef: [
		if parameter.git.commit != _|_ {{commit: parameter.git.commit}},
		if parameter.git.semver != _|_ {{semver: parameter.git.semver}},
		if parameter.git.tag != _|_ {{tag: parameter.git.tag}},
		{branch: parameter.git.branch},
	][0]

	errs: [
		if len([if parameter.git != _|_ {1}, if parameter.oci != _|_ {1}, if parameter.sourceRef != _|_ {1}]) > 1 {"give one of git, oci or sourceRef"},
		if parameter.git == _|_ && parameter.oci == _|_ && parameter.sourceRef == _|_ {"give a git repository, an oci artifact, or a sourceRef to a Flux source you already have"},
	]

	parameter: {
		// +usage=A Git repository for Flux to pull, as a source of the component's own
		// +ui:label=Git
		git?: {
			// +usage=Repository URL, https:// or ssh://
			// +ui:label=URL
			// +ui:placeholder=https://github.com/stefanprodan/podinfo
			url: =~"^(https?|ssh)://.+"
			// +usage=Branch to follow, when no tag, semver or commit is given
			// +ui:label=Branch
			branch: *"main" | string
			// +usage=Tag to check out
			// +ui:label=Tag
			tag?: string
			// +usage=Semver range of tags to follow, such as ^1
			// +ui:label=Semver
			semver?: string
			// +usage=Commit to check out, ahead of every other ref
			// +ui:label=Commit
			commit?: string
			// +usage=Secret in the component's namespace with the credentials: username and password, or an SSH identity and known_hosts
			// +ui:label=Secret
			// +ui:type=SecretSelect
			secretRef?: string
		}
		// +usage=An OCI artifact of manifests for Flux to pull, as a source of the component's own
		// +ui:label=OCI
		oci?: {
			// +usage=Artifact URL
			// +ui:label=URL
			// +ui:placeholder=oci://ghcr.io/stefanprodan/manifests/podinfo
			url: =~"^oci://.+"
			// +usage=Tag to pull, when no semver or digest is given
			// +ui:label=Tag
			tag: *"latest" | string
			// +usage=Semver range of tags to follow, such as ^6
			// +ui:label=Semver
			semver?: string
			// +usage=Digest to pull, ahead of tag and semver
			// +ui:label=Digest
			digest?: =~"^sha256:[a-f0-9]{64}$"
			// +usage=Secret in the component's namespace with a docker config for the registry. An image-registry Config makes one
			// +ui:label=Secret
			// +ui:optionsFrom=configs:image-registry
			secretRef?: string
		}
		// +usage=A Flux source already in the cluster, instead of git or oci
		// +ui:label=Source
		sourceRef?: {
			// +usage=Kind of the source. An ExternalArtifact is one an ArtifactGenerator made
			// +ui:label=Kind
			kind: *"GitRepository" | "OCIRepository" | "Bucket" | "ExternalArtifact"
			// +usage=Name of the source
			// +ui:label=Name
			name: string
			// +usage=Namespace of the source. Default: the component's
			// +ui:label=Namespace
			namespace?: string
		}
		// +usage=Directory in the source holding a kustomization.yaml or plain manifests
		// +ui:label=Path
		// +ui:placeholder=./kustomize
		path: *"./" | string
		// +usage=How often Flux pulls the source and corrects drift, such as 10m or 1h
		// +ui:label=Interval
		// +ui:placeholder=10m
		interval: *"10m" | =~"^([0-9]+(\\.[0-9]+)?(h|m|s|ms))+$"
		// +usage=Delete objects that leave the source
		// +ui:label=Prune
		prune: *true | bool
		// +usage=Become ready only once every applied object is ready
		// +ui:label=Wait
		wait: *false | bool
		// +usage=Namespace to put every namespaced object in, overriding the manifests'
		// +ui:label=Target Namespace
		targetNamespace?: string
		// +usage=How long applying and waiting may take, such as 5m. Default: the interval
		// +ui:advanced
		// +ui:label=Timeout
		timeout?: =~"^([0-9]+(\\.[0-9]+)?(h|m|s|ms))+$"
		// +usage=Variables substituted for ${name} in the manifests after the build
		// +ui:advanced
		// +ui:label=Substitute
		substitute?: [string]: string
		// +usage=Secret in the component's namespace with the keys to decrypt SOPS-encrypted manifests
		// +ui:advanced
		// +ui:label=Decryption Secret
		// +ui:type=SecretSelect
		decryptionSecret?: string
		// +usage=Other Kustomizations in the component's namespace that must be ready first
		// +ui:advanced
		// +ui:label=Depends On
		dependsOn?: [...string]
		// +usage=Recreate an object whose immutable fields changed, instead of failing
		// +ui:advanced
		// +ui:label=Force
		force: *false | bool
		// +usage=Stop reconciling, leaving the applied objects as they are
		// +ui:advanced
		// +ui:label=Suspend
		suspend: *false | bool
	}
}
