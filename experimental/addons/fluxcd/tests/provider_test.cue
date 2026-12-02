import "vela/test"

_provider: {
	definition: "../crates/fluxcd/v1alpha1/definitions/provider"
	context: {name: "slack", namespace: "flux-system"}
}

"a Provider posting to a Slack channel, its webhook in a Secret": test.#ComponentRender & _provider & {
	parameter: {type: "slack", channel: "#flux", secretRef: "slack-webhook"}
	expect: output: {
		apiVersion: "notification.toolkit.fluxcd.io/v1"
		kind:       "Provider"
		metadata: name: "slack"
		spec: {
			type:    "slack"
			channel: "#flux"
			secretRef: name: "slack-webhook"
			address?:        _|_
			username?:       _|_
			certSecretRef?:  _|_
			proxySecretRef?: _|_
			timeout?:        _|_
			suspend?:        _|_
		}
	}
}

"a Provider setting commit statuses on GitHub, with the rest passed through": test.#ComponentRender & _provider & {
	parameter: {
		type:           "github"
		address:        "https://github.com/acme/platform"
		secretRef:      "github-token"
		username:       "flux"
		certSecretRef:  "corp-ca"
		proxySecretRef: "corp-proxy"
		timeout:        "30s"
		suspend:        true
	}
	expect: output: spec: {
		type:    "github"
		address: "https://github.com/acme/platform"
		secretRef: name: "github-token"
		username: "flux"
		certSecretRef: name: "corp-ca"
		proxySecretRef: name: "corp-proxy"
		timeout: "30s"
		suspend: true
	}
}

"a Provider refuses a type Flux doesn't know": test.#ComponentRender & _provider & {
	parameter: type: "email"
	expect: error: =~#"parameter.type"#
}

"a Provider refuses an address that isn't a URL": test.#ComponentRender & _provider & {
	parameter: {type: "generic", address: "hooks.example.com/flux"}
	expect: error: =~#"invalid value "hooks.example.com/flux""#
}

"a Provider has no status of its own, so it says where it sends": test.#ComponentStatus & _provider & {
	parameter: {type: "slack", channel: "#flux", secretRef: "slack-webhook"}
	observed: output: {}
	expect: {healthy: true, message: "Sends events to slack, channel #flux", details: {type: "slack", channel: "#flux"}}
}

"a suspended Provider says so": test.#ComponentStatus & _provider & {
	parameter: {type: "msteams", secretRef: "teams-webhook", suspend: true}
	observed: output: {}
	expect: {healthy: true, message: "Suspended: sends nothing to msteams", details: type: "msteams"}
}
