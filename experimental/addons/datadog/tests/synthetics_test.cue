import (
	"encoding/json"
	"vela/test"
)

_site: {
	_appKey: *"true" | string
	out: {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: name: "datadog-site"
		data: {site: "us5.datadoghq.com", hasAppKey: _appKey}
	}
}

// _app is the Application, with this step first run at _first when given.
_app: {
	_first: *"" | string
	out: {
		apiVersion: "core.oam.dev/v1beta1"
		kind:       "Application"
		metadata: name: "shop"
		spec: components: []
		status: workflow: {
			startTime:  "2026-12-03T10:00:00Z"
			mode:       "StepByStep-DAG"
			suspend:    false
			terminated: false
			finished:   false
			if _first != "" {
				steps: [{id: "s1", name: "e2e", type: "datadog/v1alpha1/synthetics", phase: "running", firstExecuteTime: _first}]
			}
		}
	}
}

_steps: {
	definition: "datadog/v1alpha1/synthetics"
	crds: ["crds/applications.yaml"]
	context: {appName: "shop", namespace: "shop", stepName: "e2e"}
}

// _batch answers a poll with the results given, at 10:20:00.
_batch: {
	_status: *"in_progress" | string
	_results: [...]
	out: {$params: method: "GET", $returns: {statusCode: 200, header: Date: ["Wed, 03 Dec 2026 10:20:00 GMT"], body: json.Marshal({data: {status: _status, results: _results}})}}
}
_result: {
	_id:     string
	_status: string
	_rule:   *"blocking" | string
	out: {result_id: "r-\(_id)", test_public_id: _id, test_name: "Checkout \(_id)", location: "aws:eu-west-1", status: _status, execution_rule: _rule}
}

"triggers a CI batch once, keeps its id for the next run, and waits on its first poll": test.#WorkflowStepExec & _steps & {
	parameter: {
		tests: [{publicID: "abc-def-ghi", startUrl: "https://preview.example.com", variables: USER: "smoke"}, {publicID: "jkl-mno-pqr", locations: ["aws:eu-west-1"]}]
		git: {branch: "main", commitSHA: "9f8e7d6c5b4a39281706f5e4d3c2b1a098765432"}
	}
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": [
		{$params: method: "POST", $returns: {statusCode: 200, body: #"{"batch_id":"b-123","results":[]}"#}},
		(_batch & {_results: [(_result & {_id: "abc-def-ghi", _status: "in_progress"}).out, (_result & {_id: "jkl-mno-pqr", _status: "passed"}).out]}).out,
	]
	expect: {
		phase:   "running"
		message: "Waiting for Synthetics batch b-123: 1 of 2 results still running"
		calls: {
			"vela/http": "#HTTPDo": [{$params: {
				method: "POST"
				url:    "https://api.us5.datadoghq.com/api/v1/synthetics/tests/trigger/ci"
				request: {
					headersFromSecret: [{header: "DD-API-KEY"}, {header: "DD-APPLICATION-KEY"}]
					body: json.Marshal({tests: [
						{public_id: "abc-def-ghi", startUrl: "https://preview.example.com", variables: USER: "smoke", metadata: git: {branch: "main", commitSha: "9f8e7d6c5b4a39281706f5e4d3c2b1a098765432"}},
						{public_id: "jkl-mno-pqr", locations: ["aws:eu-west-1"], metadata: git: {branch: "main", commitSha: "9f8e7d6c5b4a39281706f5e4d3c2b1a098765432"}},
					]})
				}
			}}, {$params: {method: "GET", url: "https://api.us5.datadoghq.com/api/v1/synthetics/ci/batch/b-123"}}]
			"vela/builtin": "#DoVar": [
				{$params: {method: "Get", path: ""}},
				{$params: {method: "Put", path: =~"^datadogSynthetics\\.s", value: "b-123"}},
			]
		}
	}
}

"a batch still running waits": test.#WorkflowStepExec & _steps & {
	parameter: {tests: [{publicID: "abc-def-ghi"}], batchID: "b-123"}
	resources: [_site.out, (_app & {_first: "2026-12-03T10:15:00Z"}).out]
	mocks: "vela/http": "#HTTPDo": (_batch & {_results: [(_result & {_id: "abc-def-ghi", _status: "in_progress"}).out]}).out
	expect: {
		phase:   "running"
		message: "Waiting for Synthetics batch b-123: 1 of 1 results still running"
		calls: "vela/http": "#HTTPDo": [{$params: url: "https://api.us5.datadoghq.com/api/v1/synthetics/ci/batch/b-123"}]
	}
}

