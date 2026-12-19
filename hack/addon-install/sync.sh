#!/usr/bin/env bash
# Syncs the shared chart install into every addon that uses it.
#
# An addon, or a test fixture in hack/addon-test/testdata/, uses it when it has
# resources/install.cue. That file is replaced with hack/addon-install/install.cue,
# resources/crd-job.cue with hack/addon-install/crd-job.cue, the block in its
# parameter.cue between the markers below is replaced with
# hack/addon-install/parameter.cue, and definitions/<addon>-install-check.cue is
# hack/addon-install/check.cue named for the addon (its metadata.yaml name). An addon
# with docs/ gets docs/already-running.md from hack/addon-install/already-running.md,
# with the release and namespace its _install names filled in.
#
# An addon with no chart has no resources/install.cue. One that applies CRDs with
# the CRDs Job alone has resources/crd-job.cue, which is synced; one with
# migrations/ (its guards) gets definitions/<addon>-install-check.cue, whose remove
# check clears a guard's Job and access once it has passed.
#
#   hack/addon-install/sync.sh            sync every addon that uses it
#   hack/addon-install/sync.sh --check    change nothing; exit 1 if any addon is out of step
#   hack/addon-install/sync.sh -v         also name the addons already in step
#
# Exit codes: 0 in step (or synced), 1 out of step under --check, 2 usage or a broken addon.
set -euo pipefail

BEGIN='	// --- shared install parameters: synced from hack/addon-install/parameter.cue, do not edit ---'
END='	// --- end shared install parameters ---'

check=0
verbose=0
for arg in "$@"; do
	case "$arg" in
	--check) check=1 ;;
	-v) verbose=1 ;;
	-h | --help)
		sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	*)
		echo "unknown argument: $arg" >&2
		exit 2
		;;
	esac
done

root=$(cd "$(dirname "$0")/../.." && pwd)
src="$root/hack/addon-install"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

synced=0
stale=0
same=0
broken=0

# installers <addon> sets own_type and own_usage, the type and help of installWith for an addon that offers fewer than
# all three installers, or empties them. fluxcd and argocd are installers themselves, and neither can install itself,
# so each offers the other.
installers() {
	own_type=""
	own_usage=""
	case "$1" in
	fluxcd)
		own_type='installWith: *"vela" | "argo"'
		own_usage="// +usage=What installs Flux: vela (the built-in helmchart component, the default) or argo (an Argo CD Application; needs the argocd addon 1.0.0 or later, Argo CD 3.1 or later). Not flux, as Flux can't install itself. Changing it on a running Flux hands it to the new installer in place. Don't pair argo with the argocd addon on installWith flux: each then runs the other, so neither can be disabled until argocd goes back to installWith vela, and if both go down, neither can bring the other back"
		;;
	argocd)
		own_type='installWith: *"vela" | "flux"'
		own_usage="// +usage=What installs Argo CD: vela (the built-in helmchart component, the default) or flux (a HelmRelease; needs the fluxcd addon 4.0.0 or later, Flux 2.3 or later). Not argo, as Argo CD can't install itself. Changing it on a running Argo CD hands it to the new installer in place. Don't pair flux with the fluxcd addon on installWith argo: each then runs the other, so neither can be disabled until this addon goes back to installWith vela, and if both go down, neither can bring the other back"
		;;
	esac
}

