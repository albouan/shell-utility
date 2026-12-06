#!/usr/bin/env bash

# ==============================================================================
# Script Name:     7zArchiver.sh
# Description:     For each given item X, create X.7z and X.7z.sha256 beside it
# Target OS:       macOS 13+ (Apple's BSD diff with --no-dereference)
# Requirements:    Bash 5.0+, 7-Zip 25+ (brew install sevenzip)
#
# Usage:           7zArchiver.sh [--terminal | --workflow] [--roundtrip] [--] ITEM...
#   --terminal     (default) print all messages to stdout; exit 1 on any failure
#   --workflow     show messages as dialogs; always exit 0 (for Automator)
#   --roundtrip    verify by extracting each archive and comparing it with the item;
#                  slower, and needs free space for one more copy of the item
#
# Automator Quick Action -> "Run Shell Script"
#   Shell: /bin/bash   Pass input: as arguments   Receives: files or folders in Finder
#   export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
#   exec "$HOME/WS/Code/shell-utility/7zArchiver.sh" --workflow "$@"
#
# Safety guarantees:
#   - Never overwrites, appends to, or deletes any existing file. Once an archive is
#     placed beside the item it is never removed, even if its checksum can't be placed.
#   - Builds in a private temp folder beside the item, then publishes with an atomic
#     no-replace hard link, so a half-written archive never appears under the real name.
#   - Tests every archive (CRC check of every entry) before publishing it.
#     With --roundtrip, extracts it and compares it with the original instead, so
#     it is known to hold exactly the item (contents, names, folders, symlinks), and
#     files changed while compressing or items 7z can't hold (named pipes) fail.
#   - Treats 7-Zip warnings (e.g. an unreadable file that was skipped) as failures.
#   - Filenames are never spliced into AppleScript source, and can't be read by 7-Zip
#     as switches, wildcards or list files.
#   - Temp files are removed on success, failure, or interruption; stopping the
#     action (or Ctrl-C) stops 7-Zip at once.
#   - Finder's .DS_Store files are left out of every archive.
#
# exFAT / FAT32 / shares without native extended attributes (detected, not guessed):
#   - macOS's hidden "._*" companion files are left out of the archive, and none are
#     left beside the new .7z and .sha256 files.
#   - The volume's fake permissions (rwx------ on everything) aren't stored, unless
#     the item contains symlinks (7-Zip needs stored attributes to keep links as links).
#   - Hard links aren't supported there, so publishing falls back to a no-replace move.
#
# How it works: for each item, archive_one runs these steps in order. The first
# that fails stops that item, and its reason goes into the final report.
#   1. resolve_item     absolute path of the item, names of the new files
#   2. check_item       refuse what mustn't be archived or would overwrite something
#   3. make_work_dir    private temp folder beside the item (cleanup removes it)
#   4. setup_exfat      only on volumes with "._*" companion files (exFAT, ...)
#   5. list_exclusions  .DS_Store (and "._*") files to leave out
#   6. compress         7zz a, into the temp folder
#   7. test_archive     7zz t, or round_trip with --roundtrip
#   8. make_checksum    X.7z.sha256, in the temp folder
#   9. publish_both     place both beside the item, never replacing anything
#
# Restoring: 7zz x -snl -snld20 X.7z
#   Without -snld20, 7-Zip silently skips symlinks with ".." in their target and
#   rewrites absolute ones (/etc) to point inside the output folder.
#   Not stored: extended attributes (Finder tags, comments), ACLs, file flags.
# ==============================================================================

set -euo pipefail

if [ -z "${BASH_VERSION:-}" ] || ((${BASH_VERSION%%.*} < 5)); then
	echo "Error: This script requires bash version 5.0 or higher." >&2
	echo "You are using: $BASH_VERSION" >&2
	exit 1
fi

set -o noclobber                       # extra guard: ">" never replaces a file
unset CDPATH                           # "cd dir" must not wander off or print
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 # Automator often runs with the C locale,
                                       # which garbles non-ASCII filenames inside 7zz
start_us=${EPOCHREALTIME//[!0-9]/}     # microseconds, for the elapsed-time report

mode=terminal roundtrip=0
while (($#)); do
	case $1 in
	--workflow) mode=workflow ;;
	--terminal) mode=terminal ;;
	--roundtrip) roundtrip=1 ;;
	--) shift; break ;;
	*) break ;;
	esac
	shift
done

# ---------------------------------------------------------------- helpers

