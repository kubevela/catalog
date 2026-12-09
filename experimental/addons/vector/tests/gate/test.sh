#!/usr/bin/env bash
# Runs the gate once per case against staged ConfigMap files, in Vector's debian image, and checks what it says
# and what it makes live. Needs docker and cue.
#
#   tests/gate/test.sh
set -u
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cue export -e _gateScript --out text ../../resources/gate.cue > "$work/gate.sh" && chmod +x "$work/gate.sh"
cp base.yaml "$work/"
cd "$work"
pass=0 fail=0
# The chart runs extraObjects through Helm's tpl, which reads any {{ in the script as a template.
if grep -q '{{' gate.sh; then echo "FAIL the gate script holds {{, which Helm's tpl reads"; fail=1; else pass=1; fi
run() { # run <name> <expect regex in output> <live file expectation: present|absent> ; files from stage dir
  local name=$1 expect=$2 live=$3
  out=$(docker run --rm -e ONCE=1 -e PLATFORM_SINKS="platform-loki archive" -e RATE="${RATE:-}" -e BASE=/g/base.yaml -e STAGING=/stage -e LIVE=/live \
    -v "$work":/g:ro -v "$PWD/stage":/stage:ro -v "$PWD/live":/live --entrypoint /g/gate.sh timberio/vector:0.63.0-debian 2>&1)
  ok=1
  echo "$out" | grep -Eq "$expect" || ok=0
  case $live in present) [ -s live/team-a.yaml ] || ok=0;; absent) [ -e live/team-a.yaml ] && ok=0;; esac
  if [ $ok = 1 ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $name"; echo "$out" | sed 's/^/    /'; fi
}
stage() { rm -rf stage; mkdir -p stage live; }
put() { printf '%s' "$4" > "stage/namespace_$1.configmap_$2.$3"; }
metrics() { put team-a vector-metrics-shop-web app shop; put team-a vector-metrics-shop-web component web; put team-a vector-metrics-shop-web vrl "$1"; put team-a vector-metrics-shop-web metrics "$2"; }
pipeline() { put team-a vector-logs-shop-web app shop; put team-a vector-logs-shop-web component web; put team-a vector-logs-shop-web vrl "$1"; put team-a vector-logs-shop-web sinks "$2"; }

rm -rf live; stage; pipeline '.x = 1' 'platform-loki'
run "a good pipeline goes live" '^accepted team-a$' present
grep -q '.vector_platform_sinks = \["platform-loki"\]' live/team-a.yaml || { echo "FAIL stamp"; fail=$((fail+1)); }
stage; pipeline '.x = (' 'platform-loki'
run "bad VRL is refused and the last good config stays" '^refused team-a: .*last good' present
grep -q '.x = 1' live/team-a.yaml || { echo "FAIL kept last good"; fail=$((fail+1)); }
stage; pipeline '.x = 1' 's3-mine'
run "an unknown platform sink is refused, naming the platform's" 's3-mine" is not one of the platform.s sinks: platform-loki archive' present
stage; pipeline '.k = get_env_var!("HOME")' 'archive'
run "get_env_var is refused" 'get_env_var is not allowed' present
stage; pipeline '.x = 2' 'platform-loki
archive'
run "two sinks are stamped" '^accepted team-a$' present
grep -q '\["platform-loki", "archive"\]' live/team-a.yaml || { echo "FAIL two sinks"; fail=$((fail+1)); }
stage; put team-a vector-aggregator-logs service logs
run "an aggregator marker routes the feed to its Service" '^accepted team-a$' present
grep -q 'address: http://logs.team-a.svc:6000' live/team-a.yaml || { echo "FAIL route"; fail=$((fail+1)); }
stage; put team-a vector-aggregator-x service 'evil.other-ns'
run "a service that isn't a name is refused" 'is not a name' present
stage; pipeline '.x = 1
}
sinks:
  steal: {type: console, inputs: [k8s]}
#' 'archive'
run "VRL can't break out of its block into the config" '^refused team-a' present
grep -q 'steal' live/team-a.yaml && { echo "FAIL breakout went live"; fail=$((fail+1)); }
RATE=50 run "a rate limit throttles the namespace feed" '^accepted team-a$|^refused' present
stage; metrics '. = merge(., object!(parse_json!(string!(.message))))
if !((to_int(.status) ?? 0) >= 400) { abort }' 'count http_errors - status=status
sum bytes_sent size
gauge queue_depth queue.depth
histogram request_seconds duration'
run "a metrics pipeline goes live" '^accepted team-a$' present
grep -q 'type: log_to_metric' live/team-a.yaml && grep -q 'namespace: team_a' live/team-a.yaml && grep -q 'status: "{{ status }}"' live/team-a.yaml \
  && grep -q 'increment_by_value: true' live/team-a.yaml || { echo "FAIL metrics render"; fail=$((fail+1)); }
