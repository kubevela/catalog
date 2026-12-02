"image-update-automation": {
	type:        "component"
	description: "Flux writing the tags its ImagePolicies pick into the manifests in a Git repository, and committing and pushing the change."
	attributes: {
		workload: {
			definition: {
				apiVersion: "image.toolkit.fluxcd.io/v1"
				kind:       "ImageUpdateAutomation"
			}
			type: "imageupdateautomations.image.toolkit.fluxcd.io"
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
				if context.output.status.lastPushCommit != _|_ {lastPushCommit: context.output.status.lastPushCommit}
				if context.output.status.lastPushTime != _|_ {lastPushTime: context.output.status.lastPushTime}
				if context.output.status.lastAutomationRunTime != _|_ {lastRun: context.output.status.lastAutomationRunTime}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "image.toolkit.fluxcd.io/v1"
		kind:       "ImageUpdateAutomation"
		metadata: name: context.name
		spec: {
			interval: parameter.interval
			sourceRef: {
				kind: "GitRepository"
				name: parameter.sourceRef.name
				if parameter.sourceRef.namespace != _|_ {namespace: parameter.sourceRef.namespace}
			}
			git: {
				if parameter.checkoutBranch != _|_ {checkout: ref: branch: parameter.checkoutBranch}
				commit: {
					author: {name: parameter.author.name, email: parameter.author.email}
					if parameter.messageTemplate != _|_ {messageTemplate: parameter.messageTemplate}
					if parameter.signingKey != _|_ {
						signingKey: {type: parameter.signingKey.type, secretRef: name: parameter.signingKey.secretRef}
					}
				}
				if parameter.pushBranch != _|_ || parameter.refspec != _|_ {
					push: {
						if parameter.pushBranch != _|_ {branch: parameter.pushBranch}
						if parameter.refspec != _|_ {refspec: parameter.refspec}
					}
				}
			}
			update: {strategy: "Setters", path: parameter.path}
			if parameter.policySelector != _|_ {policySelector: matchLabels: parameter.policySelector}
			if parameter.suspend {suspend: true}
		}
	}

	parameter: {
		// +usage=The GitRepository to commit to. Its Secret needs write access
		// +ui:label=Git Repository
		sourceRef: {
			// +usage=Name of the GitRepository
			// +ui:label=Name
			name: string
			// +usage=Namespace of the GitRepository. Default: the component's
			// +ui:label=Namespace
			namespace?: string
		}
		// +usage=Branch to check out and update. Default: the GitRepository's
		// +ui:label=Checkout Branch
		checkoutBranch?: string
		// +usage=Branch to push the commit to, created if missing. Default: the branch checked out
		// +ui:label=Push Branch
		pushBranch?: string
		// +usage=Git refspec to push as well, such as refs/heads/main:refs/heads/auto/images. A force push (+) is refused
		// +ui:advanced
		// +ui:label=Refspec
		refspec?: =~"^[^+:]"
		// +usage=Directory in the repository whose manifests Flux updates, by their image policy markers
		// +ui:label=Path
		// +ui:placeholder=./clusters/prod
		path: *"./" | string
		// +usage=Who the commits are from
		// +ui:label=Author
		author: {
			// +usage=Author name
			// +ui:label=Name
			name: *"fluxcdbot" | string
			// +usage=Author email
			// +ui:label=Email
			email: *"fluxcdbot@users.noreply.github.com" | =~"^[^@ ]+@[^@ ]+$"
		}
		// +usage=Commit message, a Go template over .Changed, such as {{ range .Changed.Changes }}{{ .NewValue }}{{ end }}. Default: Flux's
		// +ui:advanced
		// +ui:label=Message Template
		messageTemplate?: string
		// +usage=Sign the commits with a key from a Secret
		// +ui:advanced
		// +ui:label=Signing Key
		signingKey?: {
			// +usage=Secret in the component's namespace with the key: git.asc and an optional passphrase for gpg, identity and an optional password for ssh
			// +ui:label=Secret
			secretRef: string
			// +usage=Kind of key: gpg or ssh
			// +ui:label=Type
			type: *"gpg" | "ssh"
		}
		// +usage=Labels of the ImagePolicies to apply. Default: every ImagePolicy in the component's namespace
		// +ui:advanced
		// +ui:label=Policy Selector
		policySelector?: [string]: string
		// +usage=How often Flux checks for new tags to write, such as 30m
		// +ui:label=Interval
		// +ui:placeholder=30m
		interval: *"30m" | =~"^([0-9]+(\\.[0-9]+)?(h|m|s|ms))+$"
		// +usage=Stop updating the repository
		// +ui:advanced
		// +ui:label=Suspend
		suspend: *false | bool
	}
}
