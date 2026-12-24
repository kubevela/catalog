import (
	"encoding/yaml"
	"vela/test"
)

// The gitea-access Config the steps read, and the API it points at.
_access: "vela/config": "#ReadConfig": $returns: config: {url: "http://gitea.test/", username: "kargo", token: "s3cret-t0ken"}
// The Authorization header comes from the Config's Secret, so the token is never in the step.
_auth: [{header: "Authorization", secret: "gitea", key: "authorization"}]
_missing: {statusCode: 404, body: "{\"message\":\"The target couldn't be found.\"}"}

_keys: "http://gitea.test/api/v1/repos/acme/shop/keys"
_pub: "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHk0rQ2b9sXzR0yYb7Yd0w9xY6m3m0q8n1v2c3b4a5d6 flux"

_keyCase: {
	definition: "gitea/v1alpha1/deploy-key"
	parameter: {access: "gitea", repo: *"acme/shop" | string, title: *"flux" | string, ...}
	...
}

"a missing key is added, read-only by default": test.#WorkflowStepExec & _keyCase & {
	parameter: publicKey: _pub
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_keys)?limit=50"}, $returns: {statusCode: 200, body: "[]"}},
		{$params: {method: "POST", url: _keys}, $returns: {statusCode: 201, body: "{\"id\":3}"}},
	]}
	expect: {
		phase:   "succeeded"
		message: "added deploy key flux to acme/shop"
		calls: "vela/http": "#HTTPDo": [
			{$params: {method: "GET", url: "\(_keys)?limit=50", request: {headersFromSecret: _auth, header?: _|_}}},
			{$params: {method: "POST", url: _keys, request: {
				body:              "{\"key\":\"\(_pub)\",\"read_only\":true,\"title\":\"flux\"}"
				headersFromSecret: _auth
			}}},
		]
	}
}

"a key of that title holding the same key is left as it is, whatever its comment": test.#WorkflowStepExec & _keyCase & {
	parameter: publicKey: _pub
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_keys)?limit=50"}, $returns: {statusCode: 200, body: "[{\"id\":3,\"title\":\"flux\",\"read_only\":true,\"key\":\"ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHk0rQ2b9sXzR0yYb7Yd0w9xY6m3m0q8n1v2c3b4a5d6\\n\"}]"}},
	]}
	expect: {
		phase:   "succeeded"
		message: "deploy key flux on acme/shop exists, left as it is"
		calls: "vela/http": "#HTTPDo": [{$params: method: "GET"}]
	}
}

"a key of that title holding another key fails the step, changing nothing": test.#WorkflowStepExec & _keyCase & {
	parameter: publicKey: _pub
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_keys)?limit=50"}, $returns: {statusCode: 200, body: "[{\"id\":3,\"title\":\"flux\",\"read_only\":false,\"key\":\"ssh-ed25519 AAAAother\"}]"}},
	]}
	expect: {
		phase:   "failed"
		message: "deploy key flux on acme/shop holds another key or access: the step never edits or deletes a key, so delete it in Gitea for the step to add it again, or give this one another title"
		calls: "vela/http": "#HTTPDo": [{$params: method: "GET"}]
	}
}

"readOnly false asks for write access": test.#WorkflowStepExec & _keyCase & {
	parameter: {publicKey: _pub, readOnly: false}
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_keys)?limit=50"}, $returns: {statusCode: 200, body: "[]"}},
		{$params: {method: "POST", url: _keys}, $returns: {statusCode: 201, body: "{\"id\":3}"}},
	]}
	expect: calls: "vela/http": "#HTTPDo": [{$params: method: "GET"}, {$params: request: body: "{\"key\":\"\(_pub)\",\"read_only\":false,\"title\":\"flux\"}"}]
}

"publicKeyRef reads the public key from a Secret, such as Flux's identity.pub": test.#WorkflowStepExec & _keyCase & {
	parameter: publicKeyRef: name: "flux-git"
	// identity.pub is _pub, base64.
	resources: [{apiVersion: "v1", kind: "Secret", metadata: name: "flux-git", data: {
		"identity.pub": "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUhrMHJRMmI5c1h6UjB5WWI3WWQwdzl4WTZtM20wcThuMXYyYzNiNGE1ZDYgZmx1eA=="
		identity:       "LS0tLS1CRUdJTiBPUEVOU1NIIFBSSVZBVEUgS0VZLS0tLS0="
	}}]
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_keys)?limit=50"}, $returns: {statusCode: 200, body: "[]"}},
		{$params: {method: "POST", url: _keys}, $returns: {statusCode: 201, body: "{\"id\":3}"}},
	]}
	expect: {
		phase: "succeeded"
		calls: "vela/http": "#HTTPDo": [{$params: method: "GET"}, {$params: request: body: "{\"key\":\"\(_pub)\",\"read_only\":true,\"title\":\"flux\"}"}]
	}
}