"a passed batch succeeds": test.#WorkflowStepExec & _steps & {
	parameter: {tests: [{publicID: "abc-def-ghi"}], batchID: "b-123"}
	resources: [_site.out, (_app & {_first: "2026-12-03T10:15:00Z"}).out]
	mocks: "vela/http": "#HTTPDo": (_batch & {_status: "passed", _results: [(_result & {_id: "abc-def-ghi", _status: "passed"}).out]}).out
	expect: {phase: "succeeded", message: "Synthetics batch b-123: 1 passed"}
}

"a blocking failure fails, naming the test and location": test.#WorkflowStepExec & _steps & {
	parameter: {tests: [{publicID: "abc-def-ghi"}], batchID: "b-123"}
	resources: [_site.out, (_app & {_first: "2026-12-03T10:15:00Z"}).out]
	mocks: "vela/http": "#HTTPDo": (_batch & {_status: "failed", _results: [(_result & {_id: "abc-def-ghi", _status: "failed"}).out]}).out
	expect: {phase: "failed", message: "Synthetic tests failed in batch b-123: Checkout abc-def-ghi (abc-def-ghi) in aws:eu-west-1"}
}

"a non-blocking failure passes by default, and says so": test.#WorkflowStepExec & _steps & {
	parameter: {tests: [{publicID: "abc-def-ghi"}], batchID: "b-123"}
	resources: [_site.out, (_app & {_first: "2026-12-03T10:15:00Z"}).out]
	mocks: "vela/http": "#HTTPDo": (_batch & {_status: "failed", _results: [
		(_result & {_id: "abc-def-ghi", _status: "failed", _rule: "non_blocking"}).out,
		(_result & {_id: "jkl-mno-pqr", _status: "passed"}).out,
	]}).out
	expect: {phase: "succeeded", message: "Synthetics batch b-123: 1 passed; failed but not blocking: Checkout abc-def-ghi (abc-def-ghi) in aws:eu-west-1"}
}

"failOn any fails on a non-blocking failure": test.#WorkflowStepExec & _steps & {
	parameter: {tests: [{publicID: "abc-def-ghi"}], batchID: "b-123", failOn: "any"}
	resources: [_site.out, (_app & {_first: "2026-12-03T10:15:00Z"}).out]
	mocks: "vela/http": "#HTTPDo": (_batch & {_status: "failed", _results: [(_result & {_id: "abc-def-ghi", _status: "failed", _rule: "non_blocking"}).out]}).out
	expect: {phase: "failed", message: =~"^Synthetic tests failed in batch b-123"}
}

"timeout fails, naming the tests still running": test.#WorkflowStepExec & _steps & {
	parameter: {tests: [{publicID: "abc-def-ghi"}], batchID: "b-123", timeout: "20m"}
	resources: [_site.out, (_app & {_first: "2026-12-03T10:00:00Z"}).out]
	mocks: "vela/http": "#HTTPDo": (_batch & {_results: [(_result & {_id: "abc-def-ghi", _status: "in_progress"}).out]}).out
	expect: {phase: "failed", message: "Timed out after 20m waiting for Synthetics batch b-123: Checkout abc-def-ghi (abc-def-ghi) in aws:eu-west-1"}
}

"a test Datadog doesn't know fails at the trigger": test.#WorkflowStepExec & _steps & {
	parameter: tests: [{publicID: "zzz-zzz-zzz"}]
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": {$params: method: "POST", $returns: {statusCode: 400, body: #"{"errors":["Test zzz-zzz-zzz not found"]}"#}}
	expect: {phase: "failed", message: "Datadog answered 400: Test zzz-zzz-zzz not found", calls: "vela/builtin": "#DoVar": [{$params: method: "Get"}]}
}

"a refused key fails naming the permission": test.#WorkflowStepExec & _steps & {
	parameter: tests: [{publicID: "abc-def-ghi"}]
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": {$params: method: "POST", $returns: {statusCode: 403, body: #"{"errors":["Forbidden"]}"#}}
	expect: {phase: "failed", message: "Datadog refused the key (403): Forbidden. This call needs an application key with synthetics_write"}
}

"a batch Datadog doesn't know fails": test.#WorkflowStepExec & _steps & {
	parameter: {tests: [{publicID: "abc-def-ghi"}], batchID: "b-gone"}
	resources: [_site.out, _app.out]
	mocks: "vela/http": "#HTTPDo": {$params: method: "GET", $returns: {statusCode: 404, body: #"{"errors":["Not found"]}"#}}
	expect: {phase: "failed", message: "Synthetics batch b-gone not found"}
}

"a Config without an application key fails before calling Datadog": test.#WorkflowStepExec & _steps & {
	parameter: tests: [{publicID: "abc-def-ghi"}]
	resources: [(_site & {_appKey: "false"}).out, _app.out]
	expect: {phase: "failed", message: "The datadog Config has no application key, which synthetics needs, with synthetics_write and synthetics_read", calls: "vela/http"?: _|_}
}
