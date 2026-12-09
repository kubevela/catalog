import "vela/test"

_generator: {
	definition: "../crates/fluxcd/v1alpha1/definitions/artifact-generator"
	context: {name: "podinfo", namespace: "apps"}
}

"an ArtifactGenerator composing one artifact from two sources": test.#ComponentRender & _generator & {
	parameter: {
		sources: [
			{alias: "chart", kind: "GitRepository", name: "podinfo"},
			{alias: "env", kind: "OCIRepository", name: "settings", namespace: "flux-system"},
		]
		artifacts: [{
			name: "podinfo-prod"
			originRevision: "@chart"
			copy: [
				{from: "@chart/charts/podinfo/**", to: "@artifact/podinfo/"},
				{from: "@env/prod/values.yaml", to: "@artifact/podinfo/values.yaml", strategy: "Merge"},
			]
		}]
	}
	expect: output: {
		apiVersion: "source.extensions.fluxcd.io/v1beta1"
		kind:       "ArtifactGenerator"
		metadata: name: "podinfo"
		spec: {
			sources: [
				{alias: "chart", kind: "GitRepository", name: "podinfo", namespace?: _|_},
				{alias: "env", kind: "OCIRepository", name: "settings", namespace: "flux-system"},
			]
			artifacts: [{
				name: "podinfo-prod"
				originRevision: "@chart"
				revision?:      _|_
				copy: [
					{from: "@chart/charts/podinfo/**", to: "@artifact/podinfo/", strategy?: _|_, exclude?: _|_},
					{from: "@env/prod/values.yaml", to: "@artifact/podinfo/values.yaml", strategy: "Merge"},
				]
			}]
		}
	}
}

"an ArtifactGenerator copy may leave files out": test.#ComponentRender & _generator & {
	parameter: {
		sources: [{alias: "repo", kind: "GitRepository", name: "platform"}]
		artifacts: [{name: "apps", copy: [{from: "@repo/apps/**", to: "@artifact/", exclude: ["*.md"]}]}]
	}
	expect: output: spec: artifacts: [{copy: [{exclude: ["*.md"]}]}]
}

"an ArtifactGenerator refuses a copy from outside a source": test.#ComponentRender & _generator & {
	parameter: {
		sources: [{alias: "repo", kind: "GitRepository", name: "platform"}]
		artifacts: [{name: "apps", copy: [{from: "repo/apps/**", to: "@artifact/"}]}]
	}
	expect: error: =~#"invalid value "repo/apps/\*\*""#
}

"an ArtifactGenerator refuses a copy to outside the artifact": test.#ComponentRender & _generator & {
	parameter: {
		sources: [{alias: "repo", kind: "GitRepository", name: "platform"}]
		artifacts: [{name: "apps", copy: [{from: "@repo/apps/**", to: "/tmp/"}]}]
	}
	expect: error: =~#"invalid value "/tmp/""#
}

"an ArtifactGenerator refuses an alias Flux can't read": test.#ComponentRender & _generator & {
	parameter: {
		sources: [{alias: "My Repo", kind: "GitRepository", name: "platform"}]
		artifacts: [{name: "apps", copy: [{from: "@repo/apps/**", to: "@artifact/"}]}]
	}
	expect: error: =~#"invalid value "My Repo""#
}

"an ArtifactGenerator refuses a source kind it can't read": test.#ComponentRender & _generator & {
	parameter: {
		sources: [{alias: "repo", kind: "HelmRepository", name: "platform"}]
		artifacts: [{name: "apps", copy: [{from: "@repo/apps/**", to: "@artifact/"}]}]
	}
	expect: error: =~"HelmRepository"
}

"an ArtifactGenerator refuses no artifacts": test.#ComponentRender & _generator & {
	parameter: {sources: [{alias: "repo", kind: "GitRepository", name: "platform"}], artifacts: []}
	expect: error: =~"artifacts"
}

"an ArtifactGenerator is healthy once Ready, naming what it made": test.#ComponentStatus & _generator & {
	parameter: {
		sources: [{alias: "repo", kind: "GitRepository", name: "platform"}]
		artifacts: [{name: "apps", copy: [{from: "@repo/apps/**", to: "@artifact/"}]}]
	}
	observed: output: status: {
		conditions: [{type: "Ready", status: "True", reason: "Succeeded", message: "reconciliation succeeded, generated 2 artifact(s)"}]
		inventory: [
			{kind: "ExternalArtifact", name: "apps", namespace: "apps", digest: "sha256:abc", filename: "a.tar.gz"},
			{kind: "ExternalArtifact", name: "infra", namespace: "apps", digest: "sha256:def", filename: "b.tar.gz"},
			{kind: "Namespace", name: "web"},
		]
	}
	expect: {healthy: true, message: "Ready", details: artifacts: "apps, infra"}
}

"an ArtifactGenerator reports Stalled ahead of Ready's message": test.#ComponentStatus & _generator & {
	parameter: {
		sources: [{alias: "repo", kind: "GitRepository", name: "platform"}]
		artifacts: [{name: "apps", copy: [{from: "@repo/apps/**", to: "@artifact/"}]}]
	}
	observed: output: status: conditions: [
		{type: "Ready", status: "False", reason: "ValidationFailed", message: "validation failed"},
		{type: "Stalled", status: "True", reason: "ValidationFailed", message: "duplicate artifact name apps"},
	]
	expect: {healthy: false, message: "Stalled: duplicate artifact name apps"}
}

"an ArtifactGenerator says why it isn't Ready": test.#ComponentStatus & _generator & {
	parameter: {
		sources: [{alias: "repo", kind: "GitRepository", name: "platform"}]
		artifacts: [{name: "apps", copy: [{from: "@repo/apps/**", to: "@artifact/"}]}]
	}
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "SourceFetchFailed", message: "source 'platform' is not ready"}]
	expect: {healthy: false, message: "source 'platform' is not ready"}
}
