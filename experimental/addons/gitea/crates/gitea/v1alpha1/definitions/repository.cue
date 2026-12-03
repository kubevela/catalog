import (
	"encoding/json"
	"strings"
	"vela/builtin"
	"vela/config"
	"vela/http"
)

repository: {
	type:        "workflow-step"
	alias:       "Gitea Repository"
	description: "Makes a Gitea repository, and its organisation, when they don't exist, seeding it once from a clone URL. One that exists is left as it is: the step never changes or deletes anything."
	annotations: category: "External Integration"
}

template: {
	let Repo = "\(parameter.owner)/\(parameter.name)"
	// The header comes from the gitea-access Config's Secret, so the token is never in the step or its errors.
	let Auth = [{header: "Authorization", secret: parameter.access, key: "authorization"}]
	let Org = parameter.ownerType == "org"

	// What Gitea answered, for an error: the status and Gitea's own message, never the request.
	_answer: {
		r: {statusCode: int, body: string, ...}
		let B = [if json.Valid(r.body) {json.Unmarshal(r.body)}, {}][0]
		let M = [if (B & {...}) != _|_ if (B.message & string) != _|_ if B.message != "" {": \(B.message)"}, ""][0]
		text: "Gitea answered \(r.statusCode)\(M)"
	}

	_problems: [
		if parameter.ownerType == "user" if parameter.createOwner != _|_ {
			"createOwner is for ownerType org: the step never makes users, so create the user in Gitea first"
		},
	]

	// Each task sits in a struct of its own, which a later one tests for: a step runs each task once its inputs are known.
	refuse: {
		if len(_problems) > 0 {do: builtin.#Fail & {$params: message: _problems[0]}}
	}
	access: {
		if len(_problems) == 0 {do: config.#ReadConfig & {$params: {name: parameter.access, namespace: context.namespace}}}
	}
	// A Config holds only the properties typed into it, so one made without url falls back to the addon's own Gitea.
	let C = access.do.$returns.config
	let API = strings.TrimSuffix([if C.url != _|_ {C.url}, "http://gitea-http.gitea.svc.cluster.local:3000"][0], "/") + "/api/v1"

	// A repository that exists is the end of it, after this one read.
	repo: {
		if access.do.$returns != _|_ {
			do: http.#HTTPDo & {$params: {method: "GET", url: "\(API)/repos/\(Repo)", request: headersFromSecret: Auth}}
		}
	}
	let RepoStatus = [if repo.do.$returns != _|_ {repo.do.$returns.statusCode}, 0][0]
	repoFailed: {
		if RepoStatus != 0 if RepoStatus != 200 && RepoStatus != 404 {
			do: builtin.#Fail & {$params: message: "reading repository \(Repo): \((_answer & {r: repo.do.$returns}).text)"}
		}
	}

	owner: {
		if RepoStatus == 404 {
			do: http.#HTTPDo & {$params: {
				method: "GET"
				url:    [if Org {"\(API)/orgs/\(parameter.owner)"}, "\(API)/users/\(parameter.owner)"][0]
				request: headersFromSecret: Auth
			}}
		}
	}
	let OwnerStatus = [if owner.do.$returns != _|_ {owner.do.$returns.statusCode}, 0][0]
	ownerFailed: {
		if OwnerStatus == 404 if !Org {
			do: builtin.#Fail & {$params: message: "user \(parameter.owner) does not exist: create it in Gitea first"}
		}
		if OwnerStatus == 404 if Org if !parameter.createOwner {
			do: builtin.#Fail & {$params: message: "organization \(parameter.owner) does not exist, and createOwner is false"}
		}
		if OwnerStatus != 0 if OwnerStatus != 200 && OwnerStatus != 404 {
			do: builtin.#Fail & {$params: message: "reading \([if Org {"organization"}, "user"][0]) \(parameter.owner): \((_answer & {r: owner.do.$returns}).text)"}
		}
	}

	org: {
		if OwnerStatus == 404 if Org if parameter.createOwner {
			do: http.#HTTPDo & {$params: {
				method: "POST"
				url:    "\(API)/orgs"
				request: {body: json.Marshal({username: parameter.owner}), headersFromSecret: Auth}
			}}
		}
	}
	let OrgStatus = [if org.do.$returns != _|_ {org.do.$returns.statusCode}, 0][0]
	orgFailed: {
		if OrgStatus != 0 if OrgStatus != 201 {
			do: builtin.#Fail & {$params: message: "creating organization \(parameter.owner): \((_answer & {r: org.do.$returns}).text)"}
		}
	}

	create: {
		if OwnerStatus == 200 || OrgStatus == 201 {
			if parameter.seedFrom != _|_ {
				// A one-off copy, not a mirror: Gitea never pulls from it again.
				do: http.#HTTPDo & {$params: {
					method: "POST"
					url:    "\(API)/repos/migrate"
					request: {
						body: json.Marshal({
							clone_addr: parameter.seedFrom
							if parameter.description != _|_ {description: parameter.description}
							mirror:     false
							private:    parameter.private
							repo_name:  parameter.name
							repo_owner: parameter.owner
							service:    "git"
						})
						// Gitea clones the source before it answers.
						timeout:           "60s"
						headersFromSecret: Auth
					}
				}}
			}
			if parameter.seedFrom == _|_ {
				do: http.#HTTPDo & {$params: {
					method: "POST"
					url: [
						if Org {"\(API)/orgs/\(parameter.owner)/repos"},
						if parameter.owner == access.do.$returns.config.username {"\(API)/user/repos"},
						"\(API)/admin/users/\(parameter.owner)/repos",
					][0]
					request: {
						body: json.Marshal({
							if parameter.defaultBranch != _|_ {default_branch: parameter.defaultBranch}
							if parameter.description != _|_ {description: parameter.description}
							name:    parameter.name
							private: parameter.private
						})
						headersFromSecret: Auth
					}
				}}
			}
		}
	}
	let CreateStatus = [if create.do.$returns != _|_ {create.do.$returns.statusCode}, 0][0]
	createFailed: {
		if CreateStatus != 0 if CreateStatus != 201 {
			do: builtin.#Fail & {$params: message: "\([if parameter.seedFrom != _|_ {"seeding"}, "creating"][0]) repository \(Repo): \((_answer & {r: create.do.$returns}).text)"}
		}
	}

	let Done = [
		if RepoStatus == 200 {{body: repo.do.$returns.body, message: "\(Repo) exists, left as it is"}},
		if CreateStatus == 201 {{
			body: create.do.$returns.body
			message: [if parameter.seedFrom != _|_ {"seeded \(Repo) from \(parameter.seedFrom)"}, "created \(Repo)"][0]
		}},
	]
	done: {
		if len(Done) > 0 {do: builtin.#Message & {$params: message: Done[0].message}}
	}
	// Outputs for later steps: the repository's clone and web URLs, as Gitea gives them.
	let Body = [if len(Done) > 0 {json.Unmarshal(Done[0].body)}, {}][0]
	cloneURL: [if Body.clone_url != _|_ {Body.clone_url}, ""][0]
	htmlURL: [if Body.html_url != _|_ {Body.html_url}, ""][0]

	parameter: {
		// +usage=Name of the gitea-access Config, in the Application's namespace, holding Gitea's URL and the token to use
		// +ui:label=Access Config
		// +ui:optionsFrom=configs:gitea-access
		access: string
		// +usage=Organisation or user the repository belongs to
		// +ui:label=Owner
		owner: =~"^[A-Za-z0-9_.-]+$"
		// +usage=Whether owner is an organisation or a user
		// +ui:label=Owner Type
		// +ui:optionLabel=org:Organisation
		// +ui:optionLabel=user:User
		ownerType: *"org" | "user"
		if ownerType == "org" {
			// +usage=Make the organisation when it doesn't exist. Off, a missing organisation fails the step
			// +ui:label=Create Owner
			createOwner: *true | bool
		}
		// +usage=Name of the repository
		// +ui:label=Name
		name: =~"^[A-Za-z0-9_.-]+$"
		// +usage=Make the repository private
		// +ui:label=Private
		private: *true | bool
		// +usage=Description of the repository
		// +ui:label=Description
		description?: string
		// +usage=Default branch of an empty repository. Default: Gitea's, main. Ignored with seedFrom, which keeps the source's
		// +ui:advanced
		// +ui:label=Default Branch
		defaultBranch?: string
		// +usage=Clone URL of a public repository to copy into the new one, once, when it is made. Gitea clones it, so Gitea must reach it; a later run never pulls from it again
		// +ui:advanced
		// +ui:label=Seed From
		// +ui:placeholder=https://github.com/example/demo.git
		seedFrom?: =~"^https?://"
	}
}
