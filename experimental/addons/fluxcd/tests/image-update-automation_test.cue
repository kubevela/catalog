import "vela/test"

_automation: {
	definition: "../crates/fluxcd/v1alpha1/definitions/image-update-automation"
	context: {name: "apps", namespace: "flux-system"}
}

"an ImageUpdateAutomation committing to the source's branch": test.#ComponentRender & _automation & {
	parameter: sourceRef: name: "platform"
	expect: output: {
		apiVersion: "image.toolkit.fluxcd.io/v1"
		kind:       "ImageUpdateAutomation"
		metadata: name: "apps"
		spec: {
			interval: "30m"
			sourceRef: {kind: "GitRepository", name: "platform"} @exact()
			git: {
				commit: {author: {name: "fluxcdbot", email: "fluxcdbot@users.noreply.github.com"} @exact()} @exact()
				checkout?: _|_
				push?:     _|_
			}
			update: {strategy: "Setters", path: "./"} @exact()
			policySelector?: _|_
			suspend?:        _|_
		}
	}
}

"an ImageUpdateAutomation checking out one branch and pushing to another, signed, with its own message": test.#ComponentRender & _automation & {
	parameter: {
		sourceRef: {name: "platform", namespace: "flux-system"}
		checkoutBranch: "main"
		pushBranch:     "image-updates"
		author: {name: "Flux", email: "flux@example.com"}
		messageTemplate: "Update images\n\n{{ range .Changed.Changes }}{{ .OldValue }} -> {{ .NewValue }}\n{{ end }}"
		signingKey: secretRef: "flux-gpg"
		path: "./clusters/prod"
		policySelector: env: "prod"
		interval: "5m"
		suspend:  true
	}
	expect: output: spec: {
		interval: "5m"
		sourceRef: {kind: "GitRepository", name: "platform", namespace: "flux-system"}
		git: {
			checkout: ref: {branch: "main"} @exact()
			commit: {
				author: {name: "Flux", email: "flux@example.com"}
				messageTemplate: "Update images\n\n{{ range .Changed.Changes }}{{ .OldValue }} -> {{ .NewValue }}\n{{ end }}"
				signingKey: {type: "gpg", secretRef: name: "flux-gpg"} @exact()
			}
			push: {branch: "image-updates"} @exact()
		}
		update: {strategy: "Setters", path: "./clusters/prod"}
		policySelector: matchLabels: env: "prod"
		suspend: true
	}
}

"an ImageUpdateAutomation pushing by refspec, as for a pull request branch": test.#ComponentRender & _automation & {
	parameter: {sourceRef: name: "platform", refspec: "refs/heads/main:refs/heads/auto/images"}
	expect: output: spec: git: push: {refspec: "refs/heads/main:refs/heads/auto/images"} @exact()
}

"an ImageUpdateAutomation refuses a force-push refspec": test.#ComponentRender & _automation & {
	parameter: {sourceRef: name: "platform", refspec: "+refs/heads/main:refs/heads/x"}
	expect: error: =~#"invalid value "\+refs/heads/main:refs/heads/x""#
}

"an ImageUpdateAutomation refuses an author without an email": test.#ComponentRender & _automation & {
	parameter: {sourceRef: name: "platform", author: email: "not-an-email"}
	expect: error: =~#"invalid value "not-an-email""#
}

"an ImageUpdateAutomation is healthy once Ready, with its last push": test.#ComponentStatus & _automation & {
	parameter: sourceRef: name: "platform"
	observed: output: status: {
		conditions: [{type: "Ready", status: "True", reason: "Succeeded", message: "repository up-to-date"}]
		lastPushCommit:        "0123abcd"
		lastPushTime:          "2026-11-30T10:00:00Z"
		lastAutomationRunTime: "2026-11-30T10:30:00Z"
	}
	expect: {healthy: true, message: "Ready", details: {lastPushCommit: "0123abcd", lastPushTime: "2026-11-30T10:00:00Z", lastRun: "2026-11-30T10:30:00Z"}}
}

"an ImageUpdateAutomation says why it isn't Ready": test.#ComponentStatus & _automation & {
	parameter: sourceRef: name: "platform"
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "GitOperationFailed", message: "failed to push: authentication required"}]
	expect: {healthy: false, message: "failed to push: authentication required"}
}

"an ImageUpdateAutomation waits for Flux before it reports": test.#ComponentStatus & _automation & {
	parameter: sourceRef: name: "platform"
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for Flux"}
}
