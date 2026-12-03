# Packaging boxd for Void Linux

Who reads this: someone who builds the Void packages from source ("Build"), or the maintainer who cuts a release
("Sign and publish" to "Releases made by GitHub Actions"). If you only install boxd, read "Client setup" and stop. Paths
and the package split follow `docs/designs/layout.md`. Templates are in `srcpkgs/`, tools in `tools/`. Debian-based
distributions are in `docs/packaging-debian.md`.

## Packages

| Package | Template | Content |
|---|---|---|
| `boxd` | `srcpkgs/boxd` | documents only; install `boxd-server` or `boxd-client` |
| `boxd-server` | `srcpkgs/boxd` (subpackage) | build host: programs, settings, the `boxd` and `boxd-sshd` services |
| `boxd-power` | `srcpkgs/boxd` (subpackage) | optional power module, service `boxd-power` |
| `boxd-client` | `srcpkgs/boxd` (subpackage) | the `box` command and the skill |
| `microsandbox-bin` | `srcpkgs/microsandbox-bin` | pinned official release, `/usr/lib/microsandbox/<version>/`, link `/usr/bin/msb` |

One template with subpackages: the three parts share one source archive and one version, so they cannot drift apart.
`srcpkgs/boxd-server`, `boxd-power` and `boxd-client` are symlinks to `boxd`, as `xbps-src` requires.

Decisions the layout did not cover:

- No `system_accounts`. The build account is made by `boxd-setup` (one place, rerunnable, honours `BOXD_USER`); a
  package trigger would make a second kind of account.
- `boxd-power` depends on `boxd-server` at the same version or newer.
- `microsandbox-bin` keeps `archs="x86_64"`, `nostrip`, `noshlibprovides`. Apache-2.0 allows redistribution, so it is
  not `restricted`; the license file is installed.
- The services keep their `down` files for `boxd-sshd` and `boxd-power`; `boxd` is the only one that starts them.
- The `checksum` of the `boxd` source archive in `srcpkgs/boxd/template` stays the all-zero placeholder. Nobody writes
  the real value into the file: `tools/build-packages` sees the placeholder, makes the archive from the tag, and puts the
  checksum into its own work copy of the template only.

## Version files

`tools/bump-version <new>` moves every place that carries the release version, from the version of
`srcpkgs/boxd/template` to `<new>`: the template, `VERSION` in `server/boxd-pod`, `VERSION` in `client/box.mts`, the
fixtures and expected values of the dashboard tests, and `contract/cases.json`; then it compiles the client with `tsc-rs`
(override the path with `TSC_RS`). It lists every place where the old version is still written. The `CHANGELOG.md`
section `## <new>` is written by hand. `tools/release-version <tag>` is the check in the other direction: it prints the
version of a tag and fails unless the template, `server/boxd-pod`, `client/box.mts` and `CHANGELOG.md` all carry it. A
suffix after the version (`v0.4.99-citest1`) is dropped, so a trial tag checks against the real version.

## Build (build host, inside a box, unprivileged account)

```
tools/build-packages
```

Clones `void-packages` into `$BOXD_PKG_WORK/void-packages`, copies `srcpkgs/` in (every run, so the work copy never keeps
an old template), prepares the placeholder checksum (see above), runs `xbps-src binary-bootstrap` once, then for each
package `xbps-src lint` (its error output is hidden and a failure never stops the build) and `xbps-src pkg`. The `boxd`
template makes all four boxd packages. Output: unsigned `.xbps` files in `$BOXD_PKG_WORK/void-packages/hostdir/binpkgs`.
It never signs; the key is not on this machine. It needs `git` and the tag `v<version>` in the checkout, or
`BOXD_SOURCE_ARCHIVE`.

Environment, all optional:

| Variable | Meaning | Default |
|---|---|---|
| `BOXD_PKG_WORK` | work folder; nothing is written outside it | `$HOME/boxd-packages` |
| `BOXD_VOID_PACKAGES` | git address of `void-packages` | `https://github.com/void-linux/void-packages` |
| `BOXD_PKG_UPDATE` | `1` pulls the newest `void-packages` first | not set |
| `BOXD_SOURCE_ARCHIVE` | `tar.gz` of the tag (top folder `boxd-<version>/`), for a checkout without git history | made with `git archive` of `v<version>` |
| `BOXD_PACKAGES` | packages to build | `boxd microsandbox-bin` |

## Sign and publish (the maintainer's workstation)

One time: `openssl genrsa -out <key> 4096`, mode 0600, kept in `~/.secrets` territory, backed up. Then:

```
BOXD_SIGNING_KEY=<key> GITEA_TOKEN=<token> BOXD_REGISTRY=<address> BOXD_BUILD_HOST=<ssh target> tools/sign-and-publish
```

Steps: rsync the new `.xbps` files from the build host into `~/.local/share/boxd-repo` (nothing new means it stops
with "nothing new to publish"); index and sign them with `tools/sign-repo` (`xbps-rindex -a`, `--sign --signedby "boxd"`
for the index, `--sign-pkg` for every package; the one piece of code that signs, also used by the release workflow);
upload packages and `.sig2` files first and `x86_64-repodata` last (an existing name answers 409, so each file is deleted
before upload); finally download everything anonymously with the user agent `xbps/2.0` and compare checksums.

