# 7zArchiver.sh

A safety-first archiving and checksumming utility for **macOS**. For each file or folder you pass it, it creates a verified `.7z` archive and a matching `.7z.sha256` checksum beside the original—either from the terminal or directly from Finder via an Automator Quick Action.

---

## 🚀 Features

*   **Strict No-Overwrite Safety:** Never overwrites, appends to, or deletes existing files. Archives are built in a private sibling temp folder and published using an atomic no-replace hard link (falling back to a no-clobber move on volumes without hard link support).
*   **Built-In Verification:** Every archive passes a 7-Zip CRC integrity check before it is published. Passing `--roundtrip` goes further by extracting the archive and comparing it directly against the original with `diff` to catch mid-compression changes or unsupported file types (such as named pipes).
*   **Zero Silent Warnings:** Treats 7-Zip warnings (for example, an unreadable file that was skipped) as hard failures so you never end up with a quietly incomplete archive.
*   **exFAT / FAT32 / SMB Aware:** Automatically detects volumes without native extended attributes (by probing for `._*` companion files). On those volumes it excludes `._*` files from the archive, cleans up companions beside the new `.7z` and `.sha256` files, and omits fake `rwx------` permissions unless symlinks are present.
*   **Finder Noise Filtering:** Automatically excludes `.DS_Store` files from every archive.
*   **What Is Not Stored:** macOS extended attributes (Finder tags, comments), ACLs, and file flags are not saved in the archive (see Restoring Archives below).
*   **Automator & Terminal Ready:** Supports both standard terminal output (`--terminal`) and native macOS dialogs (`--workflow`), with filenames passed safely as arguments rather than spliced into AppleScript source.

---

## ▶️ Usage

```sh
chmod +x 7zArchiver.sh
./7zArchiver.sh [--terminal | --workflow] [--roundtrip] [--] ITEM...
```

### Options

*   **`--terminal`** *(default)* — Prints all messages to stdout and exits `1` on any failure (`2` if no items were passed).
*   **`--workflow`** — Displays results in native macOS dialog boxes and always exits `0` (so Automator does not add a redundant error alert).
*   **`--roundtrip`** — Extracts each archive into the temp folder and compares it against the original (contents, names, empty folders, and symlinks) instead of only running a CRC check. Slower, and requires temporary free space for one extra copy of the item.

### What to Expect

*   If `X.7z` or `X.7z.sha256` already exists beside the item, that item fails with a message and nothing is touched; other items in the same run continue.
*   While working, the script keeps a hidden temporary folder named `.7z-work.XXXXXX` next to the item. It is removed on success, failure, Ctrl-C, or Stop. A forced kill (`kill -9`) or power loss can leave it behind; it is safe to delete.
*   A half-written archive never appears under the real name. The one exception is by design: if the archive was tested and placed but its `.sha256` file then cannot be placed, the good archive is kept, and the item is reported as failed so you know it has no checksum file.

### Automator Quick Action Setup

1. Open **Automator** and create a new **Quick Action**.
2. Set **Workflow receives current** to **files or folders** in **Finder**.
3. Add a **Run Shell Script** action with:
   * **Shell:** `/bin/bash` (this can stay as is: the script's `#!/usr/bin/env bash` line and the `PATH` line below make it run with Homebrew's Bash 5)
   * **Pass input:** `as arguments`
4. Paste:

```sh
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
exec "$HOME/WS/Code/shell-utility/7zArchiver.sh" --workflow "$@"
```

*(Adjust the path if you cloned [albouan/shell-utility](https://github.com/albouan/shell-utility) somewhere else.)*

---

## 📋 Requirements

*   **macOS:** 13 or later (requires Apple's BSD `diff` with `--no-dereference`)
*   **Bash:** Version 5.0 or higher (macOS ships 3.2; install a current one with `brew install bash`)
*   **7-Zip:** Version 25 or higher (`7zz`), installed via Homebrew:
    ```sh
    brew install sevenzip
    ```
    The script looks for `7zz` in `/opt/homebrew/bin` (Apple Silicon) and `/usr/local/bin` (Intel).

---

## 🔄 Restoring Archives

To extract an archive with symlinks preserved exactly as stored:

```sh
7zz x -snl -snld20 X.7z
```

> **Why `-snld20` matters:** Without `-snld20`, 7-Zip silently skips symlinks whose target contains `..` and rewrites absolute targets (such as `/etc`) to point inside the output folder.

Note that 7-Zip archives created by this script do **not** store macOS extended attributes (Finder tags, comments), ACLs, or file flags.

---

## ⚠️ Disclaimer

This script creates archive and checksum files directly alongside the items you pass to it. It is provided **"as is"** without warranty of any kind.

You use **7zArchiver.sh** entirely at your own risk. Always verify critical data and maintain independent backups before relying on any single archive. The author accepts no liability for any data loss, corruption, or system issues.