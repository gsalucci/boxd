<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/logo-dark.svg">
    <img src="docs/assets/logo-light.svg" alt="boxd" width="316">
  </picture>
</p>

<p align="center">
  <b>Build boxes for coding agents, on hardware you already own.</b>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-1f6392"></a>
  <a href="https://github.com/gsalucci/boxd/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/gsalucci/boxd?color=1f6392"></a>
  <img alt="Hosts: Void Linux and Debian 13" src="https://img.shields.io/badge/hosts-Void%20Linux%20%7C%20Debian%2013-4a525b">
</p>

boxd ("boxed") moves the heavy work of coding agents off your own machine. Put `box` in front of a command
inside a git worktree and the command runs in that worktree's own box on a build server you own: the same box on
every call, with its caches kept.

<p align="center"><img src="docs/assets/demo.svg" alt="A terminal recording: box hosts lists two build servers, box sh test.sh runs in the worktree's own box and ends with exit 0, and the second run reuses the box" width="800"></p>

**Install.** Set up a build host first (step 1 of the install section), then on your own machine:

```sh
# Void (Debian: download the package from the releases page, then sudo apt install ./boxd-client_*.deb)
# The first sync runs on its own: it asks you to accept the signing key (fingerprint under Install).
echo 'repository=https://github.com/gsalucci/boxd/releases/latest/download' | sudo tee /etc/xbps.d/boxd.conf
sudo xbps-install -S
sudo xbps-install boxd-client
box setup <host> --hostname <address>   # once per build server
box hosts                               # the server is listed
box npm test                            # first call, inside any git worktree
```

Full setup: [Install](#install)

What a call looks like:

```sh
box cargo test -p mycrate          # runs on the build server, in this worktree's own box
box --pull target/release make     # build there, copy the result back
box --detach make release          # a run that outlives the agent that started it
```

Ten agents in ten worktrees get ten boxes. They do not see each other's files (only the package caches are shared,
and every box can write them), they cannot take the host down together, and nothing they leave behind stays on the host
for long.

## Why

Coding agents run builds and test suites all day. On your own machine that means fans, a slow desktop and agents
that step on each other. A rented runner costs money per minute and starts cold every time. Most people already
have a second machine that could do the work: an old tower, a spare laptop, a small server.

boxd turns that machine into a build host for agents:

- **One box per worktree.** The box is made on the first call and reused on the next ones. Dependency caches
  persist, so the second build is fast.
