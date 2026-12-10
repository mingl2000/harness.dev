---
name: release
description: Cut a new release - bump the version, write the changelog entry, tag and push the tag so CI can publish.
disable-model-invocation: true
---
1. Make sure you are on `main` with a clean working tree and up to date with origin. If not,
   stop and ask.
2. Run `./build.ps1 check`. If anything fails, stop and report.
3. Decide the new version from the changes since the last tag (`git describe --tags --abbrev=0`):
   breaking change = major, new feature = minor, fixes only = patch. Confirm it with the user.
4. Update `<Version>` in every src/*/*.csproj that ships, and `ModuleVersion` in
   tools/*/*.psd1 if the PowerShell module changed.
5. Add an entry to CHANGELOG.md: one line per user-facing change since the last tag, linking
   PR numbers where the commit messages have them.
6. Commit as `release: v<version>`, tag `v<version>`, and push the commit and the tag.
   CI publishes from the tag (dotnet pack / Publish-PSResource); never publish from your machine.
