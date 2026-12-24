import (
	"encoding/json"
	"strconv"
	"strings"
	"time"
	"vela/builtin"
	"vela/http"
	"vela/kube"
	vt "vela/time"
)

mute: {
	type:        "workflow-step"
	alias:       "Datadog Mute"
	description: "Mutes Datadog monitors around a deploy with a downtime that ends by itself after duration. Pair it with unmute to end the downtime sooner. A retry after Datadog made the downtime can make a second one, which ends at the same time."
}

template: {
	_ns: context.namespace
	_keys: [
		{header: "DD-API-KEY", secret: parameter.credentials, key: "api-key"},
		{header: "DD-APPLICATION-KEY", secret: parameter.credentials, key: "app-key"},
	]
	_request: {timeout: "30s", header: "Content-Type": "application/json", headersFromSecret: _keys}
	_seconds: time.ParseDuration(parameter.duration) div 1000000000

	_refusals: [
		if parameter.monitorID != _|_ || parameter.monitorTags != _|_ {"monitorID and monitorTags are now monitors.id and monitors.tags"},
		if parameter.monitors == _|_ {"Name the monitors to mute as monitors.id or monitors.tags, one of the two"},
		if _seconds > 4*3600 {"A downtime from mute lasts at most 4h; for longer, use a downtime Datadog keeps on its own"},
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

	// Datadog's clock first, so the downtime's end is Datadog's now plus duration.
	clock: {
		if len(_refusals) == 0 if _cfg.hasAppKey == "true" {
			read: http.#HTTPDo & {
				$params: {
					method:  "GET"
					url:     "\(_cfg.apiURL)/api/v2/downtime?current_only=true&page%5Blimit%5D=1"
					request: _request
				}
			}
		}
	}
	_clock: clock.read.$returns

	then: {
		if _clock.statusCode != _|_ if _clock.statusCode == 200 {
			now: vt.#DateToTimestamp & {$params: {date: _clock.header.Date[0], layout: "Mon, 02 Jan 2006 15:04:05 GMT"}}
			end: vt.#TimestampToDate & {$params: timestamp: now.$returns.timestamp + _seconds}
		}
	}
	_run: [if app.$returns.value.status.workflow.startTime != _|_ {" run \(app.$returns.value.status.workflow.startTime)"}, ""][0]
	// Posted only once the end is known: a body json.Marshal builds hides what it still waits on.
	post: {
		if then.end.$returns.date != _|_ if app.$returns != _|_ {
			create: http.#HTTPDo & {
				$params: {
					method: "POST"
					url:    "\(_cfg.apiURL)/api/v2/downtime"
					request: _request & {
						body: json.Marshal({data: {
							type: "downtime"
							attributes: {
								scope: parameter.scope
								monitor_identifier: [
									if parameter.monitors.id != _|_ {{monitor_id: [if (parameter.monitors.id & int) != _|_ {parameter.monitors.id}, strconv.Atoi(parameter.monitors.id)][0]}},
									if parameter.monitors.tags != _|_ {{monitor_tags: parameter.monitors.tags}},
								][0]
								schedule: end: then.end.$returns.date
								// The marker names the run, so a duplicate from a retry is recognisable.
								message:                          "\([if parameter.message != _|_ {parameter.message + " "}, ""][0])[kubevela \(_ns)/\(context.name)\(_run)]"
								mute_first_recovery_notification: parameter.muteFirstRecovery
							}
						}})
					}
				}
			}
		}
	}
	_created: post.create.$returns
	if _created.statusCode != _|_ if _created.statusCode == 200 {
		downtimeID: json.Unmarshal(_created.body).data.id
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
		if len(_refusals) > 0 {{fail: _refusals[0]}},
		if site.$returns.err != _|_ {{fail: "No datadog-credentials Config named \(parameter.credentials) in namespace \(_ns)"}},
		if site.$returns.value != _|_ if _badSite {{fail: "The \(parameter.credentials) Config names no Datadog site"}},
		if _cfg.hasAppKey != _|_ if _cfg.hasAppKey != "true" {{fail: "The \(parameter.credentials) Config has no application key, which mute needs, with monitors_downtime"}},
		if _clock.statusCode != _|_ if _clock.statusCode != 200 {(_answer & {r: _clock, perm: "an application key with monitors_downtime"}).out},
		if _created.statusCode != _|_ if _created.statusCode == 200 {{done: "Muted \(parameter.scope) until \(then.end.$returns.date) with downtime \(json.Unmarshal(_created.body).data.id)"}},
		if _created.statusCode != _|_ {(_answer & {r: _created, perm: "an application key with monitors_downtime"}).out},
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
		// +usage=Which monitor groups to mute, in Datadog's search syntax, such as env:prod AND service:shop. Use * for every group
		// +ui:label=Scope
		// +ui:placeholder=env:prod AND service:shop
		scope: =~"\\S"
		// +usage=The monitors to mute: one by id, or every monitor carrying all the tags given
		// +ui:label=Monitors
		// +ui:oneOf
		monitors?: close({
			// +usage=Id of the monitor, such as 12345
			// +ui:label=By ID
			// +ui:placeholder=12345
			id: int & >0 | =~"^[1-9][0-9]*$"
		}) | close({
			// +usage=Tags a monitor must all carry, such as service:shop
			// +ui:label=By Tags
			tags: [...=~"^[A-Za-z0-9_./:-]+$"]
		})
		// +usage=How long the downtime lasts, at most 4h, such as 30m. It ends by itself then. Default: 30m
		// +ui:label=Duration
		// +ui:type=Duration
		duration: *"30m" | =~"^([0-9]+(h|m|s))+$"
		// +usage=Message for the downtime, shown in Datadog and in its notifications. The step adds the Application and run to it
		// +ui:label=Message
		message?: string
		// +usage=Leave out the first recovery notification when the downtime ends
		// +ui:label=Mute First Recovery
		// +ui:advanced
		muteFirstRecovery: *true | bool
		// +usage=Name of the datadog-credentials Config in the Application's namespace. It needs an application key with monitors_downtime
		// +ui:label=Credentials
		// +ui:optionsFrom=configs:datadog-credentials
		// +ui:advanced
		credentials: *"datadog" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}
}
