# Troubleshooting

Find what you see, then read why it happens and what to do. Messages are quoted as the code prints them; `<run>`, `<host>`
and `<box>` stand for the names in your case. `box --help` is the full list of options.

- [Exit codes of `box`](#exit-codes-of-box)
- [No host has room](#no-host-has-room-exit-75)
- [The host does not wake](#the-host-does-not-wake)
- [The host never sleeps](#the-host-never-sleeps)
- [The host is unreachable](#the-host-is-unreachable-exit-255)
- [Ssh is refused or asks for a password](#ssh-is-refused-or-asks-for-a-password)
- [Setup and usage errors](#setup-and-usage-errors-exit-2)
- [The box has no source](#the-box-has-no-source)
- [Files are missing in the box](#files-are-missing-in-the-box)
- [A run was killed for memory](#a-run-was-killed-for-memory)
- [The disk fills](#the-disk-fills)
- [A detached run seems stuck](#a-detached-run-seems-stuck)
- [The call ends with exit 129](#the-call-ends-with-exit-129)
- [A forward or serve channel ends](#a-forward-or-serve-channel-ends)
- [The service](#the-service)

## Exit codes of `box`

A call that handed its command to a server ends with the command's own exit code, and the last line on standard error is
`box: exit <code> on <host>` (`client/box.mts:1785`). A non-zero code therefore does not mean that nothing ran. When
`box` or the server stopped the call, it says so in its own message, and the code means (a command can end with the same
numbers itself):

| Code | Meaning |
|---|---|
| 0 | The command ended with 0, or the call that does not run a command (`box hosts`, `box log`, `box list`) worked. |
| 1 | A call other than the command itself failed: `box log` got an answer that is not a log, `box drop` or `box stop` refused (a command runs in the box, or the server sleeps), `box runs --follow` saw a run end with a code other than 0, `box forward` or `box serve` could not listen, a `--commit` could not be prepared. A command that returns 1 gives the same code. |
| 2 | Usage error: `box` printed one line and the help. Also a box word after an option, and an unknown `--commit` revision. |
| 3 | `box log <run> --events` only: the record of events does not cover the whole run. The lines it has are still printed. |
| 4 | `box log <run> --follow --quiet-limit <seconds>` only: the run wrote nothing for that long. It is still running; nothing was stopped. |
| 75 | No host has room for the call (`NO_ROOM`, `client/box.mts:431`). See [No host has room](#no-host-has-room-exit-75). Also `box hosts --pick` when no host has room. |
| 125 | The server refused the call before the command ran. The line before the end says why, in the form `boxd-pod: <reason>`. With one host (or a placed worktree, or `--host`) this includes `--gpu` where there is no card. |
| 129 | The caller is gone: the process that started the call ended; the command may have done part of its work. Also the code of `box log <run> --follow` for a run that ended without an exit code. |
| 137 | The command's own code when something sent it the kill signal. See [A run was killed for memory](#a-run-was-killed-for-memory). |
| 255 | Ssh itself failed. With `...; nothing was started` the host gave no answer and nothing ran. Without those words the connection may have been lost after the command started (a host reboot, a network drop): check `box ps`, `box runs` and what the command did before running it again. |

One exception: with `--pull`, when the command ended with 0 but the copy back failed, `box` ends with the code of that
`rsync` (the exit line shows it too), after `box: pull <path> failed` or `box: nothing at <path> in the box, nothing pulled`.
The command itself succeeded: fetch again with `box pull <path>` instead of running it again.

Any other number is the exit code of your command, or of `rsync` when the line `box: sync failed (rsync exit <code>); nothing
was started` came before it. `box log <run> --follow` ends with the run's own code, and its last line on standard error is
`box: run <run> exit <code> on <host>`.

## No host has room (exit 75)

With one registered host (also with `--host`) you see the server's own refusal and the exit line:

```
boxd-pod: no room for another virtual machine (<what holds the room>); wait for one to end or stop one
box: exit 75 on <host>
```

or `boxd-pod: no room for another busy box (...)` for a container box. With several registered hosts, when none can take
a worktree's first call:

```
box: no build server has room for this call
  <host>: <reason>
```

and for a worktree already placed on a full host, `box: <host> has no room; hosts that do: ...` or
`box: no other build server has room`. `box hosts --pick` prints the reasons without placing anything.

Why: every box shares one memory cap. A new virtual machine is admitted only when the sizes of the running ones leave room,
and a container box that starts work needs free memory beside the other busy boxes. The reason names what holds the room.

What to do:

- Add `--wait`. The call asks every 30 seconds, keeps its place in line, and prints `box: room on <host> after waiting
  <time>; starting` when it starts.
- Free memory now: `box stop` ends this worktree's box and keeps its files; `box stop --run <run>` ends one detached run.
- Ask for a smaller virtual machine with `--size small` or `--size medium`.
- Add a second build host. A worktree whose host is full moves to a host with room by itself when nothing of its box
  is left on the full host (no box in any state, no run). A pin made with `--host` does not stop this move; it stops
  only the move for load. When the worktree cannot move, the call prints the command that moves it.

Set `BOXD_REFUSAL_JSON=1` for a last line `box-refusal: {...}` that a script can read.

## The host does not wake

You see a long wait, then `box-wake: <host> asleep, waking it` and finally `box-wake: no answer after 120 s`
(`client/box-wake.mts:65,76`); `box hosts` lists the host as `asleep`.

Why: the magic packet did not reach the card, or the card was not armed for it. `box-wake` sends a packet for every
hardware address given to `box setup --wake`, repeats it every 10 seconds, and waits 120 seconds for the build port to
answer. A cold start takes about 40 seconds. The cable wakes the host from sleep or from off; wifi wakes it from sleep only.

What to do:

1. Check what the client stored: the `Match originalhost boxd-<host>` line in `~/.ssh/config` and the entry of `boxd-<host>`
   in `~/.config/boxd/wake.json` (hardware addresses, broadcast address, target). Write them again with
   `box setup <host> --wake <hardware address> --broadcast <address>`, with every other option of the first setup
   (`--hostname`, `--port`, `--user`, `--identity`): it replaces the host's entry.
2. Use the broadcast address of the host's network, not your machine's. A packet does not cross a router.
3. On the host, `BOXD_WIRED` (cable) and `BOXD_WIFI` (wifi) in `/etc/boxd/boxd.conf` name the cards the power module arms
   before each sleep. `boxd-idle arm` arms them now and says `arm: wake on the cable failed` or
   `arm: no wifi card <name>` when it cannot.
4. A host on systemd (Debian) has no power module yet (`boxd-setup` says `BOXD_POWER=on is not supported on systemd
   hosts`). If such a host sleeps, the system's own settings did it, and wake on network is yours to set up there.

## The host never sleeps

Nothing in `boxd-idle` says "will not sleep"; it names the reason. On the host:

```sh
boxd-idle status          # prints ssh, load or keepawake, else "quiet"
boxctl log power          # the log shows "busy: <reason>" when the reason changes
```

`boxd-idle status` does not look at the wake cards: it can print `quiet` on a host that never sleeps because none is
named. Only the power log shows that one (`busy: no-wake-card`).

The reasons (`power/boxd-idle:44-47,65`):

- `ssh`: an ssh connection is open. A login on the admin port 22 always counts, and so does a connection on the build port
  (2222 by default), including a foreground `box` call. List them with `ss -tn state established '( sport = :22 or sport =
  :2222 )'`. Connections from the addresses in `BOXD_IDLE_IGNORE` on the build port do not count (for example the
  dashboard's reads); the port 22 is never ignored.
- `load`: the load over one minute is `BOXD_IDLE_LOAD_MAX` (0.5) or more.
- `keepawake`: a command started with `boxd-keepawake <command>` still runs. Every detached run and every `box forward`
  channel holds the same lock.
- `no-wake-card`: neither `BOXD_WIRED` nor `BOXD_WIFI` is set. The module never sleeps a host nothing could wake.

Sleep comes after `BOXD_IDLE_CHECKS` quiet checks in a row (one per minute, 20 by default). The power module is off
unless `BOXD_POWER=on`.

## The host is unreachable (exit 255)

You see `box: <host> is unreachable (ssh got no answer); nothing was started`, or `box hosts` lists `unreachable`.
An exit 255 without those words is different: the connection may have broken while the command ran (see the table above).

Why: ssh failed. `box hosts` also says `unreachable` when ssh answered but the key was refused (the probe uses
`BatchMode`). The host may be off, the address or port wrong, the build sshd stopped, or the key not allowed.

When the words are `took the connection but did not answer (ssh timed out in the banner exchange)`, the host is up but too
busy to greet: most often its boxes are short of memory, and boxd's own ssh server runs under the same memory limit, so it
stalls with them. Wait a few minutes and try again; see [The boxes are short of memory](#the-boxes-are-short-of-memory).

What to do: run `ssh boxd-<host> pod status` to see ssh's own message, then read
[Ssh is refused](#ssh-is-refused-or-asks-for-a-password) and [The service](#the-service). A worktree placed on that host
stays placed (its box and caches may be there); the call names the hosts that have room and the command that moves it.

## Ssh is refused or asks for a password

You see ssh's own `Permission denied`, a password prompt, or the connection closing.

Why:

- The build account is served by its own sshd on the build port (2222 by default), not by the main sshd on port 22.
  The main sshd refuses the account (`DenyUsers <account>` in `/etc/ssh/sshd_config.d/20-boxd.conf`), and the build sshd allows
  keys only (`PasswordAuthentication no`, `server/sshd_config`). A password prompt usually means the client reached port 22. Check
  `Port` in the `Host boxd-<host>` block that `box setup` wrote in `~/.ssh/config`, and that `--port` matches `BOXD_PORT`.
- The key is not allowed. The account's keys are exactly those added with `boxd-setup --key <file>` (a new `--key`
  replaces the first one) and `boxd-setup --add-key <file> [--from <addresses>]`. `--from` limits a key to addresses, so a
  call from another address is refused. The file's first line must be a public key without options; otherwise `boxd-setup`
  says `needs a file whose first line is a public key`.
- The client offers another key. `box setup <host> --identity <key file>` pins the file; give every other option of the
  first setup too, because it replaces the host's entry.
- A key listed with `boxd-setup --view-key` may only read (`pod status`, `pod list`, `pod ps`, `pod report`, `pod calls`,
  `pod log`, `pod events`, `pod help`); any other call ends `boxd-pod: this key may only read`.
- View keys are set but sshd does not name the login key: every call ends `boxd-pod: view keys are set but the login key is
  hidden; add ExposeAuthInfo yes to the build sshd`. Run `boxd-setup --view-key <file>` again, then `boxctl reload`.

## Setup and usage errors (exit 2)

`box` prints one line and the help. The ones that come first in practice:

- `box: not inside a git worktree`: run it inside a worktree, or name a box with `--pod` for the calls that allow it.
- `box: no build server named; run box setup <host>, or give --host <name>, or set BOXD_HOST`.
- `box hosts: no build server is set up; run box setup <host>`.
- `box: "<word>" is a box word and must come first`: `box log`, `box drop` and the other words must precede every option.
  To run a program of that name in the box, write `--` before it.
- `box: --host <name> after the command would be handed to "<command>", not to box`: put box's options before the command.
- `box: --env <name>: not set in your environment`, or a name that does not end in `_TOKEN`, `_KEY`, `_SECRET` or
  `_PASSWORD`.
- `box: --commit <rev>: not a commit in this repository`.

A server package older than the client is not a usage error and does not give exit 2; upgrade the host. `box forward` and
`box serve` print `box: this build server is older than 0.4.0, forward needs an upgrade` for each connection and keep
running; `box stop --run` says it `needs an upgrade` and exits 125.

## The box has no source

You see `boxd-pod: box <box>: /job/src is empty: no sync has reached this new box (a call with --no-sync makes a box when
there is none); box drop removes it` (`server/boxd-pod:1801`).

Why: `--no-sync` skips the file sync, and the box did not exist yet, so it was made empty with the default options.

What to do: `box drop`, then call again without `--no-sync`. Use `--no-sync` only on a box that already holds your files.

## Files are missing in the box

Why: `box` sends exactly what `git ls-files -co --exclude-standard` lists in the worktree, plus the files of a checked-out
submodule chosen the same way (`client/box.mts:317`). Ignored files stay on your machine, and `.git` is not copied.

What to do:

- Run that `git ls-files` command and look for the file.
- Send an ignored file or folder with `--include <path>` (repeatable).
- For a `.git` folder inside the box use `--git` (one commit, no history) or `--commit <rev>` (a fresh clone's files; a
  submodule arrives as an empty folder). `--history` adds the commits.
- Build outputs stay in the box. Bring them back with `--pull <path>` or `box pull <path>`. After `--detach` the files
  outside `/job` go when the idle box is removed; keep results under `/job/src` at a path git ignores.
- Old files the box still has are the reverse problem: `--clean` makes the source folder exactly the worktree. After a
  sync, `box: sync complete; <n> folders deleted here stay on the server because they hold files git ignores: ...` names
  folders that you deleted but whose ignored contents stay.

## The boxes are short of memory

You see, at the start of a call or while it runs (a detached run has it in its log, `box log <run>`):

```
boxd-pod: this host's boxes are short of memory: every process in them waited for memory <p> % of the last minute (the boxes use <used> of <max> MB); this command will be slow and the kernel may end a process of it (wait, or use another build server)
boxd-pod: <HH:MM:SS> UTC this host's boxes are short of memory: every process in them waited for memory <p> % of the last minute (the boxes use <used> of <max> MB); this command is slowed and the kernel may end a process of it
boxd-pod: <HH:MM:SS> UTC the out-of-memory killer ended <n> processes in box <box>; the box's limit is <mb> MB (kernel log: dmesg)
```

Why: the boxes of the host together reached their memory limit, so the kernel makes their processes wait while it frees
memory, and may end one. boxd's own ssh server lives under the same limit, so calls to that host can also time out.

What to do: wait for the other work to end, use another build server (`box hosts` shows each one's memory), or make your
command use less memory. The last line names a process ended in your own box: see the next section.

## A run was killed for memory

You see exit 137, or a step of the command that died (any exit code), and, from the host, one of:

```
boxd: the out-of-memory killer ended <n> processes in box <box> during this command; the box's limit is <mb> MB (kernel log: dmesg)
boxd: the command in box <box> was killed (exit 137): the host's out-of-memory killer ended a process of the boxes meanwhile (kernel log: dmesg)
boxd: the virtual machine of box <box> ended under this run: the host's out-of-memory killer ended a process of the boxes meanwhile (kernel log: dmesg)
boxd: the out-of-memory killer inside the machine of box <box> ended <n> processes during this command; the machine is size <size>, <mb> MB: a larger --size (with --recreate) or fewer jobs at once may fit
```

Why: the memory of the boxes together (or of one box) went over its cap. The kernel killed a process of the boxes, not
necessarily the one that used the memory. The last line (a virtual machine box, since 0.4.104; a detached run's log has the
same `[boxd] guest kernel: ...` lines) means the machine itself was too small for the work: its own kernel killed a process
inside it, while the host had memory left.

What to do: for a detached run, read what the host recorded:

```sh
box log <run> --events
```

It prints one `key=value` per line: memory stalls, kills, in a virtual machine `guest_kills` and `machine_size`, a full
`/job` (`disk_full`), network card stalls, and other busy boxes (`others`, `siblings`). Exit 3 and `box: the event record of
run <run> does not cover its window (<why>)` mean the record is incomplete; the lines are still printed. Then raise the
size with `--size` (a virtual machine box needs `--recreate` to change it), run fewer boxes at once, or give the command
less to hold.

## The disk fills

You see `No space left on device` in a command, `disk_full` in `box log <run> --events`, or boxes and caches that vanished.

Why: retention removes whole box folders, never single files, in three cases: a folder unused for `BOXD_KEEP_DAYS` (14),
the least recently used folders while the work area is above `BOXD_EVICT_AT` percent (70) until it is under
`BOXD_EVICT_TO` (60), and the folder of a worktree that is gone. Idle boxes are removed after `BOXD_TTL` seconds (1800).
Each removal in those three cases is one line in `cache/evictions.log` under the work area
(`/var/lib/boxd/work/cache/evictions.log` by default): time, box, reason. Apart from them, a reset (`boxd-reset`)
removes every box folder and writes no line there; the power module runs one before a sleep when the root file system
is at `BOXD_RESET_AT` percent (85) or more. A host whose disk is shared with the system gets lower levels from
`boxd-setup`.

What to do:

- Read the log: `tail /var/lib/boxd/work/cache/evictions.log`. A line such as `idle machine removed, <box> asked for room`
  means a machine was removed to admit another call.
- Change the levels in `/etc/boxd/boxd.conf` (see [`settings.md`](settings.md)), they apply at the next pass of the
  reaper, within a minute (every `boxd-pod` call reads the file); no restart is needed.
- A virtual machine box has fixed sizes for `/job` and `/cache` (`BOXD_VM_JOB_DISK`, `BOXD_VM_CACHE_DISK`); a full one is
  `disk_full` in the events.
- Remove a box you no longer need with `box drop`.

## A detached run seems stuck

`box runs` prints one more line on standard error for a run that wrote nothing for an hour: `box runs: <box> run <run> on
<host> has written nothing for <time>; it may hang, or it writes elsewhere: launch such a job with --alive <path> ...`.

What to do: `box log <run> --state` shows `quiet=` (seconds since the last output) and `age=`. `box ps` lists the
processes in the box, oldest first. `box stop --run <run>` ends that run and nothing else. For a script that must give
up on silence: `box log <run> --follow --quiet-limit <seconds>` exits 4 and leaves the run running.

## The call ends with exit 129

You see `box: the process that started this call is gone; ending the call (use --detach for work that must outlive its
starter)` or, from the host, `boxd-pod: the session that started the call is gone; the call was ended`.

Why: a foreground call lasts as long as the process that started it. When an agent is killed, its box command ends too.

What to do: use `--detach` for work that must outlive its starter, and read it later with `box log <run> --follow`.
`BOXD_KEEP_ORPHAN=1` turns the check off for calls such as `box forward`.

`box log <run> --follow` also exits 129 with `box log: run <run> ended without an exit code: its box or the build server
went down under it`.

## A forward or serve channel ends

- `box forward` and `box serve` end with exit 129 when the process that started them is gone: `box forward: the process that
  started it is gone; forwarding ended` and `box serve: the process that started it is gone; serving ended`.
- `boxd-pod: box <box> is not running`: a forward needs a running container box. Start it with a call, or use `box serve`,
  which starts the server on the first connection. `boxd-pod: forward is for container boxes` means the box is a virtual
  machine; `boxd-pod: no box <box>` means there is no such box.
- `box serve: the server did not start: <reason>`, for example `the port did not answer within 180 seconds` or
  `<path> did not answer with status 200 within 180 seconds`. Raise `--start-wait` (5 to 3600) when the server loads a
  model, and check `box log <run>`.
- A server started with `box serve --idle <seconds>` is ended by the host when no connection was open for that long; its
  log says `boxd-pod: run <run> ended after <n> idle seconds (no connection through pod forward)`. The next connection
  starts it again.
- Since 0.4.99 a close by the server in the box ends the channel at once.
- `box serve: cannot listen on <address>:<port>`: the local port is taken. Port 0 picks a free one.

## The service

On the host, as root:

```sh
boxctl status      # boxd, boxd-sshd and boxd-power, and "power module: on|off"
boxctl check       # the conditions boxd needs; exit 1 when one fails
boxctl log         # the last 100 lines of the build sshd's log; also: boxctl log boxd | power, and -f to follow
boxctl start       # brings boxd up; boxctl stop ends it, boxes included, files stay
boxctl reload      # restarts the build sshd (and the power module when on); boxes untouched; see settings.md for the limits
```

`boxctl check` prints one line per failed condition, from `server/boxctl:29-35`:

- `boxctl: run as root`
- `boxctl: account <name> does not exist (run boxd-setup)`
- `boxctl: work area <path> is not mounted (run boxd-setup)`
- `boxctl: service boxd-sshd is not enabled (run boxd-setup)`
- `boxctl: BOXD_POWER=on but service boxd-power is not enabled (install boxd-power, run boxd-setup)`
- `boxctl: BOXD_POWER must be off or on, not <value>`

When all hold it prints `boxd: conditions hold`. Run `boxd-setup` again at any time; it is safe to repeat. A port already
used by something else: set `BOXD_PORT` in `/etc/boxd/boxd.conf` and run `boxctl start` (on Debian `boxd-setup` enables
the service but does not start it, so that you can set the port first).