# show_dialog TITLE ICON(note|caution|stop) MESSAGE
# Terminal: print to stdout. Workflow: the message travels to osascript as an
# argument, never as AppleScript code, so quotes, backslashes or anything else
# in filenames can't break or inject into the script.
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

# Human-readable size, 1024-based like Finder's older convention (rounded)
format_size() {
	local -i b=$1 t
	if ((b < 1024)); then
		printf '%d B' "$b"
	elif ((b < 1048576)); then
		t=$(((b * 10 + 512) / 1024)) # tenths of a KB
		printf '%d.%d KB' $((t / 10)) $((t % 10))
	elif ((b < 1073741824)); then
		t=$(((b * 10 + 524288) / 1048576)) # tenths of a MB
		printf '%d.%d MB' $((t / 10)) $((t % 10))
	else
		t=$(((b * 100 + 536870912) / 1073741824)) # hundredths of a GB
		printf '%d.%02d GB' $((t / 100)) $((t % 100))
	fi
}

# format_duration MICROSECONDS
format_duration() {
	local -i us=$1 cs
	if ((us < 1000000)); then
		printf '%d ms' $(((us + 500) / 1000))
	elif ((us < 60000000)); then
		cs=$(((us + 5000) / 10000)) # hundredths of a second
		printf '%d.%02d s' $((cs / 100)) $((cs % 100))
	else
		printf '%dm %02ds' $((us / 60000000)) $((us / 1000000 % 60))
	fi
}

# publish SRC DST — put SRC at DST only if DST does not exist. Never replaces anything.
publish() {
	local src=$1 dst=$2
	/bin/ln -- "$src" "$dst" 2>/dev/null && return 0 # atomic; fails if DST exists
	[[ -e $dst || -L $dst ]] && return 1
	# Volumes without hard links (exFAT, some SMB shares): no-clobber rename instead.
	/bin/mv -n -- "$src" "$dst" 2>/dev/null || return 1
	[[ ! -e $src ]] # mv -n exits 0 even when it declines, so confirm it moved
}

# Best single line from a 7-Zip log to explain a failure. Only 7-Zip's own
# message formats are matched, never loose words, which could also match the
# archive's name in lines like "Creating archive: .../Workspace.7z":
#   1. "./item/file : errno=13 : Permission denied"  (names the file)
#   2. "ERROR: CRC Failed : item/file", "WARNING: Cannot open 1 file"
#   3. otherwise the log's last line
log_reason() {
	local line=""
	line=$(/usr/bin/grep -m1 -E ' : errno=[0-9]+ : ' "$1" 2>/dev/null) ||
		line=$(/usr/bin/grep -m1 -E '^(ERROR|WARNING): ' "$1" 2>/dev/null) ||
		line=$(/usr/bin/grep -v '^[[:space:]]*$' "$1" 2>/dev/null | /usr/bin/tail -n 1) || true
	printf '%s\n' "${line:-no details}"
}

# ---------------------------------------------------------------- temp cleanup

work_dir="" job_pid=""
cleanup() {
	# Stop a running 7zz/diff first, and wait for it to let go of its files.
	if [[ -n $job_pid ]]; then
		kill -TERM "$job_pid" 2>/dev/null || true
		wait "$job_pid" 2>/dev/null || true
		job_pid=""
	fi
	# Only ever remove a folder this script created with mktemp.
	if [[ -n $work_dir && $work_dir == */.7z-work.* && -d $work_dir ]]; then
		remove_tree "$work_dir"
	fi
	work_dir=""
}
trap cleanup EXIT
trap 'cleanup; quit 130' INT TERM HUP

# remove_tree DIR — rm -rf, even when the test extraction recreated read-only
# folders from the item (find doesn't follow symlinks, so only our files change).
remove_tree() {
	/usr/bin/find "$1" -type d ! -perm -u+rwx -exec /bin/chmod u+rwx {} + 2>/dev/null || true
	/bin/rm -rf -- "$1"
}

# run DIR OUT CMD ARGS... — run CMD from DIR, appending its output to file OUT.
# It runs in the background and the shell waits for it: bash only runs a trap
# after a foreground command finishes, but it interrupts "wait" at once,
# so Stop/Cancel kills 7zz or diff right away instead of after a long job.
run() {
	local dir=$1 out=$2 rc=0
	shift 2
	(cd -- "$dir" && exec "$@") </dev/null >>"$out" 2>&1 &
	job_pid=$!
	wait "$job_pid" || rc=$?
	job_pid=""
	return "$rc"
}

# ---------------------------------------------------------------- the steps
#
# Each step returns 0, or 1 with the reason in REPLY. They share the variables
# declared local in archive_one (bash lets called functions see them).

