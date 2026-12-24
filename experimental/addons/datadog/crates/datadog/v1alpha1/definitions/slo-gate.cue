import (
	"encoding/json"
	"strings"
	"vela/builtin"
	"vela/http"
	"vela/kube"
)

"slo-gate": {
	type:        "workflow-step"
	alias:       "Datadog SLO Gate"
	description: "Gates the workflow on Datadog SLOs found by a search: fails if one is breached, or has less error budget left than asked, over the timeframe given. Checks once; reads only."
}

template: {
	_ns: context.namespace
	_keys: [
		{header: "DD-API-KEY", secret: parameter.credentials, key: "api-key"},
		{header: "DD-APPLICATION-KEY", secret: parameter.credentials, key: "app-key"},
	]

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

	// Searched only once the Config is known to have an application key.
	then: {
		if _cfg.hasAppKey == "true" {
			search: http.#HTTPDo & {
				$params: {
					method: "GET"
					url:    "\(_cfg.apiURL)/api/v1/slo/search?query=\(strings.Replace(parameter.query, " ", "%20", -1))&page%5Bsize%5D=101"
					request: {timeout: "30s", header: "Content-Type": "application/json", headersFromSecret: _keys}
				}
			}
		}
	}
	_r: then.search.$returns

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

	_ok: _r.statusCode == 200
	// Read only from a good answer: an error's body holds no SLOs.
	_slos: [if _ok for s in *json.Unmarshal(_r.body).data.attributes.slos | [] {s.data}]
	_min: *parameter.minErrorBudget | -1
	_checked: [for s in _slos {
		let a = s.attributes
		let st = [for o in *a.overall_status | [] if o.timeframe == parameter.timeframe {o}, {state: "no_data"}][0]
		let budget = *st.error_budget_remaining | null
		name:  "\(a.name) (\(s.id))"
		state: *st.state | "no_data"
		line:  "\(name): \(state)\([if budget != null {", \(budget)% error budget left"}, ""][0])"
		low: [if budget != null if budget < _min {true}, false][0]
	}]
	_failing: [for c in _checked if c.state == "breached" || c.low || (c.state == "no_data" && parameter.noData == "fail") {c.line}]

	_outcome: [
		if site.$returns.err != _|_ {{fail: "No datadog-credentials Config named \(parameter.credentials) in namespace \(_ns)"}},
		if site.$returns.value != _|_ if _badSite {{fail: "The \(parameter.credentials) Config names no Datadog site"}},
		if _cfg.hasAppKey != _|_ if _cfg.hasAppKey != "true" {{fail: "The \(parameter.credentials) Config has no application key, which slo-gate needs, with slos_read"}},
		if _r.statusCode != _|_ if !_ok {(_answer & {r: _r, perm: "an application key with slos_read"}).out},
		if _r.statusCode != _|_ if _ok && len(_slos) == 0 {{fail: "No SLOs match \(parameter.query)"}},
		if _r.statusCode != _|_ if _ok && len(_slos) > 100 {{fail: "Over 100 SLOs match \(parameter.query): narrow the query"}},
		if _r.statusCode != _|_ if _ok && len(_failing) > 0 {{fail: "SLOs failing over \(parameter.timeframe): \(strings.Join(_failing, "; "))"}},
		if _r.statusCode != _|_ if _ok {{done: "SLOs over \(parameter.timeframe): \(strings.Join([for c in _checked {c.line}], "; "))"}},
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
		// +usage=Datadog SLO search, such as service:shop env:prod, or an SLO's name. At most 100 SLOs may match
		// +ui:label=Query
		// +ui:placeholder=service:shop env:prod
		query: =~"^[A-Za-z0-9_./:* -]+$"
		// +usage=Timeframe whose status to check: 7d, 30d or 90d. Default: 30d
		// +ui:label=Timeframe
		// +ui:optionLabel=7d:7 days
		// +ui:optionLabel=30d:30 days
		// +ui:optionLabel=90d:90 days
		timeframe: *"30d" | "7d" | "90d"
		// +usage=Fail when an SLO has less error budget left than this, in percent, such as 20
		// +ui:label=Min Error Budget
		minErrorBudget?: number & >=0 & <=100
		// +usage=What an SLO with no data does: pass or fail
		// +ui:label=No Data
		// +ui:advanced
		noData: *"pass" | "fail"
		// +usage=Name of the datadog-credentials Config in the Application's namespace. It needs an application key with slos_read
		// +ui:label=Credentials
		// +ui:optionsFrom=configs:datadog-credentials
		// +ui:advanced
		credentials: *"datadog" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}
}
