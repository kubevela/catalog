import (
	"encoding/yaml"
	"vela/test"
)

// The gitea-access Config the steps read, and the API it points at.
_access: "vela/config": "#ReadConfig": $returns: config: {url: "http://gitea.test/", username: "kargo", token: "s3cret-t0ken"}
_api: "http://gitea.test/api/v1"
// The Authorization header comes from the Config's Secret, so the token is never in the step.
_auth: [{header: "Authorization", secret: "gitea", key: "authorization"}]

_ok: {statusCode: 200, body: "{}"}
_missing: {statusCode: 404, body: "{\"message\":\"The target couldn't be found.\"}"}
_repo: {
	_name: string
	statusCode: *200 | int
	body:       "{\"clone_url\":\"http://gitea.test/\(_name).git\",\"html_url\":\"http://gitea.test/\(_name)\"}"
}

_case: {
	definition: "gitea/v1alpha1/repository"
	parameter: {access: "gitea", owner: *"acme" | string, name: *"shop" | string, ...}
	...
}

"an existing repository is left as it is, after one read": test.#WorkflowStepExec & _case & {
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_api)/repos/acme/shop"}, $returns: _repo & {_name: "acme/shop"}},
	]}
	expect: {
		phase:   "succeeded"
		message: "acme/shop exists, left as it is"
		calls: {
			"vela/config": "#ReadConfig": [{$params: {name: "gitea", namespace: string}}]
			"vela/http": "#HTTPDo": [
				{$params: {method: "GET", url: "\(_api)/repos/acme/shop", request: {headersFromSecret: _auth, header?: _|_}}},
			]
		}
	}
}

"a missing organisation is created, then the repository in it": test.#WorkflowStepExec & _case & {
	parameter: {private: false, description: "The shop", defaultBranch: "trunk"}
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_api)/repos/acme/shop"}, $returns: _missing},
		{$params: {method: "GET", url: "\(_api)/orgs/acme"}, $returns: _missing},
		{$params: {method: "POST", url: "\(_api)/orgs"}, $returns: {statusCode: 201, body: "{}"}},
		{$params: {method: "POST", url: "\(_api)/orgs/acme/repos"}, $returns: _repo & {_name: "acme/shop", statusCode: 201}},
	]}
	expect: {
		phase:   "succeeded"
		message: "created acme/shop"
		calls: "vela/http": "#HTTPDo": [
			{$params: {method: "GET", url: "\(_api)/repos/acme/shop"}},
			{$params: {method: "GET", url: "\(_api)/orgs/acme"}},
			{$params: {method: "POST", url: "\(_api)/orgs", request: {body: "{\"username\":\"acme\"}", headersFromSecret: _auth}}},
			{$params: {method: "POST", url: "\(_api)/orgs/acme/repos", request: body: "{\"default_branch\":\"trunk\",\"description\":\"The shop\",\"name\":\"shop\",\"private\":false}"}},
		]
	}
}

"a missing repository is private by default": test.#WorkflowStepExec & _case & {
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_api)/repos/acme/shop"}, $returns: _missing},
		{$params: {method: "GET", url: "\(_api)/orgs/acme"}, $returns: _ok},
		{$params: {method: "POST", url: "\(_api)/orgs/acme/repos"}, $returns: _repo & {_name: "acme/shop", statusCode: 201}},
	]}
	expect: calls: "vela/http": "#HTTPDo": [
		{$params: method: "GET"},
		{$params: method: "GET"},
		{$params: request: body: "{\"name\":\"shop\",\"private\":true}"},
	]
}

"with createOwner false a missing organisation fails the step, creating nothing": test.#WorkflowStepExec & _case & {
	parameter: createOwner: false
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_api)/repos/acme/shop"}, $returns: _missing},
		{$params: {method: "GET", url: "\(_api)/orgs/acme"}, $returns: _missing},
	]}
	expect: {
		phase:   "failed"
		message: "organization acme does not exist, and createOwner is false"
		calls: "vela/http": "#HTTPDo": [{$params: method: "GET"}, {$params: method: "GET"}]
	}
}

"a repository for the Config's own user goes through /user/repos": test.#WorkflowStepExec & _case & {
	parameter: {ownerType: "user", owner: "kargo"}
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_api)/repos/kargo/shop"}, $returns: _missing},
		{$params: {method: "GET", url: "\(_api)/users/kargo"}, $returns: _ok},
		{$params: {method: "POST", url: "\(_api)/user/repos"}, $returns: _repo & {_name: "kargo/shop", statusCode: 201}},
	]}
	expect: {
		phase:   "succeeded"
		message: "created kargo/shop"
		calls: "vela/http": "#HTTPDo": [
			{$params: url: "\(_api)/repos/kargo/shop"},
			{$params: url: "\(_api)/users/kargo"},
			{$params: {method: "POST", url: "\(_api)/user/repos"}},
		]
	}
}

"a repository for another user goes through the admin API": test.#WorkflowStepExec & _case & {
	parameter: {ownerType: "user", owner: "bob"}
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_api)/repos/bob/shop"}, $returns: _missing},
		{$params: {method: "GET", url: "\(_api)/users/bob"}, $returns: _ok},
		{$params: {method: "POST", url: "\(_api)/admin/users/bob/repos"}, $returns: _repo & {_name: "bob/shop", statusCode: 201}},
	]}
	expect: calls: "vela/http": "#HTTPDo": [
		{$params: url: "\(_api)/repos/bob/shop"},
		{$params: url: "\(_api)/users/bob"},
		{$params: {method: "POST", url: "\(_api)/admin/users/bob/repos"}},
	]
}