# 1. resolve_item PATH — set src (absolute, symlinks not resolved), parent, name,
#    and the names of the new files: archive (full path), base, sha_name
resolve_item() {
	src=$1
	while [[ $src == ?*/ ]]; do src=${src%/}; done
	[[ $src != *$'\n'* ]] || { REPLY="name contains a line break"; return 1; }
	[[ -e $src || -L $src ]] || { REPLY="no longer exists"; return 1; }

	name=${src##*/}
	case $name in
	. | ..) parent=$src name="" ;;
	*) [[ $src == */* ]] && parent=${src%/*} || parent=. ;;
	esac
	parent=$(cd -- "${parent:-/}" 2>/dev/null && pwd -L) ||
		{ REPLY="can't write to its folder"; return 1; }
	if [[ -z $name ]]; then # "." or "..": archive that folder by its real name
		name=${parent##*/}
		parent=${parent%/*}
	fi
	[[ -n $name ]] || { REPLY="refusing to archive the whole disk"; return 1; }
	parent=${parent:-/}
	src=${parent%/}/$name
	archive="$src.7z"
	base=${archive##*/}
	sha_name="$base.sha256"
}

# 2. check_item — refuse what mustn't be archived, or would overwrite something
check_item() {
	[[ -d $parent && -w $parent ]] || { REPLY="can't write to its folder"; return 1; }
	[[ ! -e $archive && ! -L $archive ]] || { REPLY="$base already exists"; return 1; }
	[[ ! -e $archive.sha256 && ! -L $archive.sha256 ]] || { REPLY="$sha_name already exists"; return 1; }
	[[ ! ($name == .DS_Store && -f $src) ]] ||
		{ REPLY="is Finder's hidden view-settings file, not archived"; return 1; }
}

# 3. make_work_dir — private temp folder beside the item, so publishing is a
#    same-volume link/rename; cleanup removes it. Sets work_dir and log.
make_work_dir() {
	work_dir=$(/usr/bin/mktemp -d "$parent/.7z-work.XXXXXX" 2>/dev/null) ||
		{ work_dir=""; REPLY="couldn't create a temporary folder"; return 1; }
	log="$work_dir/7zz.log"
	: >"$log"

	# Fail now, not after a long compression, if the folder can't hold the
	# longest new name (name.7z.sha256). Limits differ per file system, so try it.
	if ! { : >"$work_dir/$sha_name"; } 2>/dev/null; then
		REPLY="name is too long to add .7z.sha256 to it"; return 1
	fi
	/bin/rm -f -- "${work_dir:?}/${sha_name:?}"
}

# 4. setup_exfat — exFAT, FAT32 and some network shares have no native extended
#    attributes, so macOS keeps them in hidden "._name" companion files beside
#    each item. Detect that by tagging a probe file in our temp folder and looking
#    for its companion; it works for any file system, whatever it's called.
#    Sets appledouble=1 there, and adjusts junk_test and opts.
setup_exfat() {
	: >"$work_dir/probe"
	/usr/bin/xattr -w com.local.archive.probe 1 "$work_dir/probe" 2>/dev/null &&
		[[ -e $work_dir/._probe ]] || return 0 # a normal volume: nothing to do
	appledouble=1

	[[ $name != ._* ]] ||
		{ REPLY="is a hidden macOS metadata file (._*), not archived"; return 1; }
	# A leftover companion would be adopted as the new file's metadata.
	[[ ! -e $parent/._$base && ! -L $parent/._$base ]] ||
		{ REPLY="a leftover ._$base exists (run dot_clean on the folder)"; return 1; }
	[[ ! -e $parent/._$sha_name && ! -L $parent/._$sha_name ]] ||
		{ REPLY="a leftover ._$sha_name exists (run dot_clean on the folder)"; return 1; }
	# Leave the companions out of the archive.
	junk_test=('(' "${junk_test[@]}" ')' -o -name '._*')
	# These volumes have no real Unix permissions (everything reads as
	# rwx------), so don't store them: extracted files get normal defaults.
	# Except when the item holds symlinks: without stored attributes 7-Zip
	# can't mark them as links, and they'd extract as plain text files.
	[[ -n $(cd -- "$parent" && /usr/bin/find "./$name" -type l -print -quit 2>/dev/null) ]] ||
		opts+=(-mtr=off)
}