"refuses a private key": test.#WorkflowStepExec & _keyCase & {
	parameter: publicKey: "-----BEGIN OPENSSH PRIVATE KEY-----\nb3BlbnNzaC1rZXktdjEAAAAA\n-----END OPENSSH PRIVATE KEY-----"
	mocks: _access
	expect: {
		phase:   "failed"
		message: !~"b3BlbnNzaC1rZXktdjEAAAAA"
		calls: "vela/http"?: _|_
	}
}

"refuses neither publicKey nor publicKeyRef": test.#WorkflowStepExec & _keyCase & {
	mocks: _access
	expect: {
		phase:   "failed"
		message: =~"set publicKey or publicKeyRef"
	}
}

"refuses both publicKey and publicKeyRef": test.#WorkflowStepExec & _keyCase & {
	parameter: {publicKey: _pub, publicKeyRef: name: "flux-git"}
	mocks: _access
	expect: {
		phase:   "failed"
		message: =~"set publicKey or publicKeyRef, not both"
	}
}

"a refused key fails the step with Gitea's reason": test.#WorkflowStepExec & _keyCase & {
	parameter: publicKey: _pub
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "\(_keys)?limit=50"}, $returns: {statusCode: 200, body: "[]"}},
		{$params: {method: "POST", url: _keys}, $returns: {statusCode: 422, body: "{\"message\":\"Key content has been used as non-deploy key\"}"}},
	]}
	expect: {
		phase:   "failed"
		message: "adding deploy key flux to acme/shop: Gitea answered 422: Key content has been used as non-deploy key"
	}
}

// The deploy-key page's example, word for word.
_deployKeyExample: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: kargo-demo-git
	  namespace: kargo-demo
	spec:
	  components: []
	  workflow:
	    steps:
	      - name: flux-read-key
	        type: gitea/v1alpha1/deploy-key
	        properties:
	          access: gitea
	          repo: kargo/kargo-demo
	          title: flux
	          publicKeyRef:
	            name: flux-kargo-demo
	"""#)

"the deploy-key page's example adds Flux's key": test.#WorkflowStepExec & {
	definition: _deployKeyExample.spec.workflow.steps[0].type
	context: namespace: _deployKeyExample.metadata.namespace
	parameter: _deployKeyExample.spec.workflow.steps[0].properties
	resources: [{apiVersion: "v1", kind: "Secret", metadata: name: "flux-kargo-demo", data: "identity.pub": "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUhrMHJRMmI5c1h6UjB5WWI3WWQwdzl4WTZtM20wcThuMXYyYzNiNGE1ZDYgZmx1eA=="}]
	mocks: _access & {"vela/http": "#HTTPDo": [
		{$params: {method: "GET", url: "http://gitea.test/api/v1/repos/kargo/kargo-demo/keys?limit=50"}, $returns: {statusCode: 200, body: "[]"}},
		{$params: {method: "POST", url: "http://gitea.test/api/v1/repos/kargo/kargo-demo/keys"}, $returns: {statusCode: 201, body: "{\"id\":1}"}},
	]}
	expect: {
		phase:   "succeeded"
		message: "added deploy key flux to kargo/kargo-demo"
	}
}

// ReadConfig gives back only the properties typed in, so a Config made without url has none, not the template's default.
"a Config with no url reaches Gitea at its in-cluster URL": test.#WorkflowStepExec & _keyCase & {
	parameter: publicKey: _pub
	mocks: {
		"vela/config": "#ReadConfig": $returns: config: {username: "kargo", token: "s3cret-t0ken"}
		"vela/http": "#HTTPDo": [
			{$params: {method: "GET", url: "http://gitea-http.gitea.svc.cluster.local:3000/api/v1/repos/acme/shop/keys?limit=50"}, $returns: {statusCode: 200, body: "[]"}},
			{$params: {method: "POST", url: "http://gitea-http.gitea.svc.cluster.local:3000/api/v1/repos/acme/shop/keys"}, $returns: {statusCode: 201, body: "{\"id\":3}"}},
		]
	}
	expect: {
		phase: "succeeded"
		calls: "vela/http": "#HTTPDo": [{$params: url: "http://gitea-http.gitea.svc.cluster.local:3000/api/v1/repos/acme/shop/keys?limit=50"}, {$params: url: "http://gitea-http.gitea.svc.cluster.local:3000/api/v1/repos/acme/shop/keys"}]
	}
}