- **Containers or virtual machines.** Boxes are rootless podman containers by default. Add `--vm` and the box is
  a small virtual machine ([microsandbox](https://github.com/superradcompany/microsandbox)) with its own kernel, for
  work that needs docker, podman or root inside.
- **The host cannot be overloaded.** All boxes share one memory cap. A new virtual machine is admitted only when
  the sizes of the running ones leave room; otherwise an idle machine is removed first, or the call is refused with
  a clear line, or with `--wait` it waits in the host's line and starts as soon as the room is there.
- **Cleanup is automatic.** An idle box is removed after 30 minutes. The box of a deleted worktree is removed with
  its files. Old folders go by age, then by disk pressure. Each of these removals of a box folder is logged
  with its time, box and reason. A reset removes every box folder and logs no line for them.
- **Several hosts, used evenly.** Register more than one build server and `box` puts a new worktree on a host with
  memory for it, and remembers it: a container box on the one with the most spare processors, a virtual machine on
  the smallest that fits. A container worktree whose host has been overloaded for more than 5 minutes moves to an
  idle host, at most once an hour; `--host` pins it against that move.
- **Servers too.** `box serve` starts a server in a box (a local model on the host's graphics card, a preview) on the
  first connection and stops it when nobody has used it for a while. An idle server is not counted as load.
- **A host that sleeps.** With the optional power module the host suspends after quiet minutes and wakes on the
  next `box` call (wake on network), in about 15 seconds.
- **Nothing to trust on the host.** The build account can do one thing over ssh: talk to `boxd-pod`. It holds no
  registry logins and no credentials of yours. A secret reaches a command only through `--env`, never through a
  command line, a file or a log.

## Compared with the alternatives

| | On your own machine | A rented runner or cloud sandbox | boxd on a machine you own |
|---|---|---|---|
| Cost | none extra | money per minute | none per run; you own and run the machine |
| Start and caches | warm, but shared with everything else | cold on every start | the same box on every call, caches kept |
| Load on your desktop | all of it | none | none |
| Where your code and secrets go | stay on the machine | to the provider | to your own host; secrets only through `--env` |
| What you maintain | nothing new | an account and its bill | the host (Void Linux or Debian 13 only) and one more package to install |

## How it works

```mermaid
flowchart LR
  subgraph you["Your machine"]
    a1["agent in worktree A"] --> box["box"]
    a2["agent in worktree B"] --> box
  end
  box -- "ssh: sync files, run, stream output" --> pod
  subgraph host["Build host"]
    pod["boxd-pod"] --> c1["box A (container)"]
    pod --> c2["box B (virtual machine)"]
    pod --- cache[("caches and box folders")]
  end
```

`box` syncs the files git counts as part of the worktree to the host, runs the command in the worktree's box and
streams the output back with the command's exit code; the last line on standard error is `box: exit <code> on <host>`.
On the host a dedicated sshd lets the build account run only `boxd-pod`, which makes, runs, limits and removes boxes.
The protocol between the two is written down in [`docs/pod-contract.md`](docs/pod-contract.md) and checked from both
sides by the shared cases in `contract/cases.json`.

| Package | What it is |
|---|---|
| `boxd-server` | the build host: `boxd-pod`, the build sshd, `boxd-setup`, `boxctl`, the toolbox image |
| `boxd-power` | optional: the host sleeps when idle and wakes on the next call |
| `boxd-client` | the agents' machine: `box`, `box-wake`, and a skill that teaches Claude Code to use them |

### What is synced

Exactly the files git lists for the worktree: tracked files, and untracked files git does not ignore. Run
`git ls-files -co --exclude-standard` in the worktree to see the precise list before a call. Anything git ignores
(`node_modules/`, `target/`, a `.env` named in `.gitignore`) stays on your machine. The reverse holds too: an untracked
`.env` that `.gitignore` does not name is sent, just as `git add .` would take it. The files of a checked-out git
submodule are chosen the same way and sent too. `.git` itself is not copied (`--git` makes a one-commit repository at
the same commit in the box, no history). Build outputs stay in the box on the host and come back only when you ask
with `--pull <path>`.

### When things go wrong

- **The host does not sleep under work.** The sleep module waits until no ssh connection is open on the build port
  (a foreground call is one) and nobody holds the keep-awake lock (every detached run and every `box forward` channel
  holds it).
- **The caller goes away.** When a foreground call is interrupted, or the process that started it ends (an agent that
  was killed), the command in the box is ended too and the call exits 129: nothing keeps running unattended.
- **The kernel kills something for memory.** The call returns the command's exit code. For a detached run,
  `box log <run> --events` lists what the host recorded while it ran: memory kills, memory stalls, a full disk,
  network card stalls, other busy boxes.
- **No host has room.** The call exits 75 with the reason; `--wait` joins the host's waiting line instead, which
  serves calls in the order they first asked and tells each its place and what holds the room.
- **The server in a box closes a connection.** Since 0.4.99 `box forward` and `box serve` pass the close on at once
  (before, half a second later), so a client does not send its next request into a connection that is already gone.

More causes, messages, exit codes and fixes: [`docs/troubleshooting.md`](docs/troubleshooting.md).

## Requirements

- **Build host:** Linux on x86_64 with podman. Packaged for Void Linux (runit) and for Debian 13 and its
  derivatives (systemd). Virtual machine boxes need `/dev/kvm`. `--gpu` container boxes need the host's NVIDIA
  driver and nvidia-container-toolkit installed, then `boxd-setup` (it writes the specification of the card). A btrfs
  work area gives instant resets; any other file system works as a plain folder.
- **Agents' machine:** Linux with Node.js 20 or newer, ssh, rsync and git.

## What boxd stores, sends and removes

**What leaves your machine.** Only to your own build hosts, over ssh: the files git lists for the worktree (see
[What is synced](#what-is-synced)), the command line, and the environment variables you name with `--env`. boxd makes
no other connection, apart from the wake packet it broadcasts on your local network for a host that sleeps. Inside a
box the command reaches the network like any program: images come from the registries the host allows
(`BOXD_REGISTRIES`, docker.io and ghcr.io by default).

**What stays on your machine.** `box setup` writes one `Host boxd-<host>` entry in `~/.ssh/config` and installs the
Claude Code skill. `box` keeps `~/.local/state/boxd/`: a record of each box it made (what `box list` reads), the host
choices it made (`choices.log`) and what its collector removed (`gc.log`). In each worktree's git folder it writes
`boxd-host` (the worktree's host), `boxd-host-pinned` after a `--host` call, and two timestamps of the move for load.

**What the build host keeps.** The work area (`/var/lib/boxd/work` by default) holds one folder per box under `jobs/`
(the synced files and what the command made there) and, under `cache/`, the shared package caches, the container
images, the archives of images built from a worktree's Containerfile and two logs: `calls.log`, one line per call with
its command line (never the value of an `--env` variable), and `evictions.log`. Outside it: the settings in
`/etc/boxd`, the toolbox image archives in `/var/lib/boxd/images`, the service logs (`/var/log/boxd`, or the journal on
Debian), and what `boxd-setup` configures once (the build account, the work area's mount lines, the services).

**What was removed.** Every removal by boxd's retention rules is one line in `cache/evictions.log` on the host: time,
box and reason. From your machine, `ssh boxd-<host> pod report` lists the removals of the last day as `evicted` lines,
and the next call of a removed box says so once. On the host, `boxctl log boxd` shows each removal with the space it
freed. The [dashboard](#the-dashboard) shows them for every host. On your machine, `box gc --dry-run` shows what the
collector would remove and `~/.local/state/boxd/gc.log` what it did.

## Install

### 1. The build host

Built packages are attached to every release at <https://github.com/gsalucci/boxd/releases>.

On Void, use the release as a package repository. The first sync asks you to accept the signing key "boxd"; its
fingerprint is `18:b7:39:2f:ce:fb:df:54:31:9a:e3:ab:e9:fb:d4:7b`:

```sh
echo 'repository=https://github.com/gsalucci/boxd/releases/latest/download' | sudo tee /etc/xbps.d/boxd.conf
sudo xbps-install -S             # on its own: shows the key to accept
sudo xbps-install boxd-server
```

On Debian, download the `.deb` files of the release and install them:

```sh
sudo apt install ./boxd-server_*.deb ./microsandbox-bin_*.deb
```

(`microsandbox-bin` is optional; it adds virtual machine boxes.) Or build the packages from this repository
([Void](docs/packaging.md): `tools/build-packages`, [Debian](docs/packaging-debian.md): `tools/build-deb`) and install
`boxd-server`. Then, as root:

```sh
boxd-setup --key /path/to/agent.pub     # the public key the agents' machine logs in with
boxctl start
boxd-setup --images                     # optional, long, needs network: builds the toolbox image (localhost/toolbox)
```

`boxd-setup` makes the build account, the work area, the podman settings and the services, and turns on virtual
machine boxes when the host can run them. It can be run again at any time. `boxctl` is the one command for the
service: `start`, `stop`, `status`, `check`, `log`, `reload`.

A host whose disk is shared with the system (a laptop with one disk): the cleanup levels are percents of the whole
disk, so the defaults (from 70 percent) would let build data grow to hundreds of gigabytes. When the work area shares
its disk with `/` and `/etc/boxd/boxd.conf` sets no level, `boxd-setup` writes `BOXD_EVICT_AT`, `BOXD_EVICT_TO` and
`BOXD_KEEP_DAYS` that fit the disk and prints what they mean; change them there. Put the work area on a btrfs subvolume
of its own (`boxd-setup` does) so the system's snapshots do not copy build data. The host report shows both
(`work_own`, `work_shared`, `evict_at`) and `tools/host-watch` warns.

### 2. The agents' machine

Install `boxd-client` the same way (on Void the repository line, `sudo xbps-install -S` on its own, then `sudo
xbps-install boxd-client`; on Debian `sudo apt install ./boxd-client_*.deb`), then once per build server:

```sh
box setup <host> --hostname <address> [--port 2222] [--identity <key file>]
```

This writes the ssh entry, remembers the host as the default and installs the Claude Code skill. For a host
that sleeps, add `--wake <hardware address> --broadcast <address>`. Running it again replaces the host's entry, so
give every option you still want.

### 3. Use it

Inside any git worktree:

```sh
box npm test                                         # this worktree's own container box
box --vm --image localhost/toolbox -- docker run --rm hello-world   # after boxd-setup --images on the host
box --image-file ci/Containerfile make test          # the box's image built from a file in the worktree
box --vm --size small -- nproc                       # 2 processors and 2 GB; medium, large and xlarge (8 processors, 12 GB) exist
box --vm --env API_TOKEN ./deploy-check              # hand over one secret from your environment
box --gpu nvidia-smi                                 # a container box with the host's NVIDIA graphics card (CUDA, EGL, Vulkan); box hosts shows gpus=<n>
box --detach make release                            # background run; prints how to read its log
box log <run> --state                                # still running (how old, how long its log was silent), or ended: exit code, when, how long
box log <run> --follow                               # wait for the end, exit with the run's code; last line: box: run <run> exit <code> on <host>
box log <run> --events                               # after it ended: what the host saw meanwhile (memory kills and stalls, a full disk)
box --wait cargo test                                # no host has room now: wait in line instead of exit 75
box --pull target/out make                           # copy results back
box --git cargo test                                 # /job/src is a git repository at this worktree's own commit
box --commit HEAD cargo test                         # run on what a fresh clone at that commit holds, not on your working folder
box --shards 5 -- npx vitest --shard={shard}/{shards}   # five boxes side by side, one line as each ends, tails of the failures
box forward 5901 5900                                # reach a port inside the box from your machine
box serve 8080 8080 --idle 600 -- --gpu --no-sync llama-server --port 8080   # a server that starts on the first connection and is stopped when unused
box ps                                               # what runs in this box
box hosts                                            # every build server: asleep, awake with its load, unreachable
box hosts --pick                                     # the one server a first call would pick now; exit 75 when none has room
box list                                             # every box this machine recorded and the worktree that owns it; asks no server
box stop                                             # stop this worktree's box to free memory; its files stay
box drop                                             # remove this worktree's box and its files now
box --help
```

## The dashboard

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/dashboard-dark.png">
    <img src="docs/assets/dashboard-light.png" alt="The boxd dashboard: three hosts, their boxes, runs, memory and disk" width="900">
  </picture>
</p>

`dashboard/` is a small read-only web page for all your build hosts: boxes, runs, memory, disk, refusals and
removals. It asks each host over ssh with a key that may only read, never wakes a sleeping host, and ships as a
container stack ([`dashboard/stack/INSTALL.md`](dashboard/stack/INSTALL.md)). It is plain files: no build step,
no dependency, no outside request.

## Documents

| Document | What it holds |
|---|---|
| [`docs/troubleshooting.md`](docs/troubleshooting.md) | what you see when a call or a host misbehaves, why, and what to do; every exit code of `box` |
| [`docs/settings.md`](docs/settings.md) | every setting of `/etc/boxd/boxd.conf` with its default |
| [`docs/pod-contract.md`](docs/pod-contract.md) | the call protocol between `box` and `boxd-pod`, and every rule of admission and cleanup |
| [`docs/packaging.md`](docs/packaging.md), [`docs/packaging-debian.md`](docs/packaging-debian.md) | building, signing and publishing the packages |
| [`docs/designs/`](docs/designs) | the designs: installed layout, choice among several hosts, dashboard |
| [`docs/development.md`](docs/development.md) | compiling and running the tests |
| [`client/skill/SKILL.md`](client/skill/SKILL.md) | what the agent is told |
| [`CHANGELOG.md`](CHANGELOG.md) | every release |

## Status

boxd runs day-long agent workloads on two build hosts, and every release is installed on both on the day it is
tagged. It is young software, made for one setup first: expect rough edges on distributions other than Void Linux
and Debian 13, and read the change log before an upgrade.

## Acknowledgements

boxd is glue around the work of others.

Shipped with boxd, under their own licenses:

- [microsandbox](https://github.com/superradcompany/microsandbox) (Apache License 2.0) runs the virtual machine boxes.
  The `microsandbox-bin` package is its unchanged release binary with its license text.
- [IBM Plex](https://github.com/IBM/plex) (SIL Open Font License 1.1) is the typeface of the dashboard; the license is
  in `dashboard/web/assets/fonts/OFL.txt`.

Used on the host or the client, installed from your distribution:

- [Podman](https://podman.io) runs the container boxes, rootless.
- [OpenSSH](https://www.openssh.com) and [rsync](https://rsync.samba.org) carry every call and every file.
- [btrfs](https://btrfs.readthedocs.io) gives the work area its instant resets.
- [Void Linux](https://voidlinux.org) and [Debian](https://www.debian.org) are the systems boxd is packaged for.
- [Node.js](https://nodejs.org) runs the client and the dashboard.

## License

[MIT](LICENSE)
