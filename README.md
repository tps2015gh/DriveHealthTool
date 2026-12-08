# Drive Health Check & Repair (Windows)

Four small PowerShell tools that work together:

| Program | What it does |
| --- | --- |
| `Check-Drive.ps1` | Runs a **read-only** `chkdsk <letter>:` scan, detects file-system problems, and writes a styled **HTML report** plus a **JSON result** file. |
| `Fix-Drive.ps1` | Reads that JSON result, shows the problems found, lets you **choose** the repair action, and runs the repair with confirmation and administrator elevation. |
| `Clear-StorageWarning.ps1` | Fixes the specific case where CHKDSK is clean but Windows Storage still reports **"Warning / Full Repair Needed"** (dirty volume): runs elevated `chkdsk /f`, re-checks the state, and writes a before/after HTML report. |
| `Disk-Activity-Monitor.ps1` | Small **real-time** web dashboard at `http://localhost:8765/` showing read/write MB/s, disk busy %, queue, transfers and CPU while a repair is running. Read-only. |

> [!WARNING]
> Repairs can change or move data. Back up important files first. `chkdsk /f` fixes logical errors; `chkdsk /r` also scans for bad sectors and is much slower. The check program never modifies the drive.

## Requirements

- Windows 10/11 or Windows Server
- Windows PowerShell 5.1+ or PowerShell 7+
- Administrator rights **only for the repair step** (the script can relaunch itself elevated)

## Quick start

A printable browser version is also available: [QUICKSTART.html](QUICKSTART.html).

```powershell
# 1) Check drive D: (read-only) -> out\drive-D-report.html + out\drive-D-result.json
.\Check-Drive.ps1 -DriveLetter D

# 2) Review the problems, choose a repair, and fix
.\Fix-Drive.ps1

# Or point the repair tool at a specific result file
.\Fix-Drive.ps1 -ResultPath .\out\drive-D-result.json

# 3) If CHKDSK is clean but Storage still says "Warning / Full Repair Needed":
.\Clear-StorageWarning.ps1 -DriveLetter D
#   Preview it first without changing anything:
.\Clear-StorageWarning.ps1 -DriveLetter D -DryRun

# 4) Watch live disk I/O while a repair runs -> http://localhost:8765/
.\Disk-Activity-Monitor.ps1 -DriveLetter D
```

Open `out\drive-D-report.html` in a browser to see the check results.

`Fix-Drive.ps1` presents this menu:

```text
1) Quick fix          - chkdsk /f  (logical file-system errors)
2) Full fix + sectors - chkdsk /r  (also scans for/recovers bad sectors; slower)
3) Re-run the read-only check and refresh the HTML report
4) Exit without changing anything
```

Because `chkdsk` repairs problems automatically as a batch, the "choose" step selects the **repair scope** (`/f` vs. `/r`) based on the issues the first program found, rather than ticking individual errors.

## Parameters

### Check-Drive.ps1

| Parameter | Default | Description |
| --- | --- | --- |
| `-DriveLetter` | `D` | Single drive letter to check. |
| `-OutputDirectory` | `.\out` | Where the HTML report and JSON result are written. |

### Fix-Drive.ps1

| Parameter | Description |
| --- | --- |
| `-ResultPath` | JSON file from the check. Defaults to the single result in `.\out`. |
| `-DriveLetter` | Letter used to find/create the result file. |
| `-FixMode F\|R` | Skip the menu (used internally when elevating). |
| `-Choice 1\|2\|3\|4` | Pre-answer the menu (useful for automation/testing). |
| `-AutoConfirm` | Skip the YES prompt (used internally when elevating). |
| `-NoRecheck` | Skip the verification check after repair. |

### Clear-StorageWarning.ps1

| Parameter | Default | Description |
| --- | --- | --- |
| `-DriveLetter` | `D` | Volume with the lingering warning. |
| `-DryRun` | off | Show state and the command that would run; make no changes. |
| `-Force` | off | Repair even if the volume currently looks healthy. |
| `-ForceDismount` | off | Add `/x` to force a dismount when the volume is in use. |
| `-ResultPath` | none | Optional check JSON to show the earlier verdict. |
| `-OutputDirectory` | `.\out` | Where the before/after HTML report and log are written. |
| `-NoRecheck` | off | Skip refreshing the main check report after repair. |

### Disk-Activity-Monitor.ps1

| Parameter | Default | Description |
| --- | --- | --- |
| `-DriveLetter` | `D` | Drive to watch (maps to its PhysicalDisk instance). |
| `-Port` | `8765` | Local HTTP port; the next ports are tried if busy. |
| `-HistorySize` | `60` | Seconds shown in the chart. |

Open `http://localhost:<port>/` in a browser. Use the **drive dropdown** in the page header to switch which drive is monitored while the page stays open — the sampler restarts for the selected drive and the chart resets. The page also has a **TH / EN** language toggle and an explanation under every indicator.

Endpoints: `/api/stats` (live data), `/api/drives` (available drives), `/api/target?drive=E` (switch drive), `/stop` (shut down). Press Ctrl+C in the terminal to stop it.

## Output files

- `out\drive-<letter>-report.html` — human-readable report (drive info, health, issue table, raw CHKDSK output).
- `out\drive-<letter>-result.json` — machine-readable result consumed by `Fix-Drive.ps1`.
- `out\drive-<letter>-fix-<timestamp>.txt` — log created after a repair from `Fix-Drive.ps1`.
- `out\drive-<letter>-dirty-fix-report.html` — before/after report from `Clear-StorageWarning.ps1`.
- `out\drive-<letter>-dirty-fix-<timestamp>.txt` — log from `Clear-StorageWarning.ps1`.
- `examples\sample-report.html` / `examples\sample-result.json` — **sanitized** samples with placeholders only (no real drive data).

## CHKDSK exit codes

| Code | Meaning |
| --- | --- |
| `0` | No errors found. |
| `1` | Errors found and corrected. |
| `2` | Errors found but not all corrected; the volume may need to be dismounted or the PC restarted. |
| `3` | Check could not complete (often permission related). |

## Privacy check before publishing (important)

The repository was rebuilt from sanitized files only. Real drive labels, serial
numbers, volume GUIDs and user paths are **not** present. Before you push:

```powershell
.\Check-SensitiveData.ps1          # exit 1 = findings, fix before upload
git config core.hooksPath .githooks   # install the pre-commit guard (once)
```

See [SECURITY.md](SECURITY.md) for the full policy and cleanup steps. Generated
reports and logs live in `out/`, which is git-ignored.

## Publishing this folder to a GitHub repository

The local history was rebuilt clean, so no earlier real-data commits exist. When
you are ready (and your GitHub credential is available):

```powershell
cd .\DriveHealthTool
git remote add origin https://github.com/<your-username>/<your-repo-name>.git
git branch -M main
git push -u origin main
```

A ready-to-upload `DriveHealthTool.zip` is also produced alongside this folder.
No remote or credential is configured yet. A resumable checklist is in [TODO.md](TODO.md).

## License

MIT — see [LICENSE](LICENSE).

This software is provided as-is. You are responsible for backing up your data and for the consequences of running disk repair commands.
