# BackupManager.sh

**Version:** 26.12

A robust, multi-disk backup verification and maintenance utility designed for **macOS** and **Linux (Debian/Raspberry Pi OS)**. It ensures file integrity across multiple storage volumes by performing fast tree comparisons and deep cryptographic checksum validations.

---

## 🚀 Features

*   **Multi-Disk Integrity Checks:** Automatically detects mounted backup volumes and cross-references files across multiple disks.
*   **Cryptographic Verification:** Uses `sha256sum` (Linux) or `shasum` (macOS) to guarantee data isn't corrupted.
*   **Atomic Storage Refresh:** Safely rewrites or refreshes storage contents using temporary directories and GNU `rsync` to prevent partial-write data corruption if interrupted.
*   **Smart Filtering:** When comparing and hashing, ignores system noise such as `.DS_Store`, `._*`, `Thumbs.db`, and editor backup files ending in `~`. This filter applies to **Verify** and **Verify Tree** only; **Refresh** copies everything it finds.
*   **Parallel Processing:** Leverages background jobs for hashing and syncing across separate disks to speed up performance on multi-core systems.

---

## 💡 Interesting Use Cases

*   **(Regular Computers) Peace of Mind via Cryptographic Verification:** Regular file copy confirmations only tell you if a transfer completed, not if the data degraded later. By running deep SHA-256 cross-checks against multiple independent backup disks, you get absolute certainty that your archives are bit-for-bit identical and entirely free of silent corruption.

*   **(Raspberry Pi-Based Systems) Self-Sufficient Backup Management:** Ideal for headless, low-power storage nodes or local backup appliances running on Debian. It lets you manually manage multi-disk integrity and combat bit rot using inexpensive, off-the-shelf USB enclosures and drives without needing complex enterprise software. Note: the script's menus are interactive (`select`-based), so it requires a terminal session and is not currently suited to unattended/cron-driven automation.

---

## ▶️ Usage

```sh
chmod +x BackupManager.sh
./BackupManager.sh
```

The script scans for mounted volumes, finds backup folders common to all of them, then presents a menu.

**Which disks are used.** Every mounted volume counts as a backup disk, so unmount or eject any volume that is not part of the backup set before you start.

*   **macOS:** every volume under `/Volumes` except the boot volume and Recovery.
*   **Linux:** every mount point under `/media/$USER`, `/run/media/$USER`, and `/mnt`.
*   At least **two** volumes are required; the script exits otherwise.

A top-level folder (or file) is offered in the menu only if it exists on **all** detected disks. An unrelated third volume therefore shrinks or empties the menu. Hidden top-level items (names starting with a dot) are never offered.

*   **Verify** — Compares file trees across disks, then computes and cross-checks SHA-256 checksums for every file. If the trees differ, it reports the differences and stops before hashing. Use this for a full integrity audit.
*   **Verify Tree** — Compares file/folder listings across disks only (no checksums). Faster; use this for a quick structural sanity check.
*   **Refresh** — Atomically rewrites the backup contents on all disks (see [Refresh Interruption & Recovery](#-refresh-interruption--recovery)). Prompts for confirmation before making changes. Requires free space equal to the size of the backup, since the new copy is written alongside the original before being swapped in; the operation refuses to start if the volume is too full. Extended attributes (Finder tags, resource forks) and ACLs are preserved; if the installed GNU rsync build cannot preserve them, Refresh warns before touching anything. Creation dates and file flags are also preserved when your rsync build supports `--crtimes` / `--fileflags`; on macOS, Refresh warns if `--crtimes` is missing.
*   **Exit** — Quits the script.

> **Run Verify before Refresh.** Refresh rewrites whatever bits it reads — it does not repair anything. Auditing first means you find any corruption while you still have a known-good copy on another disk to restore from.

---

## 📋 Requirements

*   **Bash:** Version 5.0 or higher. On macOS, install it with `brew install bash`; Raspberry Pi OS (Bookworm) already ships Bash 5.2.
*   **rsync:** GNU rsync (not openrsync/BSD rsync). The script checks the `rsync --version` banner at startup and refuses to run otherwise, since openrsync — shipped as `/usr/bin/rsync` on macOS Sequoia and later — aborts the entire Refresh on a single per-file error (e.g. a permission-denied read) instead of skipping it and continuing. On macOS, install GNU rsync via Homebrew (`brew install rsync`) and keep it ahead of `/usr/bin/rsync` in `PATH`. Metadata flags are also detected at startup: if the installed GNU rsync build lacks `--xattrs`/`--acls` support, Refresh warns before touching anything.
*   **Core Utilities:** `find`, `diff`, `sort`, `awk`, `du`, `df`, `mktemp`, `wc`, `tr`, `grep`, `date`
*   **Additional dependencies (not always preinstalled, especially on minimal/Lite images):**
    *   `perl` — used to normalize file paths during comparison
    *   `shasum` (macOS) or `sha256sum` (Linux) — used for checksum verification

---

## ⚠️ Refresh Interruption & Recovery

The **Refresh** operation rewrites backup contents by rsyncing to a sibling `<path>.refreshing` directory, then swapping it into place via `mv`. If the process is killed or the system loses power during the brief window between the two `mv` calls, `<path>` may momentarily not exist, leaving `<path>.old` (the original) and/or `<path>.refreshing` (the new copy) behind instead.

This is **not silent data loss** — both copies remain on disk — and the script detects it for you. On startup it scans every mounted volume for leftover `.old`/`.refreshing` siblings and prints, per affected path, which of the three files exist and the exact command to recover:

```
⚠ Possible interrupted refresh: 1 path(s) with leftover copies.

  /Volumes/Backup1/Docs
    itself:        MISSING
    .old:          present
    .refreshing:   absent
    → Restore the pre-refresh original: mv /Volumes/Backup1/Docs.old /Volumes/Backup1/Docs
```

This scan is deliberately independent of the backup menu. A path missing from even one disk is no longer common to all of them, so it drops out of the menu entirely — meaning the state most in need of attention would otherwise be the one you could not see. Detected leftovers are also withheld from the menu, so a `.old` copy is never itself offered as a backup to verify or refresh.

Recovery is still manual, since only you can judge which copy to keep. Always verify with **Verify** or **Verify Tree** afterwards.

---

## ⚠️ Disclaimer

This script performs file and storage operations across multiple disks. It is provided **"as is"** without warranty of any kind. 

You use **BackupManager.sh** entirely at your own risk. Always maintain independent backups of your critical data before running synchronization, refresh, or maintenance routines. The author accepts no liability for any data loss, corruption, or system issues.