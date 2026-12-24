import (
	"encoding/json"
	"strings"
	"time"
	"vela/builtin"
	"vela/http"
	"vela/kube"
	vt "vela/time"
)

synthetics: {
	type:        "workflow-step"
	alias:       "Datadog Synthetics"
	description: "Runs Datadog Synthetic tests on demand and gates the workflow on their results: triggers a CI batch once per workflow run, then waits until it finishes. Each run of a test counts toward Datadog's Synthetics billing."
}

template: {
	_ns: context.namespace
	_keys: [
		{header: "DD-API-KEY", secret: parameter.credentials, key: "api-key"},
		{header: "DD-APPLICATION-KEY", secret: parameter.credentials, key: "app-key"},
	]
	_request: {timeout: "30s", header: "Content-Type": "application/json", headersFromSecret: _keys}
	_timeout: time.ParseDuration(parameter.timeout) div 1000000000

	site: kube.#Read & {
		$params: value: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "\(parameter.credentials)-site", namespace: _ns}}
	}
	_siteData: site.$returns.value.data
	// The API host comes from the site, checked against Datadog's: the ConfigMap is readable and writable by more people than the Secret, so it never names where the keys are sent.
	_sites: ["datadoghq.com", "us3.datadoghq.com", "us5.datadoghq.com", "ap1.datadoghq.com", "ap2.datadoghq.com", "uk1.datadoghq.com", "datadoghq.eu", "ddog-gov.com", "us2.ddog-gov.com"]
	_cfg: {
		if _siteData.site != _|_ for s in _sites if s == _siteData.site {
			hasAppKey: *_siteData.hasAppKey | "false"
			apiURL:    "https://api.\(s)"
		}
	}
	_badSite: [if _siteData.site != _|_ for s in _sites if s == _siteData.site {false}, true][0]
	app: kube.#Read & {
		$params: value: {apiVersion: "core.oam.dev/v1beta1", kind: "Application", metadata: {name: context.name, namespace: _ns}}
	}

	// The batch this step triggered earlier in the run, kept in the workflow context under the step's own id, which a
	// wait keeps and a new run replaces.
	vars: builtin.#DoVar & {$params: {method: "Get", path: ""}}
	_key: "s\(strings.Replace(context.stepSessionID, "-", "_", -1))"
	_kept: [for k, v in vars.$returns.value if k == "datadogSynthetics" for k2, v2 in v if k2 == _key {v2}]
	_batch: [if parameter.batchID != _|_ {parameter.batchID}, for b in _kept {b}, ""][0]

	trigger: {
		if _cfg.hasAppKey == "true" if vars.$returns.value != _|_ if _batch == "" {
			run: http.#HTTPDo & {
				$params: {
					method: "POST"
					url:    "\(_cfg.apiURL)/api/v1/synthetics/tests/trigger/ci"
					request: _request & {
						body: json.Marshal({tests: [for t in parameter.tests {
							public_id: t.publicID
							if t.startUrl != _|_ {startUrl: t.startUrl}
							if t.variables != _|_ {variables: t.variables}
							if t.locations != _|_ {locations: t.locations}
							if parameter.git != _|_ {metadata: git: {
								if parameter.git.branch != _|_ {branch: parameter.git.branch}
								if parameter.git.commitSHA != _|_ {commitSha: parameter.git.commitSHA}
							}}
						}]})
					}
				}
			}
		}
	}
	_triggered: trigger.run.$returns
	_newBatch: [if _triggered.statusCode == 200 {json.Unmarshal(_triggered.body).batch_id}, ""][0]
	remember: {
		if _triggered.statusCode != _|_ if _triggered.statusCode == 200 {
			put: builtin.#DoVar & {$params: {method: "Put", path: "datadogSynthetics.\(_key)", value: _newBatch}}
		}
	}

	// Polled at once after a trigger too, so the step only ever waits on a poll, after the batch id is kept.
	_pollID: [if _batch != "" {_batch}, if _batch == "" {_newBatch}][0]
	poll: {
		if _cfg.hasAppKey == "true" if _pollID != "" {
			batch: http.#HTTPDo & {
				$params: {
					method:  "GET"
					url:     "\(_cfg.apiURL)/api/v1/synthetics/ci/batch/\(_pollID)"
					request: _request
				}
			}
		}
	}
	_polled: poll.batch.$returns
	if _polled.statusCode != _|_ if _polled.statusCode == 200 {
		batchID: _pollID
	}

	// Datadog's clock, from the poll, and when this step first ran, from the Application's status.
	clock: {
		if _polled.statusCode != _|_ if _polled.statusCode == 200 {
			now: vt.#DateToTimestamp & {$params: {date: _polled.header.Date[0], layout: "Mon, 02 Jan 2006 15:04:05 GMT"}}
			_first: [for s in *app.$returns.value.status.workflow.steps | [] if s.name == context.stepName && s.firstExecuteTime != _|_ {s.firstExecuteTime}]
			if len(_first) > 0 {
				first: vt.#DateToTimestamp & {$params: date: _first[0]}
			}
		}
	}
	_now: clock.now.$returns.timestamp
	_since: [if clock.first != _|_ {_now - clock.first.$returns.timestamp}, 0][0]

	_results: [if _polled.statusCode == 200 for r in *json.Unmarshal(_polled.body).data.results | [] {r}]
	_batchStatus: [if _polled.statusCode == 200 {*json.Unmarshal(_polled.body).data.status | "in_progress"}, ""][0]
	_labelled: [for r in _results {
		label:    "\(*r.test_name | r.test_public_id) (\(r.test_public_id)) in \(*r.location | "an unknown location")"
		status:   *r.status | "in_progress"
		blocking: (*r.execution_rule | "blocking") == "blocking"
	}]
	_running: [for r in _labelled if r.status != "passed" && r.status != "failed" && r.status != "skipped" {r.label}]
	_failed: [for r in _labelled if r.status == "failed" if r.blocking || parameter.failOn == "any" {r.label}]
	_ignored: [for r in _labelled if r.status == "failed" if !r.blocking && parameter.failOn != "any" {r.label}]
	_passed: [for r in _labelled if r.status == "passed" {r.label}]

	// _answer reads a Datadog response: a failure, a wait, or ok. Datadog's v1 errors are strings, v2's objects.
	// A hidden field, not a #definition: the workflow engine finds none of a step's outputs in a template declaring this one.
	_answer: {
		r: {statusCode: int, body: string, ...}
		perm: string
		_body: [if json.Valid(r.body) {json.Unmarshal(r.body)}, null][0]
		_errs: [if (_body & {errors: [...]}) != _|_ for e in _body.errors {
			[if (e & string) != _|_ {e}, if e.detail != _|_ {e.detail}, if e.title != _|_ {e.title}, json.Marshal(e)][0]
		}]
		_why: [if len(_errs) > 0 {": " + strings.Join(_errs, "; ")}, ""][0]
		_limit: [if r.header["X-Ratelimit-Name"] != _|_ {" (\(r.header["X-Ratelimit-Name"][0]))"}, ""][0]
		out: [
			if r.statusCode == 401 || r.statusCode == 403 {{fail: "Datadog refused the key (\(r.statusCode))\(_why). This call needs \(perm)"}},
			if r.statusCode == 429 {{wait: "Rate limited by Datadog\(_limit), retrying"}},
			if r.statusCode >= 500 {{wait: "Datadog answered \(r.statusCode), retrying\(_why)"}},
			if r.statusCode >= 400 {{fail: "Datadog answered \(r.statusCode)\(_why)"}},
			{ok: true},
		][0]
	}

	_outcome: [
		if site.$returns.err != _|_ {{fail: "No datadog-credentials Config named \(parameter.credentials) in namespace \(_ns)"}},
		if site.$returns.value != _|_ if _badSite {{fail: "The \(parameter.credentials) Config names no Datadog site"}},
		if _cfg.hasAppKey != _|_ if _cfg.hasAppKey != "true" {{fail: "The \(parameter.credentials) Config has no application key, which synthetics needs, with synthetics_write and synthetics_read"}},
		if _triggered.statusCode != _|_ if _triggered.statusCode != 200 {(_answer & {r: _triggered, perm: "an application key with synthetics_write"}).out},
		if _polled.statusCode != _|_ if _polled.statusCode == 404 {{fail: "Synthetics batch \(_pollID) not found"}},
		if _polled.statusCode != _|_ if _polled.statusCode != 200 {(_answer & {r: _polled, perm: "an application key with synthetics_read"}).out},
		if _polled.statusCode != _|_ if _now != _|_ if len(_failed) > 0 {
			{fail: "Synthetic tests failed in batch \(_pollID): \(strings.Join(_failed, "; "))"}
		},
		if _polled.statusCode != _|_ if _now != _|_ if (len(_running) > 0 || _batchStatus == "in_progress") && _since >= _timeout {
			{fail: "Timed out after \(parameter.timeout) waiting for Synthetics batch \(_pollID): \(strings.Join(_running, "; "))"}
		},
		if _polled.statusCode != _|_ if _now != _|_ if len(_running) > 0 || _batchStatus == "in_progress" {
			{wait: "Waiting for Synthetics batch \(_pollID): \(len(_running)) of \(len(_results)) results still running"}
		},
		if _polled.statusCode != _|_ if _now != _|_ {
			{done: "Synthetics batch \(_pollID): \(len(_passed)) passed\([if len(_ignored) > 0 {"; failed but not blocking: \(strings.Join(_ignored, "; "))"}, ""][0])"}
		},
	][0]

	if _outcome.fail != _|_ {
		fail: builtin.#Fail & {$params: message: _outcome.fail}
	}
	if _outcome.wait != _|_ {
		wait: builtin.#ConditionalWait & {$params: {continue: false, message: _outcome.wait}}
	}
	if _outcome.done != _|_ {
		done: builtin.#Message & {$params: message: _outcome.done}
	}

	parameter: {
		// +usage=The Synthetic tests to run, at least one
		// +ui:label=Tests
		// +ui:rowKey=publicID
		// +ui:itemLabel=publicID
		tests: [_, ...{
			// +usage=Public id of the test, such as abc-def-ghi, as Datadog shows it
			// +ui:label=Public ID
			publicID: =~"^[a-z0-9]{3}-[a-z0-9]{3}-[a-z0-9]{3}$"
			// +usage=URL to start the test from instead of its own, such as the new version's preview URL
			// +ui:label=Start URL
			startUrl?: =~"^https?://"
			// +usage=Values for the test's variables, by name
			// +ui:label=Variables
			variables?: [string]: string
			// +usage=Locations to run the test from instead of its own, such as aws:eu-west-1
			// +ui:label=Locations
			locations?: [...string]
		}]
		// +usage=Which failures fail the step: blocking, only those of tests Datadog marks blocking, or any
		// +ui:label=Fail On
		// +ui:optionLabel=blocking:Blocking tests only
		// +ui:optionLabel=any:Any test
		failOn: *"blocking" | "any"
		// +usage=The longest to wait for the batch, such as 20m, counted from when the step first ran. Default: 20m
		// +ui:label=Timeout
		// +ui:type=Duration
		timeout: *"20m" | =~"^([0-9]+(h|m|s))+$"
		// +usage=The commit being tested, shown with the results in Datadog
		// +ui:label=Git
		git?: {
			// +usage=Branch, such as main
			// +ui:label=Branch
			branch?: string
			// +usage=Full SHA of the commit
			// +ui:label=Commit SHA
			commitSHA?: =~"^[0-9a-fA-F]{40,64}$"
		}
		// +usage=Wait for a CI batch triggered elsewhere, such as by datadog-ci in a pipeline, instead of triggering one. tests is then only what the message counts
		// +ui:label=Batch ID
		// +ui:advanced
		batchID?: =~"^[A-Za-z0-9-]+$"
		// +usage=Name of the datadog-credentials Config in the Application's namespace. It needs an application key with synthetics_write and synthetics_read
		// +ui:label=Credentials
		// +ui:optionsFrom=configs:datadog-credentials
		// +ui:advanced
		credentials: *"datadog" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}
}
