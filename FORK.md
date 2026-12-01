# Fork notes

This is Devon's fork of [abue-ammar/tinycast](https://github.com/abue-ammar/tinycast), licensed
AGPL-3.0 like upstream. `main` here is the fork's own line: upstream changes come in by merge, and
fork changes land through pull requests against `devondragon/tinycast`.

## Remotes

- `origin`: `git@github.com:devondragon/tinycast.git`
- `upstream`: `git@github.com:abue-ammar/tinycast.git`, with its push URL set to `DISABLE`

`gh repo set-default devondragon/tinycast` is set in this clone. Without it, `gh pr create` in a
fork opens the PR against upstream.

## Pulling from upstream

```sh
git fetch upstream --tags
git switch -c sync/upstream-$(date +%F) main
git merge upstream/main
# resolve conflicts, run the tests and a build, then open a PR into main
```

Merge rather than rebase, since `main` is published. Keep fork-only changes small and isolated so
these merges stay easy. The `upstream` remote's fetch refspec is narrowed to `main`
(`git config remote.upstream.fetch '+refs/heads/main:refs/remotes/upstream/main'`), so upstream's
seventy-odd PR branches stay out of `git branch -r`; tags still arrive with `--tags`.

## Fork-only changes

- `Tinycast/Features/Updates/Model/ReleaseFeed.swift`: `repository` points at this fork. The
  in-app updater reads GitHub Releases from that repo, so a fork build never offers an upstream
  release. The fork publishes no releases, so `automaticallyCheckForUpdates` defaults off here
  (`AppSettings`); Check Now in Settings → About still works and finds nothing.
- `Tinycast/Palette/RootPaletteView.swift`: the "releases" link points at this fork.
- The bundle id stays `com.tinycast.app` (`.dev` for Debug). Upstream moved to
  `com.abueammar.tinycast` on 2026-11-13 (#1910) and has since deleted the migration that carried
  data across (#1931), so taking its id would leave the installed app with empty preferences, data
  folders and Keychain items. On every merge, replace each `com.abueammar.tinycast` outside
  `website/` and `.github/` with `com.tinycast.app`, set `bundleIdPrefix` in `project.yml` back to
  `com.tinycast`, and keep `AppIndex.ownBundlePrefix` at `com.tinycast.`.
- `Scripts/verify-signature.sh` requires a timestamped Developer ID unless `SELF_SIGNED_IDENTITY`
  names the identity to expect instead; `install-fork.sh` passes `Tinycast Self-Signed`.
- The in-app donation prompt is off: `AppCore` no longer starts the Support reminder, and the
  menu bar, palette menu, launcher command (`CommandID.support`, also left out of
  `DeepLinkConsentPolicy`) and the Settings → About card are gone. About links to this fork and to upstream, and its footer credits the fork. The
  `Features/Support/` code and its settings key remain, unused, to keep merges small.
- `Scripts/install-fork.sh`: build and install, described below.
- `README.md`: fork notice and build-from-source install; upstream's private email, tip/support
  links, Discord, star history and Contributing section are removed. Expect conflicts here when
  merging upstream; keep the fork's version of those parts.
- Upstream's contribution process is removed: `CONTRIBUTING.md`, the contributor agreement,
  `.github/FUNDING.yml`, `.coderabbit.yaml`, `docs/support-button.svg`, `.github/DISCUSSION_TEMPLATE/`,
  upstream's `ISSUE_TEMPLATE/issue.yml`, and the `triage.yml`, `issue-link.yml` and `coauthors.yml`
  workflows are deleted, and the fork keeps its own `bug_report`, `extension_bug` and
  `feature_request` issue templates; the PR template, issue templates and `docs/release.md`'s
  review section are simplified. A merge that touches a deleted file shows a modify/delete
  conflict; keep it deleted.
- Hardening from the 2026-10-04 review, kept on merge: extension and command names are
  grammar-checked before `ExtensionCatalog.install` deletes or writes anything; `CustomCommandStore`,
  `WindowLayoutStore`, `MCPSettingsStore` and `ExtensionStorage` refuse to write over data that will
  not decode. That holds for `reload()` from the Settings process too, iCloud Sync pauses a source
  rather than upload an empty stand-in, and settings.json keeps its own value for such a store; Open With goes through `DialogController`; Get Info quotes its path with
  `AppleScriptLiteral`; `ExtensionFetcher` takes `http`, `https` and `data` only; a GitHub install is
  pinned to one commit.
- `~/Applications` leads `SearchScopes.defaults` and the Search Scopes list in Settings is
  drag-reorderable, so a wrapper bundle with a custom icon wins the scan over the app it points at
  (upstream lists `~/Applications` last).
- Theming (`Features/Theming/`, `DesignSystem/Theming/`, the bundled fonts under
  `Resources/Fonts/` and the picker in Settings → General) is fork-only: five themes beyond Default
  with animated backdrops. [docs/features/theming.md](docs/features/theming.md) covers it. Fork-only
  strings (the theme picker, the fork footer and the hardening messages) are inserted into upstream's
  `Localizable.xcstrings` on merge; strings for UI the fork removed are deleted from it.
  Since Settings runs in its own process (upstream #1966), the theme reaches the main app through
  `AppSettings.adopt` (`.visualTheme`), and iCloud Sync files it under Appearance.
- iCloud Sync (upstream #1940, #1978) needs a Developer ID provisioning profile, so the fork's
  self-signed builds keep the plain entitlements and Settings → iCloud Sync says it needs a signed
  build. `Scripts/verify-signature.sh` skips the iCloud checks when `SELF_SIGNED_IDENTITY` is set.
  `Config/Profiles/` and `Config/CloudKit/` are upstream's, kept only so merges stay clean.
- GitHub Actions is turned off for the whole fork (repo setting, not a file change). The remaining
  `release.yml` and `website*.yml` workflows are upstream's release and website deploys, which need
  his signing secrets and hosting; they are kept only so upstream merges stay clean. Rework or delete
  them before turning Actions on.

## Building and installing

One-time setup: create the `Tinycast Self-Signed` identity (`docs/signing.md` section 1). Each
machine uses its own key, so macOS asks for Accessibility once after switching from the upstream
build.

`./Scripts/install-fork.sh` builds a signed Release from the current checkout, stamps it with the
newest upstream tag's version and a commit-count build number, quits the running copy, replaces
`/Applications/Tinycast.app` and relaunches it. The bundle id stays `com.tinycast.app`, so settings,
clipboard history, notes and snippets carry over. The Homebrew cask was uninstalled on 2026-10-03
(without `--zap`); do not reinstall it, since its copy would replace this one.

Debug builds (`Tinycast Dev.app`, `com.tinycast.app.dev`) run side by side with their own data.

## Tests

`./Scripts/run-tests.sh` and `./Scripts/lint.sh`. On macOS 27 a few harnesses fail
intermittently on unmodified upstream code (file-search, icon-cache, clipboard-text), and
form-input's text-rendering checks fail on every run, so compare against a run on
`upstream/main` before treating a failure as a regression.
