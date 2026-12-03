# Develop and test

Node type definitions come from the development dependency in `package.json`: run `pnpm install` once. `tsc-rs` is a Rust
port of the TypeScript compiler; the official `tsc` takes the same command line.

```sh
tsc-rs -p client                 # type check; emits client/box.mjs and client/box-wake.mjs (committed)
tsc-rs -p dashboard              # type check; emits dashboard/fleet.mjs and dashboard/boxd-dashboard.mjs (committed)
node --test tests/*.test.mts     # every Node test
tools/test-shell                 # every shell test that needs no real host and no sudo
bash tests/docs-check.sh         # the documents against the code
```

When you change a `.mts` file, compile it and commit the `.mjs` in the same change. The page in `dashboard/web/` is plain
JavaScript and has no build step.

## The tests

A shell test ends with the line `ALL OK` when it passes. `tools/test-shell` runs the shell tests of the first table below,
each in a session of its own, and fails a test that does not end with `ALL OK`, that leaves a process behind, or that takes
longer than `BOXD_TEST_LIMIT` seconds (default 600). Give it file names to run only those. The Node tests run with
`node --test <file>`.

Shell tests that need no real host and no sudo (run by `tools/test-shell`, with fake `podman`, `msb`, `sv`, `ss` and similar
programs first on the path):

| Test | What it checks |
|---|---|
| `tests/contract-pod-test.sh` | Server side of `docs/pod-contract.md`: every pod case of `contract/cases.json` against the real `server/boxd-pod`, then reap, clear, list, detach, locks, snapshots and limits. |
| `tests/pod-ps-test.sh` | The process report of `pod ps`, run against this machine's real `/proc`: known processes appear with working folder, command and age, the oldest first. |
| `tests/host-watch-test.sh` | `tools/host-watch`: the checks of one `pod report`, the placement log, and that a finding is printed once after it held for the samples its check asks. |
| `tests/work-setup-test.sh` | The disk budget step of `server/work-setup`: cleanup levels are written to the settings file once on a disk shared with the system, and not on a disk of its own or when levels are set. |
| `tests/boxd-view-key-test.sh` | `boxd-setup --view-key`: the key lands in the list of read-only keys, the allowed keys and `ExposeAuthInfo`, without duplicates. Runs in a scratch folder. |
| `tests/boxd-idle-test.sh` | The power module (`power/boxd-idle`, `server/boxd-keepawake`), with fake `ss`, `zzz`, `ethtool`, `iw` and `df`. |
| `tests/boxd-service-test.sh` | `boxctl`, the runit scripts and the build ssh server's caps, with fake `sv` and `runuser`. |
| `tests/release-github-test.sh` | `tools/release-github`, with a fake `gh`. |
| `tests/release-version-test.sh` | `tools/release-version`: the version of a tag, and what it refuses. |
| `tests/docs-check.sh` | The documents do not drift from the code: settings in `server/boxd.conf` against `docs/settings.md`, links and anchors in every Markdown file, every test named in this document, the README's list of documents, the options of example commands against `box --help`, and lists and values repeated from the code (read-only verbs, this table, package dependencies, cache variables, the machine creation line, setup facts). No host and no network. |

Shell tests you run by hand (`tools/test-shell` leaves them out):

| Test | What it checks and how it runs |
|---|---|
| `tests/dashboard-capture.sh` | Not a check: regenerates the recorded answers of `tests/fixtures/dashboard/` from the real `server/boxd-pod`, run against a scratch work area. |
| `tests/dashboard-stack-test.sh` | The dashboard docker stack end to end: builds the image from the bundle, starts the stack as `dashboard/stack/INSTALL.md` does, and checks the page, the data, the user, the read-only root file system and the limits. Needs docker without sudo and one image build. |
| `tests/deb-package-test.sh` | Builds the four Debian packages and checks them (reproducible build, `lintian`, control data, `apt` install, every installed path against `docs/designs/layout.md`, units, the pod contract suite against the installed `boxd-pod`, purge). Runs as root in a Debian 13 container with network, for example on a build host: `box --image docker.io/library/debian:trixie-slim -- bash tests/deb-package-test.sh`. |
| `tests/deb-systemd-test.sh` | The Debian packages on a really running systemd, inside a container started in one of boxd's own virtual machine boxes (4 GB or more): `box --vm --size medium --image docker.io/library/debian:trixie-slim -- bash tests/deb-systemd-test.sh`. Takes 6 to 9 minutes. |
| `tests/pod-acceptance.sh` | Acceptance of the box-per-agent layer against a real host with boxd set up and the power module on. Parametrized by environment variables listed at the top of the file. It resets the work area and sleeps the host. |
| `tests/work-acceptance.sh` | Acceptance of the build area, run on the host as root: the build account writes to disk only under the work area, `boxd-reset` and its options, `boxd-keepawake`. It resets the real work area. |

