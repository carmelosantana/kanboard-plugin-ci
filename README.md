# kanboard-plugin-ci

Shared CI and test runners for a suite of [Kanboard](https://kanboard.org) plugins. Each plugin
lives in its own repository and calls the reusable workflows here, so every plugin is tested and
released the same way, and local runs use the same scripts as CI.

For a walkthrough with diagrams of the test job, the release checks and the real-database
isolation, see [How kanboard-plugin-ci works](https://projects.madeinnewburgh.com/broadside/s/E3FVItyCskUSggauk8pt63NJH3H3A8ZnsiTS83TlFJw).

## What is here

| Path | What it does |
| --- | --- |
| `.github/workflows/plugin-test.yml` | Reusable workflow. It checks out Kanboard v1.2.58 and installs its dev dependencies. It then checks out the plugins named in the plugin's `requires` and `recommends`, at the release the [ModMenu directory](https://github.com/carmelosantana/kanboard-modmenu-directory) lists, and runs the plugin's PHPUnit suite. |
| `.github/workflows/plugin-release.yml` | Reusable workflow for a pushed `vX.Y.Z` tag. It checks the tag against `plugin.json`, and against any version still hard-coded in `Plugin.php`. It then builds a zip with a single top-level folder (8 MB cap) and publishes a GitHub release. |
| `templates/workflows/` | The two short files a plugin repo carries: `test.yml` for PRs and pushes to `main`, and `release.yml` for tags (test, then release). |
| `scripts/sync-workflows.sh` | Writes those templates into plugin checkouts, pinned to a commit of this repo on `origin/main`. |
| `scripts/package.sh` | Builds a release zip locally, the same shape the release workflow publishes. |
| `scripts/plugin-meta.sh` | Reads `name` and `version` from `plugin.json` and refuses values that are unsafe in a path. The release workflow and `package.sh` both use it. |
| `testing/run-plugin-tests.sh` | Runs one plugin's PHPUnit suite, or every plugin's with `--all`, against a Kanboard source checkout on in-memory SQLite. |
| `testing/fixtures/ipv4-in-ipv6-vectors.json` | Shared adversarial vectors for URL guards: IPv6 literals carrying a non-public IPv4 (mapped, SIIT, IPv4-compatible, 6to4, Teredo, NAT64 well-known and local-use layouts). A guard with default settings must refuse every one. Plugins keep a byte-identical copy in `Test/fixtures/`; `testing/check-shared-fixtures.sh` (a plugin-test step) fails on a stale copy, and `ipv4-in-ipv6-vectors.test.ts` checks each vector against an independent decoder. Add a vector here when a security review finds a new overlap, then copy it to the plugins. |
| `scripts/release-preflight.sh` | Run before creating a plugin's repo, its first push or a tag: leak-scans the ship set (tracked files at HEAD with the release workflow's excludes from `scripts/release-excludes.sh`; `docs/` only when the plugin's `release.yml` sets `ship-docs`) for home paths, keys, tokens, claude.ai artifact links, dotenv files and the literals in `LEAK_DENY_FILE`, and checks every `requires`/`recommends` `min_version` against the release the ModMenu directory lists. |
| `testing/run-realdb-tests.sh` | Runs one plugin's suite against a throwaway MariaDB or Postgres. Everything runs in containers on an internal network, with the sources mounted read-only and the test container capped in CPU, memory, processes and time. |
| `testing/access-map-guard.ts` | Fails when two plugins, or a plugin and core, share a controller short name. Kanboard's AccessMap keys rules by that name alone. |
| `testing/ci-requires.php`, `testing/ci-phpunit.sh` | Helpers for `plugin-test.yml`. |

## Calling it from a plugin

`.github/workflows/test.yml` in the plugin repo:

```yaml
name: test
on:
  pull_request:
  push:
    branches: [main]
permissions:
  contents: read
jobs:
  test:
    uses: carmelosantana/kanboard-plugin-ci/.github/workflows/plugin-test.yml@<commit sha>
```

Pin a full commit SHA, never a branch. `scripts/sync-workflows.sh <PluginDir>...` writes both
files with the pin filled in (`--ship-docs` keeps `docs/` in that plugin's zip). It only writes
files: review, commit and open the PR in each plugin repo yourself.

The plugin's directory name comes from the `namespace Kanboard\Plugin\X;` line in its `Plugin.php`.
A plugin that `requires` a private repository cannot be tested here: dependencies are cloned
without credentials.

## Running the tests locally

The scripts find plugins and Kanboard in one of two layouts:

- **Standalone:** plugin checkouts sit next to this repo's own files.
- **Nested:** this repo is cloned as `./harness` inside a directory of plugin checkouts.

In both layouts, `testing/kanboard-src` holds the Kanboard source.

```bash
git clone --depth 1 --branch v1.2.58 https://github.com/kanboard/kanboard.git testing/kanboard-src
composer install -d testing/kanboard-src

testing/run-plugin-tests.sh MyPlugin        # one suite
testing/run-plugin-tests.sh MyPlugin --filter testName   # only matching tests; no match fails
testing/run-plugin-tests.sh --all           # every suite, then a pass/fail table
testing/run-realdb-tests.sh MyPlugin postgres "$(git -C MyPlugin rev-parse HEAD)"
```

Give `run-realdb-tests.sh` a commit when its result is evidence: it tests a `git archive` of that
commit in scratch and prints `source: commit <sha>`, so edits to the worktree during a long run
don't change what was tested. Without one it mounts the live worktree and says so.

Environment overrides: `PLUGINS_ROOT` (where plugin checkouts live), `KB_SRC` (the Kanboard
source), `LOG_DIR` (`--all` logs), and `ACCESS_MAP_WAIVERS`, a JSON file with more access-map
waivers in the same `{name, parties, reason}` shape as the built-in list.

`run-realdb-tests.sh` builds its two images (`realdb-kb-sodium:<hash>`, `realdb-php:<hash>`) only
when they are missing; the tag hashes what each is built from, so editing `Dockerfile.sodium`
gets a fresh image. `REALDB_REBUILD=1` forces a rebuild (say, to pick up a newer `apk upgrade`).
It never calls `docker rm`: both containers run with `--rm` and cleanup stops them, then removes
the network. Both choices let it run unmodified in a sandbox such as Codex's, where
`~/.docker/buildx` is read-only and `docker rm` counts as destructive.

### Testing a worktree that adds assets

`testing/run-plugin-tests.sh <path>` runs a plugin from another checkout, such as a git
worktree. Classes and templates load from that path. Assets don't: Kanboard's `AssetHelper`
looks for them under `<KB_SRC>/plugins/<Name>`, and that shared link points at the main
checkout. The runner never repoints it, because other sessions use it. A CSS or JS file that
only the worktree has is reported missing.

Give the run a private Kanboard copy with `KB_SRC`, and drop the copied link so the path run
creates it, pointing at the worktree:

```bash
kb="$(mktemp -d)/kanboard-src"
cp -a testing/kanboard-src "$kb"          # ~55 MB; symlinks stay symlinks
rm -f "$kb/plugins/MyPlugin"
KB_SRC="$kb" testing/run-plugin-tests.sh ../.worktrees/my-branch/MyPlugin
```

Reuse the copy for later runs of the same worktree. Delete it when the branch is merged.

This repo's own tests run in `harness-test.yml`:

```bash
testing/run-plugin-tests.test.sh
testing/run-realdb-tests.test.sh                # commit pinning; fake docker on PATH, no daemon
testing/run-realdb-tests.sandbox.test.sh        # build-once images and --rm cleanup; fake docker
node --test testing/access-map-guard.test.ts    # Node 22.18+
testing/ci-requires.test.sh
scripts/package.test.sh
scripts/sync-workflows.test.sh
scripts/plugin-meta.test.sh
```

## License

MIT
