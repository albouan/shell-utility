# shell-utility

A collection of safety-first backup, archiving, and SHA-256 integrity utilities across **Android**, **macOS**, and **Linux**. Each tool focuses on offline operation, explicit reporting, and protecting files against silent bit rot or accidental overwrites.

---

## 📦 Mini-Apps at a Glance

| Utility | Platform | Primary Job | Artifacts |
| :--- | :--- | :--- | :--- |
| **HashOTG** | Android (incl. USB OTG & SD cards) | Creates (`.sha256` sidecars), verifies, and searches SHA-256 fingerprints with notifications | [Releases](https://github.com/albouan/shell-utility/releases): `HashOTG.apk`, `HashOTG.pdf` |
| **BackupManager.sh** | macOS & Linux (Debian / Raspberry Pi OS) | Cross-disk tree comparisons, SHA-256 audits, and atomic `rsync` refreshes with `.old`/`.refreshing` recovery | [`BackupManager.sh`](BackupManager.sh), [`BackupManager.md`](BackupManager.md) |
| **7zArchiver.sh** | macOS 13+ | Builds verified `.7z` archives and `.7z.sha256` checksums with no-overwrite publishing and exFAT `._*` handling | [`7zArchiver.sh`](7zArchiver.sh), [`7zArchiver.md`](7zArchiver.md) |
| **SHAVerifier.sh** | macOS | Strict SHA-256 format validation and failure-first verification from Terminal or Finder | [`SHAVerifier.sh`](SHAVerifier.sh), [`SHAVerifier.md`](SHAVerifier.md) |

---

## 🧭 Which Tool Should I Use?

* **Checking or fingerprinting files on Android / USB OTG drives:** Use **HashOTG** (v2026.12) to write and verify per-file `.sha256` sidecars or look up a downloaded file's 64-character SHA-256 hash.
* **Auditing or refreshing backups across multiple mounted drives:** Use **BackupManager.sh** (v26.12) for **Verify**, **Verify Tree**, and **Refresh** workflows.
* **Packaging a file or folder into a verified archive on macOS:** Use **7zArchiver.sh** (requires Bash 5.0+ and Homebrew `sevenzip` / `7zz` v25+), optionally with `--roundtrip` and `--workflow`.
* **Quickly verifying `.sha256` manifests or sidecar targets on macOS:** Use **SHAVerifier.sh** (requires Bash 5.0+, `/usr/bin/shasum`, and `/usr/bin/osascript`).

---

## 🧰 Setting Up Bash 5 on macOS

BackupManager.sh, 7zArchiver.sh, and SHAVerifier.sh need **Bash 5.0 or newer**, but macOS ships Bash 3.2. Install a current one with [Homebrew](https://brew.sh):

```sh
brew install bash
```

Each script starts with `#!/usr/bin/env bash`, so it runs with the first `bash` found in your `PATH`. The Automator snippets in the tool pages put Homebrew's folders first, so the action's **Shell: `/bin/bash`** setting can stay as it is. Running a script with an older Bash stops immediately with a version error.

---

## 📁 Repository Layout

```text
shell-utility/
├── README.md
├── COPYING
├── .gitignore
├── BackupManager.sh
├── BackupManager.md
├── 7zArchiver.sh
├── 7zArchiver.md
├── SHAVerifier.sh
└── SHAVerifier.md
```

Android distribution files are published on [GitHub Releases](https://github.com/albouan/shell-utility/releases) rather than tracked as binaries in the main tree:

* **APK:** `HashOTG.apk` (Releases)
* **User Manual:** `HashOTG.pdf` (Releases)

---

## 📖 Documentation & Quick Starts

### HashOTG (Android)
Download `HashOTG.apk` and `HashOTG.pdf` from the repository's [Releases](https://github.com/albouan/shell-utility/releases) page. It reads files to write/verify `.sha256` sidecars (skipping dot-prefixed hidden files), runs offline without internet access, and supports **Verify**, **Write**, **Search**, and **Help**.

### BackupManager.sh
See [`BackupManager.md`](BackupManager.md) for interactive menu details, GNU `rsync` requirements, and manual recovery steps for interrupted refreshes.

```sh
chmod +x BackupManager.sh
./BackupManager.sh
```

### 7zArchiver.sh
See [`7zArchiver.md`](7zArchiver.md) for `--terminal`, `--workflow`, `--roundtrip`, Automator Quick Action setup, and `7zz` restore flags (`-snl -snld20`).

```sh
chmod +x 7zArchiver.sh
./7zArchiver.sh [--terminal | --workflow] [--roundtrip] [--] ITEM...
```

### SHAVerifier.sh
See [`SHAVerifier.md`](SHAVerifier.md) for deduplicated manifest selection, Unix line-ending checks, and Automator Quick Action setup.

```sh
chmod +x SHAVerifier.sh
./SHAVerifier.sh [--terminal | --workflow] [--] ITEM...
```

---

## 📄 License

Released under the **GNU General Public License v3.0**. The full text is in [`COPYING`](COPYING).

---

## ⚠️ Disclaimer

The utilities in **albouan/shell-utility** perform file reads, checksum generation, archiving, and multi-disk storage operations. They are provided **"as is"** without warranty of any kind.

You use these tools entirely at your own risk. Always verify critical data and maintain independent backups before relying on any archive, checksum set, or refresh run. The author accepts no liability for any data loss, corruption, or system issues.