Node tests (`node --test tests/<file>`; the workflow uses Node 24):

| Test | What it checks |
|---|---|
| `tests/contract-client.test.mts` | Every client-side case of `contract/cases.json` against `client/box.mjs`. |
| `tests/box-client.test.mts` | The command line behavior of `client/box.mjs`, with fake `ssh` and `rsync`; also that the committed `client/box.mjs` is fresh. |
| `tests/box-wake.test.mts` | `client/box-wake.mjs`, with localhost standing in for the build server; also that the committed file is fresh. |
| `tests/dashboard-data.test.mts` | The pure function `fleet()` of `dashboard/fleet.mjs`, against the recorded answers; also that those answers are what `server/boxd-pod` prints today. |
| `tests/dashboard-service.test.mts` | The dashboard service: poll loop, stored state, http side and settings, with a fake `ssh` and real loopback sockets; also that the committed `.mjs` files are fresh. |
| `tests/dashboard-web.test.mts` | The seam between the service and the page: the views in `dashboard/web/boxd-views.mjs` render from the recorded document. |
| `tests/dashboard-bundle.test.mts` | The install bundle of the dashboard stack: its exact file list, nothing private inside, identical bytes on two runs, example settings that the real parser accepts. |

Two files in `tests/` are not tests. `tests/tsc-rs.mts` is the helper the freshness checks use to find the compiler: the
file named by `BOXD_TSC`, else `~/.local/share/pnpm/bin/tsc-rs`, else `tsc-rs` on the path. When none runs, those checks
are skipped with a reason (so they are skipped on the workflow's runner). `tests/dashboard-fixture-server.mts` opens the
dashboard against recorded answers, see below.

GitHub Actions runs `node --test tests/*.test.mts` and `tools/test-shell` side by side on every push and pull request
(`.github/workflows/test.yml`). The runner installs what it lacks of `jq`, `git`, `rsync`, `tini` and an Italian locale.
The shell tests run under `tini -s`: a job container whose process 1 never collects ended processes (a Gitea runner
starts it with `sleep`) leaves zombies that `kill -0` still finds, and tests waiting for a process to end fail. Run them
the same way in such a container. The release workflow runs only on GitHub.

## The dashboard

`docs/designs/dashboard.md` is the design of the dashboard service, a page that reads the build hosts over ssh and never
changes them. The page is plain files (no build step, no dependency, no outside request) and runs under a policy that allows
only its own origin.

To see the page without a real host, start the fixture server and open the address it serves:

```sh
node tests/dashboard-fixture-server.mts 8377    # then open http://127.0.0.1:8377/
```

A fake `ssh` answers from `tests/fixtures/dashboard/` (one host awake, one on an older version, one not answering). The times
on the page are those of the fixtures.

To run the real service by hand against real hosts, give it a settings file:

```sh
node dashboard/boxd-dashboard.mjs /path/to/dashboard.json     # then: curl http://127.0.0.1:8377/api/fleet.json
```

The settings are `listen` (default `127.0.0.1:8377`), `listenAnywhere` (needed for any address that is not loopback, as
inside a container), `pollSeconds` (5 to 3600, default 60), `stateDir` (an absolute folder the service can write, default
`/var/lib/boxd-dashboard`; use your own folder when running by hand) and, per host, `name`, `address`, `port`, `account`,
`keyFile` and `sleeps`. `dashboard/stack/dashboard.json.example` is a full example. The service asks each build host by
address and port, never through the ssh aliases, so it cannot wake a host.

The docker stack for a home server is in `dashboard/stack/`. `dashboard/stack/make-bundle -o boxd-dashboard.tar.gz` writes
the bundle to copy to the server; `dashboard/stack/INSTALL.md` has the steps. There is no system package for the dashboard.
