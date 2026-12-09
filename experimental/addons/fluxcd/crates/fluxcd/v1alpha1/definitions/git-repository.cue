"git-repository": {
	type:        "component"
	description: "A Git repository Flux pulls, for several Kustomizations or HelmReleases to share by sourceRef."
	attributes: {
		workload: {
			definition: {
				apiVersion: "source.toolkit.fluxcd.io/v1"
				kind:       "GitRepository"
			}
			type: "gitrepositories.source.toolkit.fluxcd.io"
		}
		status: {
			healthPolicy: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				isHealth: len([for c in _ready if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				message: [
					for c in _ready if c.status == "True" {"Ready"},
					for c in _ready if c.message != _|_ if c.message != "" {c.message},
					for c in _ready if c.reason != _|_ {c.reason},
					"Waiting for Flux",
				][0]
				"""#
			details: #"""
				if context.output.status.artifact.revision != _|_ {revision: context.output.status.artifact.revision}
				if context.output.status.artifact.lastUpdateTime != _|_ {updated: context.output.status.artifact.lastUpdateTime}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "source.toolkit.fluxcd.io/v1"
		kind:       "GitRepository"
		metadata: name: context.name
		spec: {
			url:      parameter.url
			interval: parameter.interval
			// One ref: the most precise one given, as Flux would read them.
			ref: [
				if parameter.commit != _|_ {{commit: parameter.commit}},
				if parameter.semver != _|_ {{semver: parameter.semver}},
				if parameter.tag != _|_ {{tag: parameter.tag}},
				{branch: parameter.branch},
			][0]
			if parameter.secretRef != _|_ {secretRef: name: parameter.secretRef}
			if parameter.ignore != _|_ {ignore: parameter.ignore}
		}
	}

	parameter: {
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
		// +usage=How often Flux pulls the repository, such as 5m
		// +ui:label=Interval
		// +ui:placeholder=5m
		interval: *"5m" | =~"^([0-9]+(\\.[0-9]+)?(h|m|s|ms))+$"
		// +usage=Paths to leave out of the artifact, in .gitignore format
		// +ui:advanced
		// +ui:label=Ignore
		ignore?: string
	}
}
