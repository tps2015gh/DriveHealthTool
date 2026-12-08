# Security & privacy

This repository contains disk diagnostic tools. Generated reports can include
identifying information about a computer, so please follow these rules before
committing or uploading.

## Never commit

- Real volume labels, volume serial numbers or `\?\Volume{GUID}` identifiers
- File/folder counts, capacity or free-space figures from a real drive
- Windows user profile paths (for example `C:\Users\<name>\...`)
- Hostnames, IP addresses, usernames
- GitHub tokens, API keys, passwords, private keys, certificates

All sample files in `examples/` use placeholders (`SAMPLE-VOLUME`, `XXXX-XXXX`,
`YYYY-MM-DD`, `X:`) and contain **no real drive data**.

## Before you commit or upload

```powershell
# 1) Scan the repository (exit 1 means findings - fix them first)
.\Check-SensitiveData.ps1

# 2) Enable the pre-commit guard once per clone
git config core.hooksPath .githooks
```

The hook runs the scanner automatically and blocks a commit if findings exist.
Generated reports go to `out/`, which is git-ignored. Do not force-add them.

## If you accidentally committed real data

Because the repository has not been pushed yet, the cleanest fix is to remove
the sensitive files and rebuild local history:

```powershell
git rm --cached <file>
git commit --amend
# or, for multiple commits, delete .git, then:
# git init -b main; git add -A; git commit -m "Clean initial commit"
```

If it was already pushed, rotate any exposed credentials immediately and use
`git filter-repo` (or GitHub's secret scanning guidance) to purge history.

## Reporting a leak

If you find sensitive data in this repository, remove it locally and avoid
pushing until it has been purged. Do not post the leaked value in an issue.