# render_params <parameter.cue> <addon> writes parameter.cue with the marked block replaced by the shared one, its
# installWith narrowed where the addon offers fewer installers.
render_params() {
	installers "$2"
	awk -v begin="$BEGIN" -v end="$END" -v shared="$src/parameter.cue" -v type="$own_type" -v usage="$own_usage" '
		$0 == begin {
			print
			n = 0
			while ((getline line < shared) > 0) block[++n] = line
			close(shared)
			# The installWith field, and the +usage line in the comments above it.
			at = 0; help = 0
			for (i = 1; i <= n; i++) if (block[i] ~ /^installWith: /) at = i
			for (i = at - 1; i > 0 && block[i] ~ /^\/\//; i--) if (block[i] ~ /^\/\/ \+usage=/) help = i
			if (type != "" && (at == 0 || help == 0)) { narrow = 1; exit }
			for (i = 1; i <= n; i++) {
				if (type != "" && i == at) print type
				else if (type != "" && i == help) print usage
				else print block[i]
			}
			skip = 1; found++; next
		}
		$0 == end { if (skip) closed++; skip = 0; print; next }
		!skip { print }
		END {
			if (narrow) exit 4
			if (found != 1 || closed != 1 || skip) exit 3
		}
	' "$1"
}

# _install_field <field> <template.cue>: the quoted value of a field directly in template.cue's _install block.
_install_field() {
	awk -v f="$1" '/^_install: \{/ {in_=1; next} in_ && /^\}/ {exit} in_ && $0 ~ "^\t" f ":[[:space:]]*\"" {sub(/^[^"]*"/, ""); sub(/".*/, ""); print; exit}' "$2"
}

for dir in "$root"/addons/*/ "$root"/experimental/addons/*/ "$root"/hack/addon-test/testdata/*/; do
	name=${dir%/}
	name=${name#"$root"/}

	# An addon with no chart: the CRDs Job, and the install check its guards' clean-up runs.
	if [ ! -f "$dir/resources/install.cue" ]; then
		[ -f "$dir/resources/crd-job.cue" ] || [ -d "$dir/migrations" ] || continue
		changed=""
		check_def=""
		if [ -f "$dir/resources/crd-job.cue" ]; then
			cmp -s "$src/crd-job.cue" "$dir/resources/crd-job.cue" || changed="resources/crd-job.cue"
		fi
		if [ -d "$dir/migrations" ]; then
			addon=$(sed -n 's/^name: *//p' "$dir/metadata.yaml" 2>/dev/null | head -1)
			if [ -z "$addon" ]; then
				echo "BROKEN $name: metadata.yaml has no name to name its install check after" >&2
				broken=$((broken + 1))
				continue
			fi
			check_def="definitions/$addon-install-check.cue"
			sed "s/__ADDON__/$addon/g" "$src/check.cue" >"$tmp/check.cue"
			cmp -s "$tmp/check.cue" "$dir/$check_def" 2>/dev/null || changed="${changed:+$changed, }$check_def"
		fi
		if [ -z "$changed" ]; then
			same=$((same + 1))
			[ "$verbose" = 1 ] && echo "ok     $name"
		elif [ "$check" = 1 ]; then
			echo "STALE  $name: $changed"
			stale=$((stale + 1))
		else
			[ ! -f "$dir/resources/crd-job.cue" ] || cp "$src/crd-job.cue" "$dir/resources/crd-job.cue"
			if [ -n "$check_def" ]; then
				mkdir -p "$dir/definitions"
				cp "$tmp/check.cue" "$dir/$check_def"
			fi
			echo "synced $name: $changed"
			synced=$((synced + 1))
		fi
		continue
	fi

	rc=0
	render_params "$dir/parameter.cue" "$(basename "$dir")" >"$tmp/parameter.cue" || rc=$?
	if [ "$rc" = 4 ]; then
		echo "BROKEN $name: hack/addon-install/parameter.cue has no installWith field with a +usage line above it to narrow" >&2
		broken=$((broken + 1))
		continue
	fi
	if [ "$rc" != 0 ]; then
		echo "BROKEN $name: parameter.cue needs exactly one block between the shared install markers" >&2
		broken=$((broken + 1))
		continue
	fi

	addon=$(sed -n 's/^name: *//p' "$dir/metadata.yaml" 2>/dev/null | head -1)
	if [ -z "$addon" ]; then
		echo "BROKEN $name: metadata.yaml has no name to name its install check after" >&2
		broken=$((broken + 1))
		continue
	fi
	check_def="definitions/$addon-install-check.cue"
	sed "s/__ADDON__/$addon/g" "$src/check.cue" >"$tmp/check.cue"

	changed=""
	cmp -s "$src/install.cue" "$dir/resources/install.cue" || changed="resources/install.cue"
	cmp -s "$src/crd-job.cue" "$dir/resources/crd-job.cue" 2>/dev/null || changed="${changed:+$changed, }resources/crd-job.cue"
	cmp -s "$tmp/parameter.cue" "$dir/parameter.cue" || changed="${changed:+$changed, }parameter.cue"
	cmp -s "$tmp/check.cue" "$dir/$check_def" 2>/dev/null || changed="${changed:+$changed, }$check_def"
	page=""
	if [ -d "$dir/docs" ]; then
		page="docs/already-running.md"
		# The release and namespace _install names in template.cue; a namespace from a parameter is its default.
		rel=$(_install_field name "$dir/template.cue")
		ns=$(_install_field namespace "$dir/template.cue")
		[ -n "$ns" ] || ns=$(sed -n 's/^[[:space:]]*namespace: \*"\([^"]*\)".*/\1/p' "$dir/parameter.cue" | head -1)
		sed -e "s/__ADDON__/$addon/g" -e "s/__RELEASE__/${rel:-$addon}/g" -e "s/__NAMESPACE__/${ns:-$addon}/g" \
			"$src/already-running.md" >"$tmp/already-running.md"
		cmp -s "$tmp/already-running.md" "$dir/$page" 2>/dev/null || changed="${changed:+$changed, }$page"
	fi

	if [ -z "$changed" ]; then
		same=$((same + 1))
		[ "$verbose" = 1 ] && echo "ok     $name"
		continue
	fi
	if [ "$check" = 1 ]; then
		echo "STALE  $name: $changed"
		stale=$((stale + 1))
	else
		cp "$src/install.cue" "$dir/resources/install.cue"
		cp "$src/crd-job.cue" "$dir/resources/crd-job.cue"
		cp "$tmp/parameter.cue" "$dir/parameter.cue"
		mkdir -p "$dir/definitions"
		cp "$tmp/check.cue" "$dir/$check_def"
		[ -z "$page" ] || cp "$tmp/already-running.md" "$dir/$page"
		echo "synced $name: $changed"
		synced=$((synced + 1))
	fi
done

echo "addon-install: $synced synced, $stale stale, $same in step, $broken broken"
[ "$broken" = 0 ] || exit 2
[ "$stale" = 0 ] || exit 1
