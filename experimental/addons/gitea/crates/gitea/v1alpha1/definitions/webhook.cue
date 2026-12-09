import (
	"encoding/base64"
	"encoding/json"
	"list"
	"strings"
	"vela/builtin"
	"vela/config"
	"vela/http"
	"vela/kube"
	"vela/util"
)

webhook: {
	type:        "workflow-step"
	alias:       "Gitea Webhook"
	description: "Adds a webhook to a Gitea repository when none sends to its URL. One that does is left as it is, or fails the step when it differs: the step never changes or deletes a hook."
	annotations: category: "External Integration"
}

template: {
	let Hooks = "repos/\(parameter.repo)/hooks"
	// The header comes from the gitea-access Config's Secret, so the token is never in the step or its errors.
	let Auth = [{header: "Authorization", secret: parameter.access, key: "authorization"}]

	// What Gitea answered, for an error: the status and Gitea's own message, never the request.
	_answer: {
		r: {statusCode: int, body: string, ...}
		let B = [if json.Valid(r.body) {json.Unmarshal(r.body)}, {}][0]
		let M = [if (B & {...}) != _|_ if (B.message & string) != _|_ if B.message != "" {": \(B.message)"}, ""][0]
		text: "Gitea answered \(r.statusCode)\(M)"
	}

	// Each task sits in a struct of its own, which a later one tests for: a step runs each task once its inputs are known.
	access: do: config.#ReadConfig & {$params: {name: parameter.access, namespace: context.namespace}}
	// A Config holds only the properties typed into it, so one made without url falls back to the addon's own Gitea.
	let C = access.do.$returns.config
	let API = strings.TrimSuffix([if C.url != _|_ {C.url}, "http://gitea-http.gitea.svc.cluster.local:3000"][0], "/") + "/api/v1"

	// The secret is read here and sent only to Gitea, which never shows it back.
	secretRead: {
		if parameter.secretRef != _|_ {
			do: kube.#Read & {$params: value: {
				apiVersion: "v1"
				kind:       "Secret"
				metadata: {name: parameter.secretRef.name, namespace: context.namespace}
			}}
		}
	}
	let Read = [if secretRead.do.$returns != _|_ {secretRead.do.$returns}, {}][0]
	secretFailed: {
		if Read.err != _|_ {
			do: builtin.#Fail & {$params: message: "reading Secret \(parameter.secretRef.name): \(Read.err)"}
		}
		if Read.value != _|_ if Read.err == _|_ if Read.value.data[parameter.secretRef.key] == _|_ {
			do: builtin.#Fail & {$params: message: "Secret \(parameter.secretRef.name) has no key \(parameter.secretRef.key)"}
		}
	}
	hookSecret: {
		if Read.value != _|_ if Read.err == _|_ if Read.value.data[parameter.secretRef.key] != _|_ {
			do: util.#ConvertString & {$params: bt: base64.Decode(null, Read.value.data[parameter.secretRef.key])}
		}
	}
	let SecretReady = [if parameter.secretRef == _|_ {true}, if hookSecret.do.$returns != _|_ {true}, false][0]

	hooks: {
		if access.do.$returns != _|_ {
			do: http.#HTTPDo & {$params: {method: "GET", url: "\(API)/\(Hooks)?limit=50", request: headersFromSecret: Auth}}
		}
	}
	let ListStatus = [if hooks.do.$returns != _|_ {hooks.do.$returns.statusCode}, 0][0]
	listFailed: {
		if ListStatus != 0 if ListStatus != 200 {
			do: builtin.#Fail & {$params: message: "listing hooks on \(parameter.repo): \((_answer & {r: hooks.do.$returns}).text)"}
		}
	}

	// A hook is the one already there when it sends to the same URL.
	let Found = [if ListStatus == 200 for h in json.Unmarshal(hooks.do.$returns.body) if h.config.url == parameter.url {h}]
	let Differs = [if len(Found) > 0 for d in [
		if Found[0].type != parameter.type {"type"},
		if list.SortStrings(Found[0].events) != list.SortStrings(parameter.events) {"events"},
		if Found[0].config.content_type != parameter.contentType {"contentType"},
		if Found[0].active != parameter.active {"active"},
		if parameter.branchFilter != _|_ if Found[0].branch_filter != parameter.branchFilter {"branchFilter"},
	] {d}]
	// KubeVela's http provider sends no PATCH, which is how Gitea edits a hook.
	differs: {
		if len(Found) > 0 if len(Differs) > 0 {
			do: builtin.#Fail & {$params: message: "hook \(Found[0].id) on \(parameter.repo) already sends to \(parameter.url) but its \(strings.Join(Differs, ", ")) differ: the step never edits or deletes a hook, so change it in Gitea, or delete it there for the step to create it again"}
		}
	}

	create: {
		if ListStatus == 200 if len(Found) == 0 if SecretReady {
			do: http.#HTTPDo & {$params: {
				method: "POST"
				url:    "\(API)/\(Hooks)"
				request: {
					body: json.Marshal({
						active: parameter.active
						if parameter.branchFilter != _|_ {branch_filter: parameter.branchFilter}
						config: {
							content_type: parameter.contentType
							if parameter.secretRef != _|_ {secret: hookSecret.do.$returns.str}
							url: parameter.url
						}
						events: parameter.events
						type:   parameter.type
					})
					headersFromSecret: Auth
				}
			}}
		}
	}
	let CreateStatus = [if create.do.$returns != _|_ {create.do.$returns.statusCode}, 0][0]
	createFailed: {
		if CreateStatus != 0 if CreateStatus != 201 {
			do: builtin.#Fail & {$params: message: "adding a hook to \(parameter.repo): \((_answer & {r: create.do.$returns}).text)"}
		}
	}

	done: {
		if len(Found) > 0 if len(Differs) == 0 {
			do: builtin.#Message & {$params: message: "a hook on \(parameter.repo) already sends to \(parameter.url), left as it is"}
		}
		if CreateStatus == 201 {
			do: builtin.#Message & {$params: message: "created a hook on \(parameter.repo) to \(parameter.url)"}
		}
	}

	parameter: {
		// +usage=Name of the gitea-access Config, in the Application's namespace, holding Gitea's URL and the token to use
		// +ui:label=Access Config
		// +ui:optionsFrom=configs:gitea-access
		access: string
		// +usage=The repository, as owner/name
		// +ui:label=Repository
		// +ui:placeholder=shop/deploy
		repo: =~"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"
		// +usage=Where Gitea sends each event: the hook's identity, so a run finding a hook to this URL adds none
		// +ui:label=URL
		url: =~"^https?://"
		// +usage=Payload Gitea sends: gitea, or gogs for receivers that read Gogs' format
		// +ui:advanced
		// +ui:label=Type
		type: *"gitea" | "gogs"
		// +usage=Events that send it, such as push, create, delete, pull_request or release
		// +ui:label=Events
		events: *["push"] | [...string]
		// +usage=How the payload is encoded
		// +ui:advanced
		// +ui:label=Content Type
		// +ui:optionLabel=json:JSON
		// +ui:optionLabel=form:Form
		contentType: *"json" | "form"
		// +usage=Secret in the Application's namespace holding the hook's secret, which Gitea signs each payload with
		// +ui:label=Secret
		secretRef?: {
			// +usage=Name of the Secret
			// +ui:type=SecretSelect
			name: string
			// +usage=Key in the Secret holding the hook's secret
			// +ui:type=SecretKeySelect
			key: *"secret" | string
		}
		// +usage=Send the hook
		// +ui:advanced
		// +ui:label=Active
		active: *true | bool
		// +usage=Branches whose pushes send it, as a glob such as main or release/*. Default: Gitea's, every branch
		// +ui:label=Branch Filter
		branchFilter?: string
	}
}
