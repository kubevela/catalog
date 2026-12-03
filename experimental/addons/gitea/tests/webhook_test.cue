import (
	"encoding/yaml"
	"strings"
	"vela/test"
)

// The gitea-access Config the steps read, and the API it points at.
_access: "vela/config": "#ReadConfig": $returns: config: {url: "http://gitea.test/", username: "kargo", token: "s3cret-t0ken"}
// The Authorization header comes from the Config's Secret, so the token is never in the step.
_auth: [{header: "Authorization", secret: "gitea", key: "authorization"}]
_missing: {statusCode: 404, body: "{\"message\":\"The target couldn't be found.\"}"}

_hooks: "http://gitea.test/api/v1/repos/acme/shop/hooks"
_receiver: "http://kargo-external-webhooks-server.kargo.svc/gitea/abc123"

_hookCase: {
	definition: "gitea/v1alpha1/webhook"
	parameter: {access: "gitea", repo: *"acme/shop" | string, url: *_receiver | string, ...}
	...
}

// A hook already on the repository, as Gitea lists it.
_listed: {
	_events: [...string]
	_url:    string
	_active: *true | bool
	_type:   *"gitea" | string
	statusCode: 200
	body:       "[{\"id\":7,\"type\":\"\(_type)\",\"active\":\(_active),\"branch_filter\":\"*\",\"events\":[\(_eventList)],\"config\":{\"content_type\":\"json\",\"url\":\"\(_url)\"}}]"
	let Quoted = [for e in _events {"\"\(e)\""}]
	_eventList: strings.Join(Quoted, ",")
}

"a missing hook is created": test.#WorkflowStepExec & _hookCase & {
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_hooks)?limit=50"}, $returns: {statusCode: 200, body: "[]"}},
		{$params: {method: "POST", url: _hooks}, $returns: {statusCode: 201, body: "{\"id\":8}"}},
	]}
	expect: {
		phase:   "succeeded"
		message: "created a hook on acme/shop to \(_receiver)"
		calls: "vela/http": "#HTTPDo": [
			{$params: {method: "GET", url: "\(_hooks)?limit=50", request: {headersFromSecret: _auth, header?: _|_}}},
			{$params: {method: "POST", url: _hooks, request: {
				body:              "{\"active\":true,\"config\":{\"content_type\":\"json\",\"url\":\"\(_receiver)\"},\"events\":[\"push\"],\"type\":\"gitea\"}"
				headersFromSecret: _auth
			}}},
		]
	}
}

"a hook that already sends to the url, as asked, is left as it is": test.#WorkflowStepExec & _hookCase & {
	parameter: events: ["pull_request", "push"]
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_hooks)?limit=50"}, $returns: _listed & {_url: _receiver, _events: ["push", "pull_request"]}},
	]}
	expect: {
		phase:   "succeeded"
		message: "a hook on acme/shop already sends to \(_receiver), left as it is"
		calls: "vela/http": "#HTTPDo": [{$params: method: "GET"}]
	}
}

"a hook to another url doesn't count": test.#WorkflowStepExec & _hookCase & {
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_hooks)?limit=50"}, $returns: _listed & {_url: "http://elsewhere.test/", _events: ["push"]}},
		{$params: {method: "POST", url: _hooks}, $returns: {statusCode: 201, body: "{\"id\":8}"}},
	]}
	expect: {
		phase: "succeeded"
		calls: "vela/http": "#HTTPDo": [{$params: method: "GET"}, {$params: method: "POST"}]
	}
}

"a hook that sends to the url but differs fails the step, naming what differs, and changes nothing": test.#WorkflowStepExec & _hookCase & {
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_hooks)?limit=50"}, $returns: _listed & {_url: _receiver, _events: ["create"], _active: false}},
	]}
	expect: {
		phase:   "failed"
		message: "hook 7 on acme/shop already sends to \(_receiver) but its events, active differ: the step never edits or deletes a hook, so change it in Gitea, or delete it there for the step to create it again"
		calls: "vela/http": "#HTTPDo": [{$params: method: "GET"}]
	}
}