| Variable | Meaning | Default |
|---|---|---|
| `BOXD_SIGNING_KEY` | path of the private key | required |
| `GITEA_TOKEN` | token with package write rights | required |
| `BOXD_REGISTRY` | registry address, for example `https://gitea.example.com/api/packages/OWNER/generic/boxd/x86_64` | required, no default |
| `BOXD_BUILD_HOST` | ssh target of the build host; empty means `BOXD_BUILD_OUT` is a local folder | empty |
| `BOXD_BUILD_OUT` | folder with the `.xbps` files on the build host (relative to its home) or locally | `boxd-packages/void-packages/hostdir/binpkgs` |
| `BOXD_REPO_DIR` | local repository folder | `$HOME/.local/share/boxd-repo` |
| `BOXD_PUBLISH_ALL` | `1` uploads every file, not only the newly pulled ones | not set |

## Release in one command

```
BOXD_SIGNING_KEY=<key> GITEA_TOKEN=<token> BOXD_REGISTRY=<address> tools/release <version>
```

Order of a release, by hand: `tools/bump-version <version>`, write the `## <version>` section of `CHANGELOG.md`, commit
and merge to `main`, then run the command above. It refuses unless the branch is a clean `main` and the template,
`server/boxd-pod`, `client/box.mts` and `CHANGELOG.md` carry `<version>`. Then it tags `v<version>` and pushes the tag
(a rerun after a failed build reuses the tag), makes a throwaway checkout of the tag in
`${TMPDIR:-/tmp}/boxd-release-<version>`,
builds `boxd` in a virtual machine box on the default build host (`box --vm`, image
`ghcr.io/void-linux/void-glibc:latest`, `BOXD_SOURCE_ARCHIVE` set to the tag's archive), pulls the packages back, runs
`tools/sign-and-publish` on that folder (`BOXD_BUILD_HOST` empty), removes the build box from its host, and deletes the
throwaway folder. Upgrading the hosts (`xbps-install -Syu boxd-server boxd-power`) stays a separate step.

Pushing the tag also starts the release workflow (below), which makes the public GitHub release. The Debian packages of a
release go through `tools/release-deb` (see `docs/packaging-debian.md`).

## Attach the packages to a GitHub release

```
BOXD_GITHUB_REPO=<owner>/<name> tools/release-github <version>
```

Run it after `tools/release` (the signed Void repository folder) and `tools/release-deb` with `BOXD_DEB_KEEP` set (the
Debian files). It needs `gh`, logged in with the right to write releases. It creates the release `v<version>` with the
section `## <version>` of `CHANGELOG.md` as notes, or, when the release exists, uploads over it (`--clobber`), so a rerun
after a failure completes it. Uploaded: the index `x86_64-repodata`; the `.xbps` file and the `.sig2` signature of
`boxd`, `boxd-server`, `boxd-power`, `boxd-client` of this version and of the newest `microsandbox-bin`; the `.deb`
files of this version and the newest `microsandbox-bin` one; `SHA256SUMS` over all of them. Files of older versions in
the folders stay out. It refuses when the index, the Void packages `boxd` and `boxd-server` of the version, any
`microsandbox-bin` package, the Debian package `boxd-server` of the version or any `microsandbox-bin` `.deb` is missing,
or when the change log has no section for the version. Last, it downloads every asset again and compares the checksums
with the local files.

| Variable | Meaning | Default |
|---|---|---|
| `BOXD_GITHUB_REPO` | `owner/name` on GitHub | required |
| `BOXD_GITHUB_TARGET` | commit or branch a new tag points at; ignored when the tag exists | the default branch |
| `BOXD_GITHUB_TAG` | the tag of the release; `v<version>-<suffix>` makes a prerelease | `v<version>` |
| `BOXD_REPO_DIR` | signed Void repository folder | `$HOME/.local/share/boxd-repo` |
| `BOXD_DEB_OUT` | folder with the `.deb` files | `deb-out` in the checkout |

xbps asks a repository address for `<address>/x86_64-repodata` and `<address>/<package file>`, and GitHub serves the
files of the latest release at `https://github.com/<owner>/<name>/releases/latest/download/<file>`, so that address works
as a repository:

```
# /etc/xbps.d/boxd.conf
repository=https://github.com/<owner>/<name>/releases/latest/download
```

## Releases made by GitHub Actions

Pushing a tag `v<version>` makes the public release by itself (`.github/workflows/release.yml`). The tag must be on a
commit whose `srcpkgs/boxd/template`, `server/boxd-pod`, `client/box.mts` and `CHANGELOG.md` already carry `<version>`
(`tools/release-version` checks it and the run stops there otherwise). Only a tag push starts it, never a pull request.
Every push to a branch and every pull request runs the tests alone (`.github/workflows/test.yml`: `node --test
tests/*.test.mts` and `tools/test-shell`).

The one secret it needs is the repository secret `BOXD_SIGNING_KEY`: the text of the private RSA key in PEM form, the same
key that `tools/sign-and-publish` uses. Only the signing step of the `void` job sees it: it is written to a file of mode
600 in the runner's temporary folder, mounted read only into the container that runs `tools/sign-repo`, and removed when
the step ends. It is never printed, never on a command line and never in an artifact.

| Job | What it does |
| --- | --- |
| `source` | Checks the tag with `tools/release-version` and makes one archive of it (`git archive`), shared by the other jobs. |
| `test` | The test workflow, the same tests as on every push. |
| `void` | In a Void container (`ghcr.io/void-linux/void-glibc-full`, privileged, `/dev` mounted, chroot style `uchroot`, the settings of the build workflow of void-packages) builds `boxd` and `microsandbox-bin` with `tools/build-packages` through `tools/ci-build-void`, then indexes and signs them with `tools/sign-repo`. Uploads the folder: packages, `.sig2` files, `x86_64-repodata`. |
| `deb` | In a `debian:13` container builds the Debian packages with `tools/build-deb` through `tools/ci-build-deb`, which also checks that the three boxd packages are at `<version>-1` and that `boxd-pod` in the server package is the file of the tag. Uploads the `.deb` files. |
| `release` | Needs `source`, `test`, `void` and `deb`. The only job with `contents: write`. Downloads both folders and runs `tools/release-github`, which makes the release (the tag exists already, so no `--target`) or completes it, and checks every asset again. |
| `proof` | Needs `source` and `release`. In a fresh Void container sets `repository=<release address>` in `/etc/xbps.d/boxd.conf`, installs `boxd-client`, checks `boxd-client-<version>_1` and runs `box --help`. In a fresh `debian:13` container downloads `boxd-client_<version>-1_all.deb` and `SHA256SUMS` from the release, checks the sum, installs it with apt and runs `box --help`. Both go through `tools/ci-prove`. |

To try it without making a real release, push a tag with a suffix after a version that is in the files already, for
example `v0.4.99-citest1` on a commit that carries `0.4.99`. The run is the same, but the release is a prerelease (it is
never `latest`, so the download address `releases/latest/download` keeps pointing at the last real release), its title
carries the suffix, and the proof reads from the tag's own address `releases/download/v0.4.99-citest1`. Delete the trial
release and its tag afterwards (`gh release delete v0.4.99-citest1 --cleanup-tag`). The container steps run by hand too,
in a throwaway container (see the header of each `tools/ci-*` file).

## Client setup (every machine that installs boxd)

From the GitHub release, as above, or from the owner's Gitea registry (the address you gave `BOXD_REGISTRY`):

```
# /etc/xbps.d/boxd.conf
repository=https://gitea.example.com/api/packages/OWNER/generic/boxd/x86_64
```

The index lists only the newest version of each package (that is how an xbps repository works): pin with a range such as
`boxd-client>=0.4.4_1<0.5`, not with an exact older version, which answers "not found in repository pool". The files of
older versions stay downloadable at the same address for a manual `xbps-install` from a local folder.

Then, in this order (a first sync that imports the key must run on its own; combined with an install in one command xbps
answered "not found in repository pool"):

```
sudo xbps-install -S          # shows the key fingerprint; compare it with the owner's copy, then answer yes
sudo xbps-install boxd-client # or boxd-server (+ boxd-power) on a build host
```

To import the public key without the prompt, place it as `/var/db/xbps/keys/<fingerprint>.plist` as `xbps-install` would
write it. Packages are public, so clients need no login. The proof job of the release workflow does the same against
the GitHub release.

## Upgrading the microsandbox pin

1. Open the new release on GitHub, read `checksums.sha256`, take the line for `microsandbox-linux-x86_64.tar.gz`.
2. Download the release `LICENSE` at the tag and run `sha256sum` on it.
3. Edit `srcpkgs/microsandbox-bin/template`: `version`, both `checksum` lines, reset `revision=1`.
4. Check `tar -tzvf` of the tarball: `msb` and `libkrunfw.so.*` must still be top-level files.
5. Build, sign, publish as above. `tools/build-deb` reads the same template, so the Debian package follows the pin.
   Current pin: 0.7.15, tarball sha256 `37ffc7bf7b2b977ab004f620f47ae4466f021a9b880c94f46f697c56cf6932b7`.

## Probed on the real hosts (2026-11-13)

- Anonymous download from the generic registry works (HTTP 200 without a token; the owner account is public).
- The homeserver proxy's crawler block lets xbps through: user agent `xbps/2.0` gets 200, a crawler agent gets 403.
- Deleting a single file of a generic package version works (204); the other files stay (200). Re-uploading an
  existing file name returns 409, so `sign-and-publish` deletes first.

Not checked: that `msb` runs from `/usr/lib/microsandbox/<version>/` on every Void host (the experiment says it finds
`libkrunfw` beside its real path), and the result of `xbps-src lint`, which `tools/build-packages` does not act on.
