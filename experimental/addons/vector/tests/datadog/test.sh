#!/usr/bin/env bash
# Runs the collector's check of what the Datadog Agent sends (source datadog-agent) through `vector test`, in Vector's
# image. Needs docker and cue.
#
#   tests/datadog/test.sh
set -eu
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# The collector's sources and transforms as the addon renders them, with Helm's tpl escapes undone.
cue export -e _collectorFeed --out yaml ../../resources/collector.cue \
	| sed -e 's/{{ "{{" }}/{{/g' > "$work/config.yaml"
cp cases.yaml "$work/"
docker run --rm -v "$work":/t:ro timberio/vector:0.63.0-debian test /t/config.yaml /t/cases.yaml