"a missing user fails the step: the step makes no users": test.#WorkflowStepExec & _case & {
	parameter: {ownerType: "user", owner: "bob"}
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_api)/repos/bob/shop"}, $returns: _missing},
		{$params: {method: "GET", url: "\(_api)/users/bob"}, $returns: _missing},
	]}
	expect: {
		phase:   "failed"
		message: "user bob does not exist: create it in Gitea first"
	}
}

"refuses createOwner with a user owner": test.#WorkflowStepExec & _case & {
	parameter: {ownerType: "user", owner: "bob", createOwner: true}
	mocks: _access
	expect: {
		phase:   "failed"
		message: =~"createOwner is for ownerType org"
	}
}

"seedFrom copies a public repository into a missing one, once": test.#WorkflowStepExec & _case & {
	parameter: {seedFrom: "https://github.com/akuity/kargo-demo.git", private: false}
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_api)/repos/acme/shop"}, $returns: _missing},
		{$params: {method: "GET", url: "\(_api)/orgs/acme"}, $returns: _ok},
		{$params: {method: "POST", url: "\(_api)/repos/migrate"}, $returns: _repo & {_name: "acme/shop", statusCode: 201}},
	]}
	expect: {
		phase:   "succeeded"
		message: "seeded acme/shop from https://github.com/akuity/kargo-demo.git"
		calls: "vela/http": "#HTTPDo": [
			{$params: method: "GET"},
			{$params: method: "GET"},
			{$params: {method: "POST", url: "\(_api)/repos/migrate", request: {
				body:              "{\"clone_addr\":\"https://github.com/akuity/kargo-demo.git\",\"mirror\":false,\"private\":false,\"repo_name\":\"shop\",\"repo_owner\":\"acme\",\"service\":\"git\"}"
				headersFromSecret: _auth
			}}},
		]
	}
}

"seedFrom is ignored once the repository exists": test.#WorkflowStepExec & _case & {
	parameter: seedFrom: "https://github.com/akuity/kargo-demo.git"
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_api)/repos/acme/shop"}, $returns: _repo & {_name: "acme/shop"}},
	]}
	expect: {
		phase:   "succeeded"
		message: "acme/shop exists, left as it is"
		calls: "vela/http": "#HTTPDo": [{$params: method: "GET"}]
	}
}

"refuses a seedFrom that is not an http or https URL": test.#WorkflowStepExec & _case & {
	parameter: seedFrom: "/etc/passwd"
	mocks: _access
	expect: phase: "failed"
}

"an error from Gitea fails the step with its status and message, and never the token": test.#WorkflowStepExec & _case & {
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_api)/repos/acme/shop"}, $returns: {statusCode: 401, body: "{\"message\":\"token is required\"}"}},
	]}
	expect: {
		phase:   "failed"
		message: "reading repository acme/shop: Gitea answered 401: token is required"
		message: !~"s3cret"
	}
}

"a refused create fails the step with Gitea's reason": test.#WorkflowStepExec & _case & {
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_api)/repos/acme/shop"}, $returns: _missing},
		{$params: {method: "GET", url: "\(_api)/orgs/acme"}, $returns: _ok},
		{$params: {method: "POST", url: "\(_api)/orgs/acme/repos"}, $returns: {statusCode: 403, body: "<html>forbidden</html>"}},
	]}
	expect: {
		phase:   "failed"
		message: "creating repository acme/shop: Gitea answered 403"
	}
}

"refuses an owner or name Gitea can't hold": test.#WorkflowStepExec & _case & {
	parameter: name: "shop/web"
	mocks: _access
	expect: phase: "failed"
}

// The repository page's example, word for word.
_repositoryExample: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: kargo-demo-git
	  namespace: kargo-demo
	spec:
	  components: []
	  workflow:
	    steps:
	      - name: repository
	        type: gitea/v1alpha1/repository
	        properties:
	          access: gitea
	          owner: kargo
	          name: kargo-demo
	          private: false
	          seedFrom: https://github.com/akuity/kargo-demo.git
	        outputs:
	          - name: clone-url
	            valueFrom: cloneURL
	"""#)

"the repository page's example seeds kargo/kargo-demo": test.#WorkflowStepExec & {
	definition: _repositoryExample.spec.workflow.steps[0].type
	context: namespace: _repositoryExample.metadata.namespace
	parameter: _repositoryExample.spec.workflow.steps[0].properties
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_api)/repos/kargo/kargo-demo"}, $returns: _missing},
		{$params: {method: "GET", url: "\(_api)/orgs/kargo"}, $returns: _ok},
		{$params: {method: "POST", url: "\(_api)/repos/migrate"}, $returns: _repo & {_name: "kargo/kargo-demo", statusCode: 201}},
	]}
	expect: {
		phase:   "succeeded"
		message: "seeded kargo/kargo-demo from https://github.com/akuity/kargo-demo.git"
	}
}

// ReadConfig gives back only the properties typed in, so a Config made without url has none, not the template's default.
"a Config with no url reaches Gitea at its in-cluster URL": test.#WorkflowStepExec & _case & {
	mocks: {
		"vela/config": "#ReadConfig": $returns: config: {username: "kargo", token: "s3cret-t0ken"}
		"vela/http": "#HTTPDo": [
			{$params: {method: "GET", url: "http://gitea-http.gitea.svc.cluster.local:3000/api/v1/repos/acme/shop"}, $returns: _repo & {_name: "acme/shop"}},
		]
	}
	expect: {
		phase: "succeeded"
		calls: "vela/http": "#HTTPDo": [{$params: url: "http://gitea-http.gitea.svc.cluster.local:3000/api/v1/repos/acme/shop"}]
	}
}
