provider: {
	type:        "component"
	description: "Where Flux sends events: a chat, an incident tool, a generic webhook, or commit statuses on a Git host. Alerts name it."
	attributes: {
		workload: {
			definition: {
				apiVersion: "notification.toolkit.fluxcd.io/v1"
				kind:       "Provider"
			}
			type: "providers.notification.toolkit.fluxcd.io"
		}
		// Flux sets no status on a Provider: it is used as written, so the message and details say where it sends.
		status: {
			customStatus: #"""
				_type: context.output.spec.type
				_to: [if context.output.spec.channel != _|_ {"\(_type), channel \(context.output.spec.channel)"}, _type][0]
				message: [if (context.output.spec.suspend & true) != _|_ {"Suspended: sends nothing to \(_type)"}, "Sends events to \(_to)"][0]
				"""#
			details: #"""
				type: context.output.spec.type
				if context.output.spec.channel != _|_ {channel: context.output.spec.channel}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "notification.toolkit.fluxcd.io/v1"
		kind:       "Provider"
		metadata: name: context.name
		spec: {
			type: parameter.type
			if parameter.channel != _|_ {channel: parameter.channel}
			if parameter.address != _|_ {address: parameter.address}
			if parameter.username != _|_ {username: parameter.username}
			if parameter.secretRef != _|_ {secretRef: name: parameter.secretRef}
			if parameter.certSecretRef != _|_ {certSecretRef: name: parameter.certSecretRef}
			if parameter.proxySecretRef != _|_ {proxySecretRef: name: parameter.proxySecretRef}
			if parameter.timeout != _|_ {timeout: parameter.timeout}
			if parameter.suspend {suspend: true}
		}
	}

	parameter: {
		// +usage=Where to send: a chat (slack, msteams, discord, googlechat, ...), an incident or metrics tool (pagerduty, opsgenie, alertmanager, datadog, grafana, ...), a generic webhook, or commit statuses and comments on a Git host (github, gitlab, gitea, bitbucket, azuredevops, ...)
		// +ui:label=Type
		type: "slack" | "discord" | "msteams" | "rocket" | "generic" | "generic-hmac" | "github" | "gitlab" | "gitea" | "giteapullrequestcomment" | "bitbucketserver" | "bitbucket" | "azuredevops" | "googlechat" | "googlepubsub" | "webex" | "sentry" | "azureeventhub" | "telegram" | "lark" | "matrix" | "opsgenie" | "alertmanager" | "grafana" | "githubdispatch" | "githubpullrequestcomment" | "gitlabmergerequestcomment" | "pagerduty" | "datadog" | "nats" | "zulip" | "otel" | "zoom" | "incident.io" | "mastodon"
		// +usage=Channel, room or topic to post to, where the type has one
		// +ui:label=Channel
		// +ui:placeholder=#flux
		channel?: string
		// +usage=Address to send to, such as a webhook URL or a Git repository's URL for commit statuses. Keep a URL holding a token in the Secret instead, under the address key
		// +ui:label=Address
		address?: =~"^[a-z][a-z0-9+.-]*://.+"
		// +usage=Name to post as, where the type has one
		// +ui:advanced
		// +ui:label=Username
		username?: string
		// +usage=Secret in the component's namespace with the credentials: a token key, or an address key holding a URL with a token in it
		// +ui:label=Secret
		// +ui:type=SecretSelect
		secretRef?: string
		// +usage=Secret in the component's namespace with a CA (ca.crt) and optionally a client certificate (tls.crt, tls.key) for the address's TLS
		// +ui:advanced
		// +ui:label=Certificate Secret
		// +ui:type=SecretSelect
		certSecretRef?: string
		// +usage=Secret in the component's namespace with the proxy to send through: an address key, and optional username and password
		// +ui:advanced
		// +ui:label=Proxy Secret
		// +ui:type=SecretSelect
		proxySecretRef?: string
		// +usage=How long sending one event may take, such as 15s. Default: Flux's, 15s
		// +ui:advanced
		// +ui:label=Timeout
		timeout?: =~"^([0-9]+(\\.[0-9]+)?(ms|s|m))+$"
		// +usage=Stop sending, dropping events meanwhile
		// +ui:advanced
		// +ui:label=Suspend
		suspend: *false | bool
	}
}