"the secret is read from its Secret and sent only to Gitea": test.#WorkflowStepExec & _hookCase & {
	parameter: {secretRef: name: "kargo-hook", contentType: "form", type: "gogs", active: false, branchFilter: "main"}
	resources: [{apiVersion: "v1", kind: "Secret", metadata: name: "kargo-hook", data: secret: "c2hoaA=="}]
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_hooks)?limit=50"}, $returns: {statusCode: 200, body: "[]"}},
		{$params: {method: "POST", url: _hooks}, $returns: {statusCode: 201, body: "{\"id\":8}"}},
	]}
	expect: {
		phase:   "succeeded"
		message: !~"shhh"
		calls: "vela/http": "#HTTPDo": [{$params: method: "GET"}, {$params: request: body: "{\"branch_filter\":\"main\",\"active\":false,\"config\":{\"secret\":\"shhh\",\"content_type\":\"form\",\"url\":\"\(_receiver)\"},\"events\":[\"push\"],\"type\":\"gogs\"}"}]
	}
}

"a missing secret Secret fails the step before anything is sent": test.#WorkflowStepExec & _hookCase & {
	parameter: secretRef: name: "nowhere"
	mocks: _access
	expect: {
		phase:   "failed"
		message: =~"reading Secret nowhere"
		calls: "vela/http"?: _|_
	}
}

"an error listing the hooks fails the step with Gitea's reason": test.#WorkflowStepExec & _hookCase & {
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_hooks)?limit=50"}, $returns: _missing},
	]}
	expect: {
		phase:   "failed"
		message: "listing hooks on acme/shop: Gitea answered 404: The target couldn't be found."
	}
}

"refuses a repo that is not owner/name": test.#WorkflowStepExec & _hookCase & {
	parameter: repo: "shop"
	mocks: _access
	expect: phase: "failed"
}

// The webhook page's example, word for word.
_webhookExample: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: kargo-demo-git
	  namespace: kargo-demo
	spec:
	  components: []
	  workflow:
	    steps:
	      - name: notify-kargo
	        type: gitea/v1alpha1/webhook
	        properties:
	          access: gitea
	          repo: kargo/kargo-demo
	          url: http://kargo-external-webhooks-server.kargo.svc/webhook/gitea/0123abcd
	          secretRef:
	            name: kargo-demo-webhook
	"""#)

"the webhook page's example creates the hook with its secret": test.#WorkflowStepExec & {
	definition: _webhookExample.spec.workflow.steps[0].type
	context: namespace: _webhookExample.metadata.namespace
	parameter: _webhookExample.spec.workflow.steps[0].properties
	resources: [{apiVersion: "v1", kind: "Secret", metadata: name: "kargo-demo-webhook", data: secret: "c2hoaA=="}]
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "http://gitea.test/api/v1/repos/kargo/kargo-demo/hooks?limit=50"}, $returns: {statusCode: 200, body: "[]"}},
		{$params: {method: "POST", url: "http://gitea.test/api/v1/repos/kargo/kargo-demo/hooks"}, $returns: {statusCode: 201, body: "{\"id\":1}"}},
	]}
	expect: {
		phase:   "succeeded"
		message: "created a hook on kargo/kargo-demo to http://kargo-external-webhooks-server.kargo.svc/webhook/gitea/0123abcd"
	}
}

// ReadConfig gives back only the properties typed in, so a Config made without url has none, not the template's default.
"a Config with no url reaches Gitea at its in-cluster URL": test.#WorkflowStepExec & _hookCase & {
	mocks: {
		"vela/config": "#ReadConfig": $returns: config: {username: "kargo", token: "s3cret-t0ken"}
		"vela/http": "#HTTPDo": [
			{$params: {method: "GET", url: "http://gitea-http.gitea.svc.cluster.local:3000/api/v1/repos/acme/shop/hooks?limit=50"}, $returns: {statusCode: 200, body: "[]"}},
			{$params: {method: "POST", url: "http://gitea-http.gitea.svc.cluster.local:3000/api/v1/repos/acme/shop/hooks"}, $returns: {statusCode: 201, body: "{\"id\":8}"}},
		]
	}
	expect: {
		phase: "succeeded"
		calls: "vela/http": "#HTTPDo": [{$params: url: "http://gitea-http.gitea.svc.cluster.local:3000/api/v1/repos/acme/shop/hooks?limit=50"}, {$params: url: "http://gitea-http.gitea.svc.cluster.local:3000/api/v1/repos/acme/shop/hooks"}]
	}
}
