import (
	"encoding/json"
	"vela/http"
)

"ip-ranges": {
	type:        "source"
	alias:       "Datadog IP Ranges"
	description: "The IP ranges Datadog publishes for a site, by product: what an egress rule for the agents, or an allowlist for Datadog's webhooks and Synthetic tests, reads. Public data: no key, and one cache entry per site."
}

template: {
	schema: {
		version:  int
		modified: string
		ranges: [string]: {
			ipv4: [...string]
			ipv6: [...string]
		}
	}

	// Datadog changes these rarely; a failed refresh keeps serving the last good list.
	storage: {
		storageTTL:     "24h"
		onStaleFailure: "use-stale"
	}

	parameter: {
		// +usage=The Datadog site, such as datadoghq.com (US1) or datadoghq.eu
		// +ui:label=Site
		// +ui:optionLabel=datadoghq.com:US1 (datadoghq.com)
		// +ui:optionLabel=us3.datadoghq.com:US3 (us3.datadoghq.com)
		// +ui:optionLabel=us5.datadoghq.com:US5 (us5.datadoghq.com)
		// +ui:optionLabel=ap1.datadoghq.com:AP1 (ap1.datadoghq.com)
		// +ui:optionLabel=ap2.datadoghq.com:AP2 (ap2.datadoghq.com)
		// +ui:optionLabel=uk1.datadoghq.com:UK1 (uk1.datadoghq.com)
		// +ui:optionLabel=datadoghq.eu:EU1 (datadoghq.eu)
		// +ui:optionLabel=ddog-gov.com:US1-FED (ddog-gov.com)
		// +ui:optionLabel=us2.ddog-gov.com:US2-FED (us2.ddog-gov.com)
		site: *"datadoghq.com" | "us3.datadoghq.com" | "us5.datadoghq.com" | "ap1.datadoghq.com" | "ap2.datadoghq.com" | "uk1.datadoghq.com" | "datadoghq.eu" | "ddog-gov.com" | "us2.ddog-gov.com"
	}

	_get: http.#Get & {$params: url: "https://ip-ranges.\(parameter.site)/"}
	_r: _get.$returns
	_body: [if _r.statusCode == 200 && json.Valid(_r.body) {json.Unmarshal(_r.body)}, {}][0]

	errs: [
		if _r.statusCode != 200 {"ip-ranges.\(parameter.site) answered \(_r.statusCode)"},
		if _r.statusCode == 200 && !json.Valid(_r.body) {"ip-ranges.\(parameter.site) did not answer JSON"},
	]

	output: {
		version:  *_body.version | 0
		modified: *_body.modified | ""
		ranges: {
			for k, v in _body if k != "version" && k != "modified" {
				(k): {
					ipv4: *v.prefixes_ipv4 | []
					ipv6: *v.prefixes_ipv6 | []
				}
			}
		}
	}
}
