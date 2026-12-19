# SHAVerifier.sh

A lightweight, strict SHA-256 checksum verification utility for **macOS**. Pass it any `.sha256` file—or the file sitting next to one—and it validates the checksum format and verifies every entry, either from the terminal or directly from Finder via an Automator Quick Action.

---

## 🚀 Features

* **Flexible Item Selection:** Accepts either checksum files (`X.sha256`) or the target files (`X`) beside them. If you select both, each checksum file is deduplicated and verified only once.
* **Strict Format Validation:** Because `shasum` infers the algorithm from hash length and ignores `-a 256`, the script pre-validates every line to ensure it is a non-empty SHA-256 entry with Unix line endings before checking.
* **Nothing Silently Ignored:** Missing items, folders, and files without a matching `.sha256` file are explicitly reported as **skipped** rather than quietly dropped.
* **Failure-First Reporting:** Groups results with failures first, followed by skipped and verified items—so long reports never cut off the problems that matter most.
* **Automator & Terminal Ready:** Supports both standard terminal output (`--terminal`) and native macOS dialogs (`--workflow`), passing filenames safely as arguments rather than splicing them into AppleScript source.

---

### Accepted Checksum Format

Every line of a `.sha256` file must be a 64-character hex hash, then either two spaces or a space and `*`, then the file name (the format written by `shasum -a 256` and `sha256sum`). Names are relative to the folder containing the `.sha256` file. A final line without a trailing newline is fine.

Reported as **invalid** instead of being checked:

*   blank lines (including a trailing empty line) and `#` comment lines
*   Windows (CRLF) line endings
*   BSD-style lines such as `SHA256 (file) = hash`
*   non-SHA-256 hashes (for example SHA-1 or SHA-512)

---

## ▶️ Usage

```sh
chmod +x SHAVerifier.sh
./SHAVerifier.sh [--terminal | --workflow] [--] ITEM...
```

### Options

* **`--terminal`** *(default)* — Prints the report to stdout and exits `1` unless every item verified cleanly (`2` if no items were passed).
* **`--workflow`** — Displays the report in a single native macOS dialog box and always exits `0` (so Automator does not add a redundant error alert).

### Automator Quick Action Setup

1. Open **Automator** and create a new **Quick Action**.
2. Set **Workflow receives current** to **files or folders** in **Finder**.
3. Add a **Run Shell Script** action with:
   * **Shell:** `/bin/bash` (this can stay as is: the script's `#!/usr/bin/env bash` line and the `PATH` line below make it run with Homebrew's Bash 5)
   * **Pass input:** `as arguments`
4. Paste:

```sh
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
exec "$HOME/WS/Code/shell-utility/SHAVerifier.sh" --workflow "$@"
```

*(Adjust the path if you cloned [albouan/shell-utility](https://github.com/albouan/shell-utility) somewhere else.)*

---

## 📋 Requirements

* **macOS** (uses `/usr/bin/shasum` and `/usr/bin/osascript`)
* **Bash:** Version 5.0 or higher (macOS ships 3.2; install a current one with `brew install bash`)

---

## ⚠️ Disclaimer

This script reads files and checksum manifests to verify data integrity. It is provided **"as is"** without warranty of any kind.

You use **SHAVerifier.sh** entirely at your own risk. Always maintain independent backups of your critical data. The author accepts no liability for any data loss, corruption, or system issues.