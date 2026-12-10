package main

// _collectorFeed is the collector's feed with source datadog-agent: what the Datadog Agent sends, checked, as k8s, the
// input the gate's per-namespace feeds read. A namespace counts only when the line's log path agrees with it: a pod's
// own annotations can add tags, and can have the agent tail any file it mounts, but not move the file the line came
// from. Anything else is counted by the namespace it claimed, and dropped.
_collectorFeed: {
	sources: dd: {
		type:            "datadog_agent"
		address:         "0.0.0.0:8282"
		disable_metrics: true
		disable_traces:  true
		store_api_key:   false
	}
	transforms: {
		dd_checked: {
			type: "remap"
			inputs: ["dd"]
			source: #"""
				tags = split(string(.ddtags) ?? "", ",")
				claimed = filter(tags) -> |_i, t| { starts_with(t, "kube_namespace:") }
				claimed = unique(map_values(claimed) -> |t| { slice!(string!(t), 15) })
				dirs = filter(tags) -> |_i, t| { starts_with(t, "dirname:") }
				path = {}
				if length(dirs) == 1 {
				  path = parse_regex(string!(dirs[0]), r'^dirname:(?P<dir>/var/log/pods/(?P<ns>[a-z0-9]([-a-z0-9]*[a-z0-9])?)_(?P<pod>[a-z0-9.-]+)_(?P<uid>[0-9a-f-]+)/(?P<container>[a-z0-9-]+))$') ?? {}
				}
				ns = string(path.ns) ?? ""
				reason = ""
				if length(claimed) != 1 {
				  reason = "namespace tags"
				} else if length(dirs) != 1 {
				  reason = "path tags"
				} else if ns == "" {
				  reason = "path"
				} else if ns != claimed[0] {
				  reason = "path namespace"
				}
				if reason != "" {
				  .vector_quarantine = reason
				  .vector_claimed_namespace = if length(claimed) == 0 { "none" } else { join!(claimed, "+") }
				} else {
				  labels = {}
				  for_each(tags) -> |_i, t| {
				    kv = split(t, ":", limit: 2)
				    if length(kv) == 2 {
				      if kv[0] == "oam_app" && !exists(labels."app.oam.dev/name") { labels."app.oam.dev/name" = kv[1] }
				      if kv[0] == "oam_component" && !exists(labels."app.oam.dev/component") { labels."app.oam.dev/component" = kv[1] }
				      if kv[0] == "vector_collect" && kv[1] == "false" { .vector_skip = true }
				    }
				  }
				  .kubernetes = {"pod_namespace": ns, "pod_name": path.pod, "pod_uid": path.uid, "container_name": path.container, "pod_labels": labels}
				  .file = path.dir
				}
				"""#
		}
		k8s: {type: "filter", inputs: ["dd_checked"], condition: "!exists(.vector_quarantine) && !exists(.vector_skip)"}
		dd_quarantine: {type: "filter", inputs: ["dd_checked"], condition: "exists(.vector_quarantine)"}
		// The chart runs its config through Helm's tpl, so the braces are written for Helm to print.
		mtr__quarantine: {
			type: "log_to_metric"
			inputs: ["dd_quarantine"]
			metrics: [{
				type:  "counter"
				field: "vector_quarantine"
				name:  "quarantined_events_total"
				tags: {
					claimed_namespace: "{{ \"{{\" }} vector_claimed_namespace }}"
					reason:            "{{ \"{{\" }} vector_quarantine }}"
				}
			}]
		}
	}
}
