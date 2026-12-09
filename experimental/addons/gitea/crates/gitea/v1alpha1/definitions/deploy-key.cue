import (
	"encoding/base64"
	"encoding/json"
	"strings"
	"vela/builtin"
	"vela/config"
	"vela/http"
	"vela/kube"
	"vela/util"
)

"deploy-key": {
	type:        "workflow-step"
	alias:       "Gitea Deploy Key"
	description: "Adds a public SSH key to a Gitea repository as a deploy key, when none has its title. One that does is left as it is, or fails the step when it holds another key: the step never changes or deletes a key."
	annotations: category: "External Integration"
}

template: {
	let Keys = "repos/\(parameter.repo)/keys"
	// The header comes from the gitea-access Config's Secret, so the token is never in the step or its errors.
	let Auth = [{header: "Authorization", secret: parameter.access, key: "authorization"}]

	// What Gitea answered, for an error: the status and Gitea's own message, never the request.
	_answer: {
		r: {statusCode: int, body: string, ...}
		let B = [if json.Valid(r.body) {json.Unmarshal(r.body)}, {}][0]
		let M = [if (B & {...}) != _|_ if (B.message & string) != _|_ if B.message != "" {": \(B.message)"}, ""][0]
		text: "Gitea answered \(r.statusCode)\(M)"
	}
	// A key's type and data, without its comment, which Gitea doesn't keep.
	_bare: {
		in: string
		let F = strings.Fields(in)
		out: [if len(F) >= 2 {"\(F[0]) \(F[1])"}, strings.TrimSpace(in)][0]
	}

	_problems: [
		if parameter.publicKey == _|_ if parameter.publicKeyRef == _|_ {"set publicKey or publicKeyRef"},
		if parameter.publicKey != _|_ if parameter.publicKeyRef != _|_ {"set publicKey or publicKeyRef, not both"},
	]

	// Each task sits in a struct of its own, which a later one tests for: a step runs each task once its inputs are known.
	refuse: {
		if len(_problems) > 0 {do: builtin.#Fail & {$params: message: _problems[0]}}
	}

	keyRead: {
		if len(_problems) == 0 if parameter.publicKeyRef != _|_ {
			do: kube.#Read & {$params: value: {
				apiVersion: "v1"
				kind:       "Secret"
				metadata: {name: parameter.publicKeyRef.name, namespace: context.namespace}
			}}
		}
	}
	let Read = [if keyRead.do.$returns != _|_ {keyRead.do.$returns}, {}][0]
	keyFailed: {
		if Read.err != _|_ {
			do: builtin.#Fail & {$params: message: "reading Secret \(parameter.publicKeyRef.name): \(Read.err)"}
		}
		if Read.value != _|_ if Read.err == _|_ if Read.value.data[parameter.publicKeyRef.key] == _|_ {
			do: builtin.#Fail & {$params: message: "Secret \(parameter.publicKeyRef.name) has no key \(parameter.publicKeyRef.key)"}
		}
	}
	keyText: {
		if Read.value != _|_ if Read.err == _|_ if Read.value.data[parameter.publicKeyRef.key] != _|_ {
			do: util.#ConvertString & {$params: bt: base64.Decode(null, Read.value.data[parameter.publicKeyRef.key])}
		}
	}
	let Key = [
		if len(_problems) == 0 if parameter.publicKey != _|_ {strings.TrimSpace(parameter.publicKey)},
		if keyText.do.$returns != _|_ {strings.TrimSpace(keyText.do.$returns.str)},
		"",
	][0]
	let Public = strings.HasPrefix(Key, "ssh-") || strings.HasPrefix(Key, "ecdsa-") || strings.HasPrefix(Key, "sk-")
	// Only a public key goes anywhere; anything else is refused without being shown.
	private: {
		if Key != "" if !Public {
			do: builtin.#Fail & {$params: message: "the key is not an OpenSSH public key, such as ssh-ed25519 AAAA...: a deploy key takes the public half alone"}
		}
	}

	access: {
		if Key != "" if Public {
			do: config.#ReadConfig & {$params: {name: parameter.access, namespace: context.namespace}}
		}
	}
	// A Config holds only the properties typed into it, so one made without url falls back to the addon's own Gitea.
	let C = access.do.$returns.config
	let API = strings.TrimSuffix([if C.url != _|_ {C.url}, "http://gitea-http.gitea.svc.cluster.local:3000"][0], "/") + "/api/v1"

	keys: {
		if access.do.$returns != _|_ {
			do: http.#HTTPDo & {$params: {method: "GET", url: "\(API)/\(Keys)?limit=50", request: headersFromSecret: Auth}}
		}
	}
	let ListStatus = [if keys.do.$returns != _|_ {keys.do.$returns.statusCode}, 0][0]
	listFailed: {
		if ListStatus != 0 if ListStatus != 200 {
			do: builtin.#Fail & {$params: message: "listing deploy keys on \(parameter.repo): \((_answer & {r: keys.do.$returns}).text)"}
		}
	}

	// A key is the one already there when it has the same title.
	let Found = [if ListStatus == 200 for k in json.Unmarshal(keys.do.$returns.body) if k.title == parameter.title {k}]
	let Same = [if len(Found) > 0 {(_bare & {in: Found[0].key}).out == (_bare & {in: Key}).out && Found[0].read_only == parameter.readOnly}, false][0]
	// Gitea has no edit for a key, only delete and add.
	differs: {
		if len(Found) > 0 if !Same {
			do: builtin.#Fail & {$params: message: "deploy key \(parameter.title) on \(parameter.repo) holds another key or access: the step never edits or deletes a key, so delete it in Gitea for the step to add it again, or give this one another title"}
		}
	}

	create: {
		if ListStatus == 200 if len(Found) == 0 {
			do: http.#HTTPDo & {$params: {
				method: "POST"
				url:    "\(API)/\(Keys)"
				request: {
					body: json.Marshal({key: Key, read_only: parameter.readOnly, title: parameter.title})
					headersFromSecret: Auth
				}
			}}
		}
	}
	let CreateStatus = [if create.do.$returns != _|_ {create.do.$returns.statusCode}, 0][0]
	createFailed: {
		if CreateStatus != 0 if CreateStatus != 201 {
			do: builtin.#Fail & {$params: message: "adding deploy key \(parameter.title) to \(parameter.repo): \((_answer & {r: create.do.$returns}).text)"}
		}
	}

	done: {
		if len(Found) > 0 if Same {
			do: builtin.#Message & {$params: message: "deploy key \(parameter.title) on \(parameter.repo) exists, left as it is"}
		}
		if CreateStatus == 201 {
			do: builtin.#Message & {$params: message: "added deploy key \(parameter.title) to \(parameter.repo)"}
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
		// +usage=Title of the key in Gitea: its identity, so a run finding a key of this title adds none
		// +ui:label=Title
		title: =~"^[^\\s].*$"
		// +usage=The public key, in OpenSSH form, such as ssh-ed25519 AAAA... flux. Or set publicKeyRef
		// +ui:label=Public Key
		// +ui:showWhen=publicKeyRef == null
		publicKey?: string
		// +usage=Secret in the Application's namespace holding the public key, such as the one flux create secret git writes. Or set publicKey
		// +ui:label=Public Key From
		publicKeyRef?: {
			// +usage=Name of the Secret
			// +ui:type=SecretSelect
			name: string
			// +usage=Key in the Secret holding the public key
			// +ui:type=SecretKeySelect
			key: *"identity.pub" | string
		}
		// +usage=Give the key read access alone. Off, it may push too
		// +ui:label=Read Only
		// +ui:advanced
		readOnly: *true | bool
	}
}
