import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strings"
	"vela/builtin"
	"vela/http"
	"vela/kube"
	"vela/time"
)

deployment: {
	type:        "workflow-step"
	alias:       "Datadog Deployment"
	description: "Records the Application's deployment in Datadog DORA Metrics, once per workflow run: started when the run started, finished when the step runs. Place it after the steps that deploy. Without an application key it cannot look the run up first, so a retry can record it twice."
}

template: {
	_ns: context.namespace
	_service: [if parameter.service != _|_ {parameter.service}, context.name][0]
	_json: "Content-Type": "application/json"
	_apiKey: [{header: "DD-API-KEY", secret: parameter.credentials, key: "api-key"}]
	_bothKeys: [_apiKey[0], {header: "DD-APPLICATION-KEY", secret: parameter.credentials, key: "app-key"}]

	// The Config's site, read from the ConfigMap the datadog-credentials template writes beside its Secret.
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
	started: time.#DateToTimestamp & {$params: date: app.$returns.value.status.workflow.startTime}

	// One id per workflow run: a retry or a restarted controller finds it; a new run records a new deployment.
	_id0: "kubevela:\(_ns):\(context.name):\(started.$returns.timestamp)"
	deploymentID: [if len(_id0) <= 128 {_id0}, "kubevela:\(hex.Encode(sha256.Sum256(_id0)))"][0]

	// With an application key, look the run's deployment up; without one, ask Datadog for the time only.
	lookup: http.#HTTPDo & {
		$params: {
			method: "GET"
			url: [
				if _cfg.hasAppKey == "true" {"\(_cfg.apiURL)/api/v2/dora/deployments/\(deploymentID)"},
				"\(_cfg.apiURL)/api/v1/validate",
			][0]
			request: {
				timeout: "30s"
				header:  _json
				headersFromSecret: [if _cfg.hasAppKey == "true" {_bothKeys}, _apiKey][0]
			}
		}
	}
	_found: lookup.$returns.statusCode == 200 && _cfg.hasAppKey == "true"
	_post:  (lookup.$returns.statusCode == 404 && _cfg.hasAppKey == "true") || (lookup.$returns.statusCode == 200 && _cfg.hasAppKey != "true")

	// Posted only once the lookup has answered.
	then: {
		if lookup.$returns.statusCode != _|_ if _post {
			finished: time.#DateToTimestamp & {
				$params: {date: lookup.$returns.header.Date[0], layout: "Mon, 02 Jan 2006 15:04:05 GMT"}
			}
		}
	}
	// Posted only once its finish time is known: a body json.Marshal builds hides what it still waits on.
	post: {
		if then.finished.$returns.timestamp != _|_ {
			record: http.#HTTPDo & {
				$params: {
					method: "POST"
					url:    "\(_cfg.apiURL)/api/v2/dora/deployment"
					request: {
						timeout:           "30s"
						header:            _json
						headersFromSecret: _apiKey
						body: json.Marshal({data: attributes: {
							id:          deploymentID
							service:     _service
							started_at:  started.$returns.timestamp
							finished_at: then.finished.$returns.timestamp
							if parameter.env != _|_ {env: parameter.env}
							if parameter.version != _|_ {version: parameter.version}
							if parameter.team != _|_ {team: parameter.team}
							if parameter.git != _|_ {git: {commit_sha: parameter.git.commitSHA, repository_url: parameter.git.repositoryURL}}
							if parameter.tags != _|_ {custom_tags: [for k, v in parameter.tags {"\(k):\(v)"}]}
						}})
					}
				}
			}
		}
	}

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
		if app.$returns.err != _|_ {{fail: "Cannot read Application \(context.name): \(app.$returns.err)"}},
		if lookup.$returns.statusCode != _|_ if _found {{done: "Deployment \(deploymentID) is already recorded in Datadog"}},
		if lookup.$returns.statusCode != _|_ if !_found && !_post {
			(_answer & {r: lookup.$returns, perm: [if _cfg.hasAppKey == "true" {"an application key with dora_metrics_read"}, "a valid API key"][0]}).out
		},
		if post.record.$returns.statusCode != _|_ if post.record.$returns.statusCode == 200 || post.record.$returns.statusCode == 202 {
			{done: "Recorded deployment \(deploymentID) of \(_service) in Datadog"}
		},
		if post.record.$returns.statusCode != _|_ {(_answer & {r: post.record.$returns, perm: "a valid API key"}).out},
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
		// +usage=Service name in Datadog. Default: the Application's name
		// +ui:label=Service
		service?: =~"^.{1,}$"
		// +usage=Environment the deployment went to, such as prod or staging
		// +ui:label=Env
		// +ui:placeholder=prod
		env?: =~"\\S"
		// +usage=Version deployed, such as the image tag
		// +ui:label=Version
		// +ui:placeholder=1.4.2
		version?: =~"\\S"
		// +usage=Team that owns the service
		// +ui:label=Team
		// +ui:advanced
		team?: =~"\\S"
		// +usage=The commit deployed, which lets Datadog compute lead time for changes
		// +ui:label=Git
		git?: {
			// +usage=Full SHA of the commit
			// +ui:label=Commit SHA
			commitSHA: =~"^[0-9a-fA-F]{40,64}$"
			// +usage=URL of the repository, such as https://github.com/example/shop
			// +ui:label=Repository URL
			repositoryURL: =~"^\\S+$"
		}
		// +usage=Extra tags for the deployment, as key and value
		// +ui:label=Tags
		// +ui:advanced
		tags?: [string]: string
		// +usage=Name of the datadog-credentials Config in the Application's namespace. An application key with dora_metrics_read is optional
		// +ui:label=Credentials
		// +ui:optionsFrom=configs:datadog-credentials
		// +ui:advanced
		credentials: *"datadog" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}
}
