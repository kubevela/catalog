"artifact-generator": {
	type:        "component"
	description: "Artifacts composed from files in other Flux sources by the source watcher: ExternalArtifacts, for Kustomizations or HelmReleases to take by sourceRef."
	attributes: {
		workload: {
			definition: {
				apiVersion: "source.extensions.fluxcd.io/v1beta1"
				kind:       "ArtifactGenerator"
			}
			type: "artifactgenerators.source.extensions.fluxcd.io"
		}
		status: {
			healthPolicy: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				isHealth: len([for c in _ready if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_conditions: [if context.output.status.conditions != _|_ for c in context.output.status.conditions {c}]
				_ready: [for c in _conditions if c.type == "Ready" {c}]
				_stalled: [for c in _conditions if c.type == "Stalled" if c.status == "True" {c}]
				message: [
					for c in _ready if c.status == "True" {"Ready"},
					for c in _stalled if c.message != _|_ if c.message != "" {"Stalled: \(c.message)"},
					for c in _stalled if c.reason != _|_ {"Stalled: \(c.reason)"},
					for c in _ready if c.message != _|_ if c.message != "" {c.message},
					for c in _ready if c.reason != _|_ {c.reason},
					"Waiting for Flux",
				][0]
				"""#
			details: #"""
				import "strings"

				if context.output.status.inventory != _|_ {
					artifacts: strings.Join([for e in context.output.status.inventory if e.kind == "ExternalArtifact" {e.name}], ", ")
				}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "source.extensions.fluxcd.io/v1beta1"
		kind:       "ArtifactGenerator"
		metadata: name: context.name
		spec: {
			sources: [for s in parameter.sources {
				alias: s.alias
				kind:  s.kind
				name:  s.name
				if s.namespace != _|_ {namespace: s.namespace}
			}]
			artifacts: [for a in parameter.artifacts {
				name: a.name
				if a.revision != _|_ {revision: a.revision}
				if a.originRevision != _|_ {originRevision: a.originRevision}
				copy: [for c in a.copy {
					from: c.from
					to:   c.to
					if c.exclude != _|_ {exclude: c.exclude}
					if c.strategy != _|_ {strategy: c.strategy}
				}]
			}]
		}
	}

	parameter: {
		// +usage=The Flux sources to take files from, each under an alias the copies name
		// +ui:label=Sources
		// +ui:rowKey=alias
		// +ui:itemLabel=alias
		sources: [...{
			// +usage=Name the copies use for this source, as @alias
			// +ui:label=Alias
			// +ui:placeholder=repo
			alias: =~"^[a-z0-9]([a-z0-9_-]*[a-z0-9])?$"
			// +usage=Kind of the source
			// +ui:label=Kind
			kind: *"GitRepository" | "OCIRepository" | "Bucket" | "HelmChart" | "ExternalArtifact"
			// +usage=Name of the source
			// +ui:label=Name
			name: string
			// +usage=Namespace of the source. Default: the component's
			// +ui:label=Namespace
			namespace?: string
		}] & [_, ...]
		// +usage=The artifacts to make, each an ExternalArtifact of that name in the component's namespace
		// +ui:label=Artifacts
		// +ui:rowKey=name
		// +ui:itemLabel=name
		artifacts: [...{
			// +usage=Name of the ExternalArtifact, for a Kustomization's or HelmRelease's sourceRef
			// +ui:label=Name
			name: string
			// +usage=Files to copy into the artifact, in order
			// +ui:label=Copy
			copy: [...{
				// +usage=What to copy: @alias/ then a path or glob in that source, such as @repo/apps/**
				// +ui:label=From
				// +ui:placeholder=@repo/apps/**
				from: =~"^@[a-z0-9]([a-z0-9_-]*[a-z0-9])?/"
				// +usage=Where it goes: @artifact/ then a path, such as @artifact/apps/
				// +ui:label=To
				// +ui:placeholder=@artifact/
				to: =~"^@artifact/"
				// +usage=Globs of files to leave out
				// +ui:label=Exclude
				exclude?: [...string]
				// +usage=How a file lands on one already there: Overwrite replaces it, Merge merges YAML, Extract unpacks a tarball. Default: Overwrite
				// +ui:label=Strategy
				strategy?: "Overwrite" | "Merge" | "Extract"
			}] & [_, ...]
			// +usage=Source whose revision the artifact takes as its own, as @alias. Default: a digest of the artifact's contents
			// +ui:advanced
			// +ui:label=Revision
			revision?: =~"^@[a-z0-9]([a-z0-9_-]*[a-z0-9])?$"
			// +usage=Source whose revision the artifact records as its origin, as @alias, for commit statuses on a Git host
			// +ui:advanced
			// +ui:label=Origin Revision
			originRevision?: =~"^@[a-z0-9]([a-z0-9_-]*[a-z0-9])?$"
		}] & [_, ...]
	}
}
