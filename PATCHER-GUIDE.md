# Age of Turmoil Patcher — how it works & how to push changes

Based on [xackery/eqemupatcher](https://github.com/xackery/eqemupatcher) (archived upstream, kept as the `upstream` remote).

## How it works
- Everything inside `rof/` is mirrored to players' EQ folders (same relative paths). RoF2 clients use the `rof` folder.
- On every push to `master`, GitHub Actions builds `AoTPatcher.exe`, runs filelistbuilder over `rof/`
  to create `filelist_rof.yml` (name + MD5 + size per file), and publishes a Release.
- The patcher downloads `filelist_rof.yml` from the latest Release, compares MD5s, and downloads only
  changed files from `raw.githubusercontent.com/<you>/<repo>/master/rof/...`.
- The patcher updates itself when a new `AoTPatcher.exe` is released.

## Files
| File | Purpose |
|---|---|
| `patch-files.txt` | **The list of what gets patched.** Path relative to the EQ folder, optional `= source path`. |
| `sync-patch-files.ps1` | Copies everything in the manifest into `rof/` (only changed files), reports adds/updates/orphans. |
| `rof/` | What players get. Don't hand-edit; let the sync script fill it. |
| `rof/delete.txt` | (optional, create when needed) files to **delete** from players' folders, one per line. |

## Making a change
```powershell
cd D:\AoT-Patcher

# 1. Changed spells/skills/strings in the DB? Re-export first:
#    D:\eqemuspire\bin\export_client_files.exe   (writes D:\eqemuspire\export\*.txt)
#    Changed a model/zone? Just drop it in D:\AoT as usual.

# 2. New file? Add its path to patch-files.txt  (edits to existing files need no manifest change)
.\sync-patch-files.ps1 -Scan      # lists client files changed since install that aren't in the manifest

# 3. Copy into rof\ and review what changed
.\sync-patch-files.ps1

# 4. Publish
git add -A
git commit -m "Patch: new Ruj hills sounds"
git push                           # Actions builds + releases (~3-5 min)
```

### Removing a file from players
1. Delete its line from `patch-files.txt`, then `.\sync-patch-files.ps1 -Prune` (removes it from `rof\`).
2. Add the filename to `rof\delete.txt` (e.g. `oldzone_chr.s3d`). Never list stock files you didn't ship.
3. Commit & push.

## When the patcher exe gets rebuilt
`AoTPatcher.exe` is only rebuilt when something under `EQEmu Patcher/` changed since the last release.
Patch-file-only pushes reuse the previous release's exe byte-for-byte, so players don't self-update and
Windows Defender doesn't see a new unknown file (each new build may need a fresh Microsoft false-positive
submission). If you change repo Variables like `SERVER_NAME`, force a rebuild:
**Actions → Build and Release → Run workflow → tick "force_rebuild"**.

## Limits / gotchas
- GitHub rejects files > 100 MB (script warns at 50 MB). Total repo should stay under ~1 GB; history keeps
  every old version of every file, so very frequent huge-file updates add up.
- `.gitattributes` has `rof/** -text` so git never rewrites line endings — otherwise MD5s mismatch and
  players re-download forever. Don't remove it.
- A player's `eqgame.exe` must be a recognized hash (`MainForm.cs`, RoF2 case). The AoT client's hash
  `F37902933857521A657AC5583C6E76FC` is already added. If a player gets "Unable to recognize the
  Everquest client", add their hash there.
- Optional repo **Variables** (Settings → Secrets and variables → Actions → Variables) override the
  defaults in `build.yml`: `SERVER_NAME`, `FILE_NAME`, `FILELIST_URL`, `PATCHER_URL`, `STORAGE_URL`.
