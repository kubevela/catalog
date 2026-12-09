import (
	"encoding/json"
	"list"
	"strings"
	"time"
	"vela/builtin"
	"vela/http"
	"vela/kube"
	vt "vela/time"
)

"monitor-gate": {
	type:        "workflow-step"
	alias:       "Datadog Monitor Gate"
	description: "Gates the workflow on Datadog monitors, chosen by id or by tag: passes when they are OK, waits for them to recover, or soaks for a while and fails if any triggers. Reads only."
}

template: {
	_ns: context.namespace
	_keys: [
		{header: "DD-API-KEY", secret: parameter.credentials, key: "api-key"},
		{header: "DD-APPLICATION-KEY", secret: parameter.credentials, key: "app-key"},
	]
	_request: {timeout: "30s", header: "Content-Type": "application/json", headersFromSecret: _keys}

	_refusals: [
		if parameter.monitorIDs != _|_ || parameter.monitorTags != _|_ {"monitorIDs and monitorTags are now monitors.ids and monitors.tags"},
		if parameter.monitors == _|_ {"Name the monitors to gate on as monitors.ids or monitors.tags, one of the two"},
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
	app: kube.#Read & {
		$params: value: {apiVersion: "core.oam.dev/v1beta1", kind: "Application", metadata: {name: context.name, namespace: _ns}}
	}

	// Read only once the Config is known to have an application key, and the parameters are sound.
	monitors: {
		if len(_refusals) == 0 if _cfg.hasAppKey == "true" {
			if parameter.monitors.tags != _|_ {
				byTags: http.#HTTPDo & {
					$params: {
						method:  "GET"
						url:     "\(_cfg.apiURL)/api/v1/monitor?monitor_tags=\(strings.Join(parameter.monitors.tags, ","))&group_states=all&page=0&page_size=101"
						request: _request
					}
				}
			}
			if parameter.monitors.ids != _|_ for id in parameter.monitors.ids {
				"\(id)": http.#HTTPDo & {
					$params: {
						method:  "GET"
						url:     "\(_cfg.apiURL)/api/v1/monitor/\(id)?group_states=all"
						request: _request
					}
				}
			}
		}
	}
	_answered: [for k, c in monitors if c.$returns.statusCode != _|_ {c.$returns}]
	_all: len(_answered) > 0 && len(_answered) == len(monitors)
	_bad: [for k, c in monitors if c.$returns.statusCode != 200 {key: k, r: c.$returns}]
	_ok: _all && len(_bad) == 0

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

	// Datadog's clock, from the first answer, and when this step first ran, from the Application's status.
	clock: {
		if _ok {
			now: vt.#DateToTimestamp & {$params: {date: _answered[0].header.Date[0], layout: "Mon, 02 Jan 2006 15:04:05 GMT"}}
			_first: [for s in *app.$returns.value.status.workflow.steps | [] if s.name == context.stepName && s.firstExecuteTime != _|_ {s.firstExecuteTime}]
			if len(_first) > 0 {
				first: vt.#DateToTimestamp & {$params: date: _first[0]}
			}
		}
	}
	_now: clock.now.$returns.timestamp
	_since: [if clock.first != _|_ {_now - clock.first.$returns.timestamp}, 0][0]
	_firstTs: [if clock.first != _|_ {clock.first.$returns.timestamp}, _now][0]

	// Read only from good answers: an error's body is no monitor.
	_mons: [
		if _ok && parameter.monitors.tags != _|_ {json.Unmarshal(monitors.byTags.$returns.body)},
		if _ok {[for k, c in monitors {json.Unmarshal(c.$returns.body)}]},
		[],
	][0]
	_passing: {OK: true, Ignored: true, Skipped: true, if parameter.allowWarn {Warn: true}, if parameter.noData == "pass" {"No Data": true}}
	_pendingStates: {Unknown: true, if parameter.noData == "wait" {"No Data": true}}
	_name: {for m in _mons {"\(m.id)": "\(m.name) (\(m.id))"}}
	_failing: [for m in _mons if _passing[m.overall_state] == _|_ && _pendingStates[m.overall_state] == _|_ {"\(_name["\(m.id)"]): \(m.overall_state)"}]
	_pending: [for m in _mons if _pendingStates[m.overall_state] != _|_ {"\(_name["\(m.id)"]): \(m.overall_state)"}]
	_triggered: [for m in _mons for g, s in *m.state.groups | {} if (*s.last_triggered_ts | 0) > _firstTs {
		"\(_name["\(m.id)"]) triggered\([if g != "*" {" for \(g)"}, ""][0])"
	}]
	_timeout:  time.ParseDuration(parameter.timeout) div 1000000000
	_duration: time.ParseDuration(parameter.duration) div 1000000000
	_what: [if parameter.monitors.tags != _|_ {"tagged \(strings.Join(parameter.monitors.tags, ", "))"}, "named"][0]

	_outcome: [
		if len(_refusals) > 0 {{fail: _refusals[0]}},
		if site.$returns.err != _|_ {{fail: "No datadog-credentials Config named \(parameter.credentials) in namespace \(_ns)"}},
		if site.$returns.value != _|_ if _badSite {{fail: "The \(parameter.credentials) Config names no Datadog site"}},
		if _cfg.hasAppKey != _|_ if _cfg.hasAppKey != "true" {{fail: "The \(parameter.credentials) Config has no application key, which monitor-gate needs, with monitors_read"}},
		if _all for b in _bad if b.key != "byTags" && b.r.statusCode == 404 {{fail: "Monitor \(b.key) not found"}},
		if _all for b in _bad {(_answer & {r: b.r, perm: "an application key with monitors_read"}).out},
		if _ok && _now != _|_ if len(_mons) == 0 {{fail: "No monitors \(_what)"}},
		if _ok && _now != _|_ if len(_mons) > 100 {{fail: "Over 100 monitors \(_what): narrow the tags"}},
		if _ok && _now != _|_ if parameter.mode == "soak" && len(_triggered) > 0 {{fail: "Failed the soak: \(strings.Join(_triggered, "; "))"}},
		if _ok && _now != _|_ if parameter.mode != "wait" && len(_failing) > 0 {{fail: "Monitors not passing: \(strings.Join(_failing, "; "))"}},
		if _ok && _now != _|_ if len(_failing)+len(_pending) > 0 && _since >= _timeout {
			{fail: "Timed out after \(parameter.timeout) waiting for monitors: \(strings.Join(list.Concat([_failing, _pending]), "; "))"}
		},
		if _ok && _now != _|_ if len(_failing)+len(_pending) > 0 {{wait: "Waiting for monitors: \(strings.Join(list.Concat([_failing, _pending]), "; "))"}},
		// The message stays the same while nothing changes: a new one resets the engine's backoff to a poll a second.
		if _ok && _now != _|_ if parameter.mode == "soak" && _since < _duration {
			{wait: "Soaking for \(parameter.duration): \(len(_mons)) monitors passing so far"}
		},
		if _ok && _now != _|_ {{done: "\(len(_mons)) monitors passing"}},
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
		// +usage=The monitors to gate on: by id, or every monitor carrying all the tags given
		// +ui:label=Monitors
		// +ui:oneOf
		monitors?: close({
			// +usage=Ids of the monitors, such as 12345
			// +ui:label=By ID
			ids: [...int & >0]
		}) | close({
			// +usage=Tags a monitor must all carry, such as service:shop and env:prod. At most 100 monitors may match
			// +ui:label=By Tags
			tags: [...=~"^[A-Za-z0-9_./:-]+$"]
		})
		// +usage=check reads once and fails unless every monitor passes. wait waits until every monitor passes, up to timeout. soak waits for duration and fails if any monitor triggers meanwhile
		// +ui:label=Mode
		// +ui:optionLabel=wait:Wait for them to pass
		// +ui:optionLabel=check:Check once
		// +ui:optionLabel=soak:Soak
		mode: *"wait" | "check" | "soak"
		// +usage=How long to soak, in soak mode, such as 10m or 1h. Default: 10m
		// +ui:label=Duration
		// +ui:type=Duration
		// +ui:showWhen=mode == "soak"
		duration: *"10m" | =~"^([0-9]+(h|m|s))+$"
		// +usage=The longest to wait for monitors to pass, such as 15m or 1h, counted from when the step first ran. Default: 15m
		// +ui:label=Timeout
		// +ui:type=Duration
		timeout: *"15m" | =~"^([0-9]+(h|m|s))+$"
		// +usage=Let a monitor in Warn pass
		// +ui:label=Allow Warn
		// +ui:advanced
		allowWarn: *false | bool
		// +usage=What a monitor with no data does: pass, fail, or wait for data
		// +ui:label=No Data
		// +ui:advanced
		noData: *"pass" | "fail" | "wait"
		// +usage=Name of the datadog-credentials Config in the Application's namespace. It needs an application key with monitors_read
		// +ui:label=Credentials
		// +ui:optionsFrom=configs:datadog-credentials
		// +ui:advanced
		credentials: *"datadog" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}
}