# 5. list_exclusions — write the files matching junk_test to exclude.txt for 7zz.
#    -spd makes exclusion patterns literal too, so list each path exactly:
#      - find's names are passed through byte for byte, so decomposed Unicode
#        (u + ¨) still matches what 7zz reads
#      - find doesn't follow symlinked folders, matching -snl
#      - each line is quoted, or 7zz trims leading/trailing spaces in names
list_exclusions() {
	local -a junk
	mapfile -d '' -t junk < <(cd -- "$parent" && /usr/bin/find "./$name" '(' "${junk_test[@]}" ')' -print0 2>/dev/null)
	junk=("${junk[@]#./}")
	[[ ${junk[*]} != *$'\n'* ]] ||
		{ REPLY="a file inside has a line break in its name"; return 1; }
	if ((${#junk[@]})); then
		printf '"%s"\n' "${junk[@]}" >"$work_dir/exclude.txt"
		opts+=(-scsUTF-8 "-x@$work_dir/exclude.txt")
	fi
}

# 6. compress — create the archive in the temp folder. Runs from the parent so
#    the archive holds just "name/...".
#      ./name : a leading "-" or "@" can't be taken as a switch or list file
#      -spd   : no wildcard matching, so "*" and "?" in names are literal
#      -snl   : store symlinks as links instead of following them out of the tree
compress() {
	local -i rc=0
	run "$parent" "$log" "$SEVEN_ZIP" "${opts[@]}" -- "$work_dir/$base" "./$name" || rc=$?
	if ((rc == 1)); then
		REPLY="7-Zip warning, some files would be missing: $(log_reason "$log")"; return 1
	elif ((rc != 0)); then
		REPLY="7-Zip failed (exit $rc): $(log_reason "$log")"; return 1
	fi
	[[ -s $work_dir/$base ]] || { REPLY="7-Zip produced an empty archive"; return 1; }
}

# 7. test_archive — by default a CRC check of every entry; with --roundtrip a
#    full extraction compared with the item (see round_trip).
#    -spd and a relative path: 7-Zip would expand "*" in the folder's path.
test_archive() {
	if ((roundtrip)); then
		round_trip
	else
		run "$work_dir" "$log" "$SEVEN_ZIP" t -spd -bd -- "$base" ||
			{ REPLY="archive failed its integrity test: $(log_reason "$log")"; return 1; }
	fi
}

# round_trip — prove the archive holds exactly the item. Extract it (which
# CRC-checks every entry) and compare: contents, names, empty folders, symlinks
# and their targets. Catches files that changed while compressing, and anything
# stored wrong. The files left out on purpose (junk_test) are skipped here too.
# Needs free space for a full extra copy of the item, and takes longer.
round_trip() {
	local check_dir link target reason
	local -a diff_skip=(-x .DS_Store)
	# -snld20: extract every symlink as stored; by default 7-Zip skips links
	# with ".." in them. Safe here: the archive was just made from a real
	# folder, so nothing in it can be written through a link.
	run "$work_dir" "$log" "$SEVEN_ZIP" x -spd -snl -snld20 -bd -ocheck -- "$base" ||
		{ REPLY="archive failed its test extraction: $(log_reason "$log")"; return 1; }
	# 7-Zip extracts absolute link targets below the output folder ("/etc" turns
	# into "/private/.../check/etc"); undo exactly that, so they compare with the originals.
	check_dir=$(cd -- "$work_dir/check" && pwd -P)
	while IFS= read -r -d '' link; do
		target=$(/usr/bin/readlink -- "$link")
		if [[ $target == "$check_dir/"* ]]; then
			/bin/ln -sfh -- "${target#"$check_dir"}" "$link"
		fi
	done < <(/usr/bin/find "$work_dir/check" -type l -print0)
	if ((appledouble)); then diff_skip+=(-x '._*'); fi
	if [[ -L $src ]]; then # diff follows links given as arguments, so compare targets
		[[ -L $work_dir/check/$name &&
			$(/usr/bin/readlink -- "$src") == "$(/usr/bin/readlink -- "$work_dir/check/$name")" ]] ||
			{ REPLY="archive doesn't match the original: the link's target differs"; return 1; }
	else
		# diff only prints some differences (e.g. a named pipe stored as a plain
		# file) without failing, so any output at all counts as a mismatch.
		run "$work_dir" "$work_dir/diff.txt" /usr/bin/diff -rq --no-dereference "${diff_skip[@]}" \
			-- "$src" "$work_dir/check/$name" || true
		if [[ -s $work_dir/diff.txt ]]; then
			reason=$(/usr/bin/head -n 1 "$work_dir/diff.txt")
			REPLY="archive doesn't match the original: ${reason//"$work_dir/check/"/archive:}"; return 1
		fi
	fi
	remove_tree "$work_dir/check" # free the space before the next item
	return 0
}

# 8. make_checksum — X.7z.sha256 with a bare filename, so it verifies from the
#    final folder; checked right away
make_checksum() {
	if ! { (cd -- "$work_dir" && /usr/bin/shasum -a 256 -- "$base") >"$work_dir/$sha_name" 2>/dev/null &&
		[[ -s $work_dir/$sha_name ]] &&
		(cd -- "$work_dir" && /usr/bin/shasum -a 256 -c --status -- "$sha_name") 2>/dev/null; }; then
		REPLY="checksum creation failed"; return 1
	fi
}

# 9. publish_both — place the archive, then the checksum, beside the item; sets
#    the result line in REPLY. Once placed, the archive is never removed: it has
#    already passed its test, so if the checksum can't be placed the archive is
#    kept and the item is reported as failed.
publish_both() {
	local size
	# On companion-file volumes, drop our files' "._" companions first so
	# they don't travel along and clutter the folder on Windows/Linux.
	if ((appledouble)); then
		/bin/rm -f -- "${work_dir:?}/._$base" "${work_dir:?}/._$sha_name" 2>/dev/null || true
	fi
	publish "$work_dir/$base" "$archive" ||
		{ REPLY="couldn't place $base (name taken meanwhile, or folder not writable)"; return 1; }
	publish "$work_dir/$sha_name" "$archive.sha256" ||
		{ REPLY="couldn't place $sha_name; $base was kept (tested OK) but has no checksum file"; return 1; }

	size=$(/usr/bin/stat -f %z -- "$archive" 2>/dev/null) || size=0
	REPLY="• $base ($(format_size "$size"))"
}

# ---------------------------------------------------------------- one item

# archive_one PATH — run the steps above for one item, stopping at the first
# that fails. Returns 0 with a result line in REPLY, or 1 with the reason.
archive_one() {
	local src parent name archive base sha_name log
	local -i appledouble=0
	local -a opts=(a -t7z -spd -snl -bd)         # 7zz options; steps may add to them
	local -a junk_test=(-name .DS_Store -type f) # find test for files to leave out
	REPLY=""

	resolve_item "$1" &&
		check_item &&
		make_work_dir &&
		setup_exfat &&
		list_exclusions &&
		compress &&
		test_archive &&
		make_checksum &&
		publish_both
}

# ---------------------------------------------------------------- main

SEVEN_ZIP=""
for candidate in /opt/homebrew/bin/7zz /usr/local/bin/7zz; do # Apple silicon, Intel
	if [[ -x $candidate ]]; then SEVEN_ZIP=$candidate; break; fi
done
if [[ -z $SEVEN_ZIP ]]; then
	show_dialog "7-Zip Not Found" stop \
		"Couldn't find 7zz in /opt/homebrew/bin or /usr/local/bin."$'\n'"Install it with: brew install sevenzip"
	quit 1
fi

if (($# == 0)); then
	if [[ $mode == workflow ]]; then
		show_dialog "7z + SHA-256" caution "No files or folders were passed from Finder."
	else
		show_dialog "7z + SHA-256" caution "Usage: ${0##*/} [--terminal | --workflow] [--roundtrip] [--] ITEM..."
	fi
	quit 2
fi

created=() failures=()
for item in "$@"; do
	label=$item
	while [[ $label == ?*/ ]]; do label=${label%/}; done
	label=${label##*/}

	if archive_one "$item"; then
		created+=("$REPLY")
	else
		failures+=("• $label: $REPLY")
	fi
	cleanup
done

tested=tested
((roundtrip)) && tested="round-trip verified"
elapsed=$(format_duration $((${EPOCHREALTIME//[!0-9]/} - start_us)))

if ((${#failures[@]} == 0)); then
	show_dialog "7z + SHA-256 Complete" note \
		"Archived, $tested and checksummed ${#created[@]} item(s) in $elapsed:"$'\n'"$(join_lines "${created[@]}")"
	quit 0
fi

msg="Succeeded: ${#created[@]}   Failed: ${#failures[@]}   Time: $elapsed"
msg+=$'\n\n'"Failed (no existing files were changed):"$'\n'"$(join_lines "${failures[@]}")"
if ((${#created[@]})); then
	msg+=$'\n\n'"Created:"$'\n'"$(join_lines "${created[@]}")"
fi
show_dialog "7z + SHA-256 Completed with Errors" caution "$msg"
quit 1