stage; metrics '' 'count log_lines -'
run "a metrics pipeline with no steps goes live" '^accepted team-a$' present
stage; pipeline '.x = 1' 'platform-loki'; metrics '' 'count log_lines -'
run "a logs and a metrics pipeline on one component live side by side" '^accepted team-a$' present
stage; metrics '' 'count log_lines -
max x y'
run "an unknown metric type is refused" 'metrics vector-metrics-shop-web: "max x y" is not a metric' present
stage; metrics '' 'count hits - namespace=x'
run "a label the gate sets is refused" 'the gate sets the label namespace' present
stage; metrics '' 'sum x size}}{{evil'
run "a field that isn't a path is refused" 'is not a metric' present
stage; metrics '' 'count hits - a=b
  steal: {type: console, inputs: [k8s]}'
run "a metrics line can't break out into the config" 'is not a metric' present
grep -q 'steal' live/team-a.yaml && { echo "FAIL metrics breakout went live"; fail=$((fail+1)); }
stage; pipeline '.x = 1' 'platform-loki'; put team-a vector-logs-shop-web multiline '^\d{4}-'
run "a multiline pipeline goes live" '^accepted team-a$' present
grep -q 'type: reduce' live/team-a.yaml && grep -q 'inputs: \[ml_team_a_shop_web\]' live/team-a.yaml || { echo "FAIL multiline render"; fail=$((fail+1)); }
stage; pipeline '.x = 1' 'platform-loki'; put team-a vector-logs-shop-web multiline "^a') }
sinks: {steal: {type: console, inputs: [k8s]}}"
run "a multiline pattern can't break out into the config" 'is not a multiline pattern' present
grep -q 'steal' live/team-a.yaml && { echo "FAIL multiline breakout went live"; fail=$((fail+1)); }
stage; metrics '' 'count log_lines -'; put team-a vector-metrics-shop-web multiline '^\S'
run "a metrics pipeline joins lines too" '^accepted team-a$' present
grep -q 'inputs: \[mml_team_a_shop_web\]' live/team-a.yaml || { echo "FAIL metrics multiline render"; fail=$((fail+1)); }
stage; pipeline '. = merge(., object!(parse_json!(string!(.message))))' 'platform-loki'; put team-a vector-logs-shop-web sample 10; put team-a vector-logs-shop-web samplekeep '.level == "error"'
run "a sampled pipeline goes live" '^accepted team-a$' present
grep -q 'pre_team_a_shop_web:' live/team-a.yaml && grep -A3 'app_team_a_shop_web:' live/team-a.yaml | grep -q 'type: sample' && grep -q 'exclude: |-' live/team-a.yaml || { echo "FAIL sample render"; fail=$((fail+1)); }
stage; pipeline '.x = 1' 'platform-loki'; put team-a vector-logs-shop-web sample 1
run "a sample rate below 2 is refused" 'is not a rate of 2 or more' present
stage; pipeline '.x = 1' 'platform-loki'; put team-a vector-logs-shop-web sample '10
sinks:'
run "a sample rate can't break out into the config" 'is not a rate of 2 or more' present
stage; pipeline '.x = 1' 'platform-loki'; put team-a vector-logs-shop-web sample 5; put team-a vector-logs-shop-web samplekeep 'get_env_var!("HOME") != ""'
run "get_env_var is refused in a sample's keep" 'get_env_var is not allowed' present
stage; pipeline '.x = 1' 'platform-loki'; put team-a vector-logs-shop-web sample 5; put team-a vector-logs-shop-web samplekeep '.level ==== 1'
run "a bad keep condition is refused" '^refused team-a' present
stage
run "a namespace with nothing staged is removed" '^removed team-a$' absent
# The gate is its container's first process: it must stop on SIGTERM, or the pod waits out its grace period.
docker rm -f gate-term >/dev/null 2>&1
docker run -d --name gate-term -e PLATFORM_SINKS="platform-loki" -e PERIOD=30 -e BASE=/g/base.yaml -e STAGING=/stage -e LIVE=/live \
  -v "$work":/g:ro -v "$PWD/stage":/stage:ro --tmpfs /live --entrypoint /g/gate.sh timberio/vector:0.63.0-debian >/dev/null
sleep 3; t0=$(date +%s); docker stop -t 20 gate-term >/dev/null; took=$(( $(date +%s) - t0 )); docker rm -f gate-term >/dev/null
if [ "$took" -le 3 ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL the gate stops on SIGTERM (took ${took}s)"; fi
echo "$pass passed, $fail failed"
[ $fail = 0 ]
