package main

// _gateScript runs beside each node agent: it builds the agent's per-namespace config from the ConfigMaps KubeVela
// writes, and makes it live only once Vector accepts it. Its own tests are in tests/gate/.
_gateScript: #"""
	#!/bin/sh
	# The gate: builds the Vector config for each namespace from the ConfigMaps the sidecar copies into $STAGING
	# (namespace_<ns>.configmap_<name>.<key>), and makes it live in $LIVE only once Vector accepts it beside the base
	# config and every other namespace's. A namespace whose new config is refused keeps its last good one.
	#
	# Per namespace: its feed (ns_<ns>, throttled to $RATE events a second when set); a route to each aggregator that
	# left a marker (key "service"); and each logs pipeline (keys app, component, vrl, sinks, multiline, sample, samplekeep), whose events go to the
	# relay stamped with the platform sinks they name; and each metrics pipeline (keys app, component, vrl, metrics),
	# whose metrics the agent serves for Prometheus. Teams never write Vector config: only VRL, inside a remap, and
	# metric lines the gate checks word by word.
	#
	# Vector reloads on any write in $LIVE, so a file there is written only when it changes.
	set -u
	STAGING=${STAGING:-/staging} LIVE=${LIVE:-/etc/vector-routes} BASE=${BASE:-/etc/vector/vector.yaml}
	PERIOD=${PERIOD:-5} RATE=${RATE:-} SCOPE=${SCOPE:-} PLATFORM_SINKS=${PLATFORM_SINKS:-}
	WORK=/tmp/gate
	# The gate is its container's first process, which gets no default handling of SIGTERM.
	trap 'exit 0' TERM INT
	mkdir -p "$WORK/refused"

	name_ok() { echo "$1" | grep -Eq '^[a-z0-9]([a-z0-9-]*[a-z0-9])?$'; }
	# id turns a Kubernetes name into a Vector component id part.
	id() { echo "$1" | tr '-' '_'; }
	val() { cat "$STAGING/namespace_$1.configmap_$2.$3" 2>/dev/null; }

	# A metrics line: type, name, the field (- for none), then label=field pairs. Nothing else reaches the config.
	PATHRE='[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)*'
	METRICRE="^(count [a-z_][a-z0-9_]* (-|$PATHRE)|(sum|gauge|histogram) [a-z_][a-z0-9_]* $PATHRE)( [a-z_][a-z0-9_]*=$PATHRE)*\$"

	# multiline <id> <input> <regex> <configmap> writes a reduce joining one container's lines from each line the
	# regex matches, or fails when the regex could end its raw string or its line.
	multiline() {
	  case "$3" in *"'"*) echo "pipeline $4: \"$3\" is not a multiline pattern: no quotes" >&2; return 1;; esac
	  [ "$(printf '%s' "$3" | wc -l)" -eq 0 ] || { echo "pipeline $4: \"$3\" is not a multiline pattern: one line" >&2; return 1; }
	  printf '  %s:\n    type: reduce\n    inputs: [%s]\n    group_by: [file]\n    starts_when: |-\n' "$1" "$2"
	  printf '      match(string(.message) ?? "", r%s%s%s)\n' "'" "$3" "'"
	  printf '    merge_strategies: {message: concat_newline}\n    expire_after_ms: 2000\n'
	}

	# metrics_pipeline <ns> <ns id> <configmap> <lines> writes a log-metrics pipeline: the component's events, its
	# steps, then log_to_metric, named mtr_* for the agent's prometheus_exporter. Each metric is prefixed with the
	# namespace and labelled with the namespace, app and component, so no namespace can pass as another.
	metrics_pipeline() {
	  local ns=$1 n=$2 cm=$3 mets=$4 app comp vrl bad p in ml
	  app=$(val "$ns" "$cm" app) comp=$(val "$ns" "$cm" component) vrl=$(val "$ns" "$cm" vrl)
	  name_ok "$app" && name_ok "$comp" || { echo "metrics $cm: app \"$app\" or component \"$comp\" is not a name" >&2; return 1; }
	  bad=$(echo "$mets" | grep -Ev "$METRICRE" | head -1)
	  [ -z "$bad" ] || { echo "metrics $cm: \"$bad\" is not a metric" >&2; return 1; }
	  bad=$(echo "$mets" | grep -Eo ' (namespace|app|component)=' | head -1 | tr -d ' =')
	  [ -z "$bad" ] || { echo "metrics $cm: the gate sets the label $bad itself" >&2; return 1; }
	  if echo "$vrl" | grep -q 'get_env_var'; then echo "metrics $cm: get_env_var is not allowed" >&2; return 1; fi
	  p="${n}_$(id "$app")_$(id "$comp")"
	  printf '  msel_%s:\n    type: filter\n    inputs: [ns_%s]\n    condition: %s\n' "$p" "$n" \
	    "'.kubernetes.pod_labels.\"app.oam.dev/name\" == \"$app\" && .kubernetes.pod_labels.\"app.oam.dev/component\" == \"$comp\"'"
	  in="msel_$p" ml=$(val "$ns" "$cm" multiline)
	  if [ -n "$ml" ]; then multiline "mml_$p" "$in" "$ml" "$cm" || return 1; in="mml_$p"; fi
	  printf '  mpre_%s:\n    type: remap\n    inputs: [%s]\n    drop_on_abort: true\n    source: |-\n' "$p" "$in"
	  if [ -n "$vrl" ]; then echo "$vrl" | sed 's/^/      /'; else echo '      .'; fi
	  printf '  mtr_%s:\n    type: log_to_metric\n    inputs: [mpre_%s]\n    metrics:\n' "$p" "$p"
	  echo "$mets" | while read -r t m f rest; do
	    case $t in count|sum) printf '      - type: counter\n';; *) printf '      - type: %s\n' "$t";; esac
	    [ "$f" = - ] && f=message
	    printf '        name: %s\n        namespace: %s\n        field: %s\n' "$m" "$n" "$f"
	    [ "$t" = sum ] && printf '        increment_by_value: true\n'
	    printf '        tags:\n          namespace: "%s"\n          app: "%s"\n          component: "%s"\n' "$ns" "$app" "$comp"
	    # The braces are printed apart: the chart reads this script through Helm's tpl.
	    for kv in $rest; do printf '          %s: "%s%s %s }}"\n' "${kv%%=*}" { { "${kv#*=}"; done
	  done
	}

	# render <ns> writes the namespace's config to stdout, or fails with the reason on stderr.
	render() {
	  local ns=$1 n cms cm svc vrl app comp named list s p sinks in ml rate keep step
	  n=$(id "$1")
	  cms=$(ls "$STAGING" | sed -n "s/^namespace_$ns\.configmap_\([a-z0-9.-]*\)\.[a-z]*\$/\1/p" | sort -u)
	  printf 'transforms:\n'
	  if [ -n "$RATE" ]; then
	    printf '  nsf_%s:\n    type: filter\n    inputs: [k8s]\n    condition: %s\n' "$n" "'.kubernetes.pod_namespace == \"$ns\"'"
	    printf '  ns_%s:\n    type: throttle\n    inputs: [nsf_%s]\n    threshold: %s\n    window_secs: 1\n' "$n" "$n" "$RATE"
	  else
	    printf '  ns_%s:\n    type: filter\n    inputs: [k8s]\n    condition: %s\n' "$n" "'.kubernetes.pod_namespace == \"$ns\"'"
	  fi
	  sinks=""
	  for cm in $cms; do
	    svc=$(val "$ns" "$cm" service)
	    if [ -n "$svc" ]; then
	      name_ok "$svc" || { echo "aggregator $cm: service \"$svc\" is not a name" >&2; return 1; }
	      sinks="$sinks
	  agg_${n}_$(id "$svc"):
	    type: vector
	    inputs: [ns_$n]
	    address: http://$svc.$ns.svc:6000
	    healthcheck: {enabled: false}
	    buffer: {type: memory, max_events: 500, when_full: drop_newest}"
	      continue
	    fi
	    mets=$(val "$ns" "$cm" metrics)
	    if [ -n "$mets" ]; then
	      metrics_pipeline "$ns" "$n" "$cm" "$mets" || return 1
	      continue
	    fi
	    vrl=$(val "$ns" "$cm" vrl) || continue
	    app=$(val "$ns" "$cm" app) comp=$(val "$ns" "$cm" component) named=$(val "$ns" "$cm" sinks)
	    name_ok "$app" && name_ok "$comp" || { echo "pipeline $cm: app \"$app\" or component \"$comp\" is not a name" >&2; return 1; }
	    [ -n "$PLATFORM_SINKS" ] || { echo "pipeline $cm: the platform has no sinks" >&2; return 1; }
	    [ -n "$named" ] || { echo "pipeline $cm: names no sink" >&2; return 1; }
	    list=""
	    for s in $named; do
	      case " $PLATFORM_SINKS " in *" $s "*) ;; *) echo "pipeline $cm: \"$s\" is not one of the platform's sinks: $PLATFORM_SINKS" >&2; return 1;; esac
	      list="$list${list:+, }\"$s\""
	    done
	    if echo "$vrl" | grep -q 'get_env_var'; then echo "pipeline $cm: get_env_var is not allowed" >&2; return 1; fi
	    p="${n}_$(id "$app")_$(id "$comp")"
	    printf '  sel_%s:\n    type: filter\n    inputs: [ns_%s]\n    condition: %s\n' "$p" "$n" \
	      "'.kubernetes.pod_labels.\"app.oam.dev/name\" == \"$app\" && .kubernetes.pod_labels.\"app.oam.dev/component\" == \"$comp\"'"
	    in="sel_$p" ml=$(val "$ns" "$cm" multiline)
	    if [ -n "$ml" ]; then multiline "ml_$p" "$in" "$ml" "$cm" || return 1; in="ml_$p"; fi
	    rate=$(val "$ns" "$cm" sample) keep=$(val "$ns" "$cm" samplekeep)
	    if [ -n "$rate" ] && ! { [ "$(printf '%s' "$rate" | wc -l)" -eq 0 ] && echo "$rate" | grep -Eq '^([2-9]|[1-9][0-9]+)$'; }; then
	      echo "pipeline $cm: sample \"$rate\" is not a rate of 2 or more" >&2; return 1
	    fi
	    if echo "$keep" | grep -q 'get_env_var'; then echo "pipeline $cm: get_env_var is not allowed" >&2; return 1; fi
	    # The relay reads app_*: a sampled pipeline's remap is pre_, and its sample is app_.
	    step="app_$p"; [ -z "$rate" ] || step="pre_$p"
	    printf '  %s:\n    type: remap\n    inputs: [%s]\n    drop_on_abort: true\n    source: |-\n' "$step" "$in"
	    echo "$vrl" | sed 's/^/      /'
	    printf '      .vector_platform_sinks = [%s]\n      .vector_namespace = "%s"\n' "$list" "$ns"
	    if [ -n "$rate" ]; then
	      printf '  app_%s:\n    type: sample\n    inputs: [pre_%s]\n    rate: %s\n' "$p" "$p" "$rate"
	      if [ -n "$keep" ]; then printf '    exclude: |-\n'; echo "$keep" | sed 's/^/      /'; fi
	    fi
	  done
	  if [ -n "$sinks" ]; then printf 'sinks:%s\n' "$sinks"; fi
	}

	while true; do
	  want=""
	  for ns in $(ls "$STAGING" 2>/dev/null | sed -n 's/^namespace_\([a-z0-9-]*\)\.configmap_.*/\1/p' | sort -u); do
	    [ -z "$SCOPE" ] || [ "$ns" = "$SCOPE" ] || continue
	    want="$want $ns"
	    out="$LIVE/$ns.yaml" new="$WORK/$ns.yaml"
	    if ! render "$ns" > "$new" 2> "$WORK/$ns.err"; then
	      reason=$(cat "$WORK/$ns.err")
	      cmp -s "$WORK/$ns.err" "$WORK/refused/$ns.err" || echo "refused $ns: $reason (last good config still live)"
	      cp "$WORK/$ns.err" "$WORK/refused/$ns.err"; continue
	    fi
	    cmp -s "$new" "$out" && continue
	    cmp -s "$new" "$WORK/refused/$ns.yaml" && continue
	    others=$(ls "$LIVE"/*.yaml 2>/dev/null | grep -v "/$ns.yaml\$")
	    if res=$(vector validate --no-environment "$BASE" $others "$new" 2>&1); then
	      cp "$new" "$out.new" && mv "$out.new" "$out"
	      rm -f "$WORK/refused/$ns.yaml" "$WORK/refused/$ns.err"
	      echo "accepted $ns"
	    else
	      cp "$new" "$WORK/refused/$ns.yaml"
	      echo "refused $ns: $(echo "$res" | grep -E '^ *x |error' | head -3 | tr '\n' ' ')(last good config still live)"
	    fi
	  done
	  for l in "$LIVE"/*.yaml; do
	    [ -e "$l" ] || continue
	    n=$(basename "$l" .yaml)
	    case " $want " in *" $n "*) ;; *) rm -f "$l"; echo "removed $n";; esac
	  done
	  [ "${ONCE:-}" = 1 ] && exit 0
	  # In the background, so a SIGTERM is handled at once, not after the sleep.
	  sleep "$PERIOD" & wait $!
	done
	"""#
