import (
	"encoding/json"
	"strings"
	"vela/builtin"
	"vela/http"
	"vela/kube"
)

unmute: {
	type:        "workflow-step"
	alias:       "Datadog Unmute"
	description: "Ends a Datadog downtime that mute made, by its id. A downtime already gone counts as ended."
}

template: {
	_ns: context.namespace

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

	then: {
		if _cfg.hasAppKey == "true" {
			end: http.#HTTPDo & {
				$params: {
					method: "DELETE"
					url:    "\(_cfg.apiURL)/api/v2/downtime/\(parameter.downtimeID)"
					request: {
						timeout: "30s"
						header: "Content-Type": "application/json"
						headersFromSecret: [
							{header: "DD-API-KEY", secret: parameter.credentials, key: "api-key"},
							{header: "DD-APPLICATION-KEY", secret: parameter.credentials, key: "app-key"},
						]
					}
				}
			}
		}
	}
	_r: then.end.$returns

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
		if _cfg.hasAppKey != _|_ if _cfg.hasAppKey != "true" {{fail: "The \(parameter.credentials) Config has no application key, which unmute needs, with monitors_downtime"}},
		if _r.statusCode != _|_ if _r.statusCode == 204 || _r.statusCode == 200 {{done: "Ended downtime \(parameter.downtimeID)"}},
		if _r.statusCode != _|_ if _r.statusCode == 404 {{done: "Downtime \(parameter.downtimeID) is already gone"}},
		if _r.statusCode != _|_ {(_answer & {r: _r, perm: "an application key with monitors_downtime"}).out},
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
		// +usage=Id of the downtime to end: the downtimeID output of a mute step
		// +ui:label=Downtime ID
		downtimeID: =~"^[A-Za-z0-9-]+$"
		// +usage=Name of the datadog-credentials Config in the Application's namespace. It needs an application key with monitors_downtime
		// +ui:label=Credentials
		// +ui:optionsFrom=configs:datadog-credentials
		// +ui:advanced
		credentials: *"datadog" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}
}
