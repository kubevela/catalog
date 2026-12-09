#!/usr/bin/env bash
# Syncs the shared secret source, an ExternalSecret per Secret an addon reads, into every addon that uses it.
#
# An addon, or a test fixture in hack/addon-test/testdata/, uses it when it has
# resources/secret-source.cue. That file is replaced with hack/addon-secret-source/secret-source.cue,
# and the block in its parameter.cue between the markers below is replaced with
# hack/addon-secret-source/parameter.cue.
#
#   hack/addon-secret-source/sync.sh            sync every addon that uses it
#   hack/addon-secret-source/sync.sh --check    change nothing; exit 1 if any addon is out of step
#   hack/addon-secret-source/sync.sh -v         also name the addons already in step
#
# Exit codes: 0 in step (or synced), 1 out of step under --check, 2 usage or a broken addon.
set -euo pipefail

BEGIN='	// --- shared secret source parameters: synced from hack/addon-secret-source/parameter.cue, do not edit ---'
END='	// --- end shared secret source parameters ---'

check=0
verbose=0
for arg in "$@"; do
	case "$arg" in
	--check) check=1 ;;
	-v) verbose=1 ;;
	-h | --help)
		sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	*)
		echo "unknown argument: $arg" >&2
		exit 2
		;;
	esac
done

root=$(cd "$(dirname "$0")/../.." && pwd)
src="$root/hack/addon-secret-source"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

synced=0
stale=0
same=0
broken=0

# render_params <parameter.cue> writes parameter.cue with the marked block replaced by the shared one.
render_params() {
	awk -v begin="$BEGIN" -v end="$END" -v shared="$src/parameter.cue" '
		$0 == begin {
			print
			while ((getline line < shared) > 0) print line
			close(shared)
			skip = 1; found++; next
		}
		$0 == end { if (skip) closed++; skip = 0; print; next }
		!skip { print }
		END { if (found != 1 || closed != 1 || skip) exit 3 }
	' "$1"
}

for dir in "$root"/addons/*/ "$root"/experimental/addons/*/ "$root"/hack/addon-test/testdata/*/; do
	[ -f "$dir/resources/secret-source.cue" ] || continue
	name=${dir%/}
	name=${name#"$root"/}

	rc=0
	render_params "$dir/parameter.cue" >"$tmp/parameter.cue" || rc=$?
	if [ "$rc" != 0 ]; then
		echo "BROKEN $name: parameter.cue needs exactly one block between the shared secret source markers" >&2
		broken=$((broken + 1))
		continue
	fi

	changed=""
	cmp -s "$src/secret-source.cue" "$dir/resources/secret-source.cue" || changed="resources/secret-source.cue"
	cmp -s "$tmp/parameter.cue" "$dir/parameter.cue" || changed="${changed:+$changed, }parameter.cue"

	if [ -z "$changed" ]; then
		same=$((same + 1))
		[ "$verbose" = 1 ] && echo "ok     $name"
		continue
	fi
	if [ "$check" = 1 ]; then
		echo "STALE  $name: $changed"
		stale=$((stale + 1))
	else
		cp "$src/secret-source.cue" "$dir/resources/secret-source.cue"
		cp "$tmp/parameter.cue" "$dir/parameter.cue"
		echo "synced $name: $changed"
		synced=$((synced + 1))
	fi
done

echo "addon-secret-source: $synced synced, $stale stale, $same in step, $broken broken"
[ "$broken" = 0 ] || exit 2
[ "$stale" = 0 ] || exit 1
