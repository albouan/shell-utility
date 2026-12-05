#!/usr/bin/env bash

# ==============================================================================
# Script Name:     SHAVerifier.sh
# Description:     Verify SHA-256 checksum files (X.sha256) for the given items
# Target OS:       macOS
# Requirements:    Bash 5.0+
#
# Usage:           SHAVerifier.sh [--terminal | --workflow] [--] ITEM...
#   --terminal     (default) print the report to stdout; exit 1 unless all verified
#   --workflow     show the report as one dialog; always exit 0 (for Automator)
#
# Each ITEM may be a checksum file (X.sha256) or the file X next to it. Each
# checksum file is checked once, in the folder where it was selected (like
# running "shasum -c" there). Items without a checksum file are reported as
# skipped, never silently ignored.
#
# Automator Quick Action -> "Run Shell Script"
#   Shell: /bin/bash   Pass input: as arguments   Receives: files or folders in Finder
#   export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
#   exec "$HOME/WS/Code/shell-utility/SHAVerifier.sh" --workflow "$@"
# ==============================================================================

set -euo pipefail

if [ -z "${BASH_VERSION:-}" ] || ((${BASH_VERSION%%.*} < 5)); then
	echo "Error: This script requires bash version 5.0 or higher." >&2
	echo "You are using: $BASH_VERSION" >&2
	exit 1
fi

unset CDPATH
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 # Automator often runs with the C locale

mode=terminal
case ${1:-} in
--workflow) mode=workflow; shift ;;
--terminal) shift ;;
esac
[[ ${1:-} == -- ]] && shift

# ---------------------------------------------------------------- helpers

# show_dialog TITLE ICON(note|caution|stop) MESSAGE
# Terminal: print to stdout. Workflow: the message travels to osascript as an
# argument, never as AppleScript code, so quotes in filenames can't break it.
show_dialog() {
	local title=$1 icon=$2 msg=$3 lines
	if [[ $mode == terminal ]]; then
		printf '%s\n%s\n' "$title" "$msg"
		return 0
	fi
	mapfile -t lines <<<"$msg"
	if ((${#lines[@]} > 25)); then
		printf -v msg '%s\n' "${lines[@]:0:24}"
		msg+="...and $((${#lines[@]} - 24)) more line(s)"
	fi
	/usr/bin/osascript - "$title" "$icon" "$msg" >/dev/null 2>&1 <<'APPLESCRIPT' || true
on run argv
	set {theTitle, theIcon, theMsg} to {item 1 of argv, item 2 of argv, item 3 of argv}
	if theIcon is "stop" then
		display dialog theMsg with title theTitle buttons {"OK"} default button "OK" with icon stop
	else if theIcon is "caution" then
		display dialog theMsg with title theTitle buttons {"OK"} default button "OK" with icon caution
	else
		display dialog theMsg with title theTitle buttons {"OK"} default button "OK" with icon note
	end if
end run
APPLESCRIPT
}

# quit STATUS — the workflow always exits 0, or Automator adds its own error alert
quit() {
	[[ $mode == workflow ]] && exit 0
	exit "$1"
}

# join_lines ITEM... — print the items separated by newlines
join_lines() {
	local IFS=$'\n'
	printf '%s' "$*"
}

# physical PATH — PATH with its folder resolved (symlinks, "..") but not its last
# part, so a selected symlink stays where it was selected
physical() {
	local dir=. name=${1##*/}
	[[ $1 == */* ]] && dir=${1%/*}
	dir=$(cd -- "${dir:-/}" && pwd -P) || return 1
	printf '%s/%s\n' "${dir%/}" "$name"
}

# check FILE.sha256 — returns 0 if every listed file matches, else 1 with a reason in REPLY.
# shasum picks the algorithm from the hash length and ignores "-a 256", so the
# format is checked here first: only SHA-256 lines ("hash  name", "hash *name",
# optionally "\"-escaped) are accepted, and the file must have at least one.
check() {
	local line out count=0 cr=$'\r'
	local re="^\\\\?[0-9a-fA-F]{64} [ *][^$cr]+\$"
	while IFS= read -r line || [[ -n $line ]]; do
		[[ $line =~ $re ]] ||
			{ REPLY="invalid checksum file (needs SHA-256 lines with Unix line endings)"; return 1; }
		((++count))
	done <"$1"
	((count)) || { REPLY="checksum file is empty"; return 1; }

	out=$(cd -- "${1%/*}/" && /usr/bin/shasum -a 256 -c --strict -- "${1##*/}" 2>&1) && return 0
	case $out in
	*": FAILED"$'\n'* | *": FAILED") REPLY="checksum mismatch" ;;
	*"FAILED open or read"*) REPLY="file to check is missing or unreadable" ;;
	*) REPLY="verification failed: ${out##*$'\n'}" ;;
	esac
	return 1
}

# ---------------------------------------------------------------- main

if (($# == 0)); then
	show_dialog "SHA-256 Verification" caution "Usage: ${0##*/} [--terminal | --workflow] [--] ITEM..."
	quit 2
fi

# Pick the checksum file for each item; report the items that have none.
sha_files=() skipped=()
declare -A seen=()
for item in "$@"; do
	label=$item
	while [[ $label == ?*/ ]]; do label=${label%/}; done
	label=${label##*/}
	if [[ ! -e $item ]]; then
		skipped+=("🟡 $label: no longer exists"); continue
	elif [[ -d $item ]]; then
		skipped+=("🟡 $label: is a folder"); continue
	elif [[ $item == *.sha256 ]]; then
		sha=$item
	elif [[ -f $item.sha256 ]]; then
		sha=$item.sha256
	else
		skipped+=("🟡 $label: no $label.sha256 beside it"); continue
	fi
	sha=$(physical "$sha") || { skipped+=("🟡 $label: can't open its folder"); continue; }
	[[ -v seen[$sha] ]] && continue
	seen[$sha]=1
	sha_files+=("$sha")
done

verified=() failed=()
for sha in "${sha_files[@]}"; do
	target=${sha##*/}
	target=${target%.sha256}
	if check "$sha"; then
		verified+=("🟢 $target: verified")
	else
		failed+=("🔴 $target: $REPLY")
	fi
done

# Failures first, so a long report never cuts them off.
report=("${failed[@]}" "${skipped[@]}" "${verified[@]}")
msg="Verified: ${#verified[@]}   Failed: ${#failed[@]}   Skipped: ${#skipped[@]}"
msg+=$'\n'"$(join_lines "${report[@]}")"

if ((${#failed[@]})); then
	show_dialog "SHA-256 Verification Failed" stop "$msg"
elif ((${#skipped[@]})); then
	show_dialog "SHA-256 Verification Incomplete" caution "$msg"
else
	show_dialog "SHA-256 Verification Passed" note "$msg"
	quit 0
fi
quit 1
