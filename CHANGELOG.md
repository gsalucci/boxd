# Changelog

## 0.4.111

- **No change to boxd itself: a test of 0.4.109 fixed.** The test that the "short of memory" line is said once per stall
  rewrote its fake pressure file in place. On a slow machine the watcher could read it half-written, find no number, and say the
  line a third time; the release workflow of 0.4.110 failed on that. The test now writes the file aside and renames it, as the
  kernel's own file is never half-written. 0.4.110 is otherwise the same release.

## 0.4.110

- **A `--gpu` box gets `/dev/nvidia-modeset` after a reboot too.** The card file that tells boxes which device files they get
  (`/var/run/cdi/nvidia.yaml`) lists only the files that exist when it is written. After a reboot nothing creates
  `/dev/nvidia-modeset` until a program asks for it. On 16 Dec 2026 a build server came back with a new card and its boxes had
  no `/dev/nvidia-modeset`, which a box running Xorg on the card needs. The service start and `boxd-setup` now run
  `nvidia-ctk system create-device-nodes --control-devices` first. A failure there is ignored: the file is still written
  and the service still starts.

## 0.4.109

- **Callers are told when the boxes are short of memory.** On 15 Dec 2026 the boxes of the laptop host spent 82 % of five
  minutes waiting for memory: a game in one box was killed, boxd's own ssh server (which runs under the same memory limit)
  stopped answering, and nothing told anyone why. Now:
  - a call that starts while every process of the boxes waited for memory at least 10 % of the last minute (`BOXD_STALL_PCT`)
    gets `boxd-pod: this host's boxes are short of memory: ... (wait, or use another build server)` on standard error;
  - while a command runs, the host looks every 15 seconds and writes a line with the time when the boxes become short of memory
    (once per episode), and when the out-of-memory killer ends a process in the command's own box, at once instead of only
    when the command ends. A foreground call gets it on standard error, a detached run in its log (`box runs`, `box log`),
    always before its `EXIT` line;
  - when a host takes the ssh connection but never answers, the client says the host is overloaded, most often because its
    boxes are short of memory, instead of only "unreachable" (a call, and `box hosts`).

## 0.4.108

- **A container box ignores the image's `ENTRYPOINT`.** A box is started as `<image> sleep infinity` so it stays up between calls. An
  image with its own entrypoint (a start script, common in images written for docker) ran that script as the box's main process
  instead; when the script ended, the box stopped, and every command running longer than a few seconds died with exit 137, with
  no out-of-memory kill anywhere (15 Dec 2026, a game runtime's image in a `--gpu` box). Now the box is created with
  `--entrypoint=`. A box made before 0.4.108 keeps its old start until it is made again: `--recreate` once, or a changed
  `--image-file`.
- **Documentation:** an `--image-file` build runs in the file's own folder, and `FROM` must name the registry.

## 0.4.107

- **`box --include` no longer follows links into other folders.** The walk of an included folder followed a link to a
  folder, so a Wine prefix (`dosdevices/z: -> /`) made `box --include <prefix>` read the whole file system and fail with
  `EACCES: permission denied, scandir '.../dosdevices/z:/root'` before anything was sent (15 Dec 2026). Now links stay
  links: one inside the worktree is sent as a link, one that leaves it is not sent (as for every synced link), so the box
  recreates it if it needs it. A test also fixes that a later sync without `--include` leaves an ignored folder the box
  holds alone, and that `--clean` removes it.

## 0.4.106

- **`pod report` gives a running container box's peak memory.** The `mem_peak_mb` word of a `box` line was a dash for every
  container box, so the peak of a container run could be read only from inside the box (`/sys/fs/cgroup/memory.peak`). On 15
  Dec 2026 a game runtime being sized for a host asked for it. Now a running container box reports the `memory.peak` of its
  cgroup in megabytes: the most it held since it started. A stopped box, an unreadable cgroup or a kernel without the file
  (before 5.19) still shows a dash. Machines are unchanged.
- **Documentation: a `--gpu` box may run its own Xorg on the card.** For GLX on the card, Xorg's `ModulePath` must name the
  host's `/usr/lib/nvidia/xorg` first (measured on driver 595.112.07, RTX 2080, Ubuntu 22.04 image).

## 0.4.105

- **Removing a box removes its image archive, and disk pressure removes the archives of removed boxes first.** A machine box
  built from a Containerfile keeps its image as an archive, `cache/images/built-<box>.tar`. Removing the box left that file
  behind until the daily pass, 7 to 14 days later. On 9 Dec 2026 on a build host, 182 such files of removed boxes held most of the
  work area. The disk-pressure pass removes box folders only, so it took 71 of them in 70 minutes while the fill fell only
  from 45 to 42 percent. Now every removal of a box (by age, by disk pressure, `box drop`, the collector) takes its archive
  with it. While the disk is over `BOXD_EVICT_AT`, each pass first removes the archives of boxes already gone, whatever their
  age, and takes no folder in that pass; `cache/evictions.log` gets one line, `image-archives`, `disk <n> percent full,
  <count> files of boxes already removed`.

## 0.4.104

- **A foreground call in a machine box says when the machine's own out-of-memory killer took processes.** Detached runs in a
  machine have printed the guest kernel's kill lines since 0.4.12; a foreground call printed nothing, so a build whose
  compiler was killed inside the machine ended with a bare exit code. On 8 Dec 2026 builds in 4096 MB machines ended with exit
  101 near such kills, and their callers then asked for a size the host could never give. Now a foreground call without a
  terminal ends, after the command's own output, with the kill lines (`[boxd] guest kernel: Out of memory: Killed process ...`)
  and one line on standard error: `boxd: the out-of-memory killer inside the machine of box <box> ended <n> processes during
  this command; the machine is size <size>, <megabytes> MB: a larger --size (with --recreate) or fewer jobs at once may fit`.
  The exit code is the command's; nothing is added when nothing was killed; a call on a terminal is unchanged.
  The command does not see the wrapper, in a foreground call or a detached run: its environment is unchanged, the image's program
  runs (not a shell builtin of the same name), no `Killed` line is added when it dies by a signal, and `box ps` leaves the
  waiting shell out.

## 0.4.103

- **Waiting calls no longer lose their place while they wait for the room lock.** On 8 Dec 2026 fifteen calls asked one
  host for a machine at once. Each call takes the room lock in turn, and the line to it grew to 2 to 4 minutes, longer
  than a ticket lives (`BOXD_QUEUE_LIVE`, 120 seconds since its last ask). Every ticket died while its call was still in
  that line; each call that got the lock gave way to an earlier ticket that fitted, whose own call then found its ticket
  gone and gave way in turn. Nobody was admitted for 35 minutes while the host had no machine running. A waiting call now
  holds its ticket (a shared lock on the ticket file) from before it asks for the room lock until it is admitted or
  refused, and a held ticket is live whatever its age.

## 0.4.102

- **A host that falls asleep in the middle of a host check no longer holds the call.** The check (`pod status` over ssh,
  made by `box hosts` and before a new box is placed) had a time limit only for the connection; on 7 Dec 2026 a host
  went to sleep right after accepting one, and `box hosts` waited without end and listed no host at all. The check now
  gives up after about 15 seconds of silence (ssh keepalive) and after 30 seconds in any case (`BOXD_PROBE_MS`); that
  host is then unreachable and the other hosts are used as before.
- **A machine size that could never fit the host is refused as such at once.** Asking an existing machine box for a
  size that never fits this host (`--size xlarge` on a host whose cap is below 12288 MB) said "add --recreate", and
  `--recreate` then met the "never fits" refusal; now the "never fits" refusal comes first, with or without
  `--recreate`, and the box is kept. A size change that fits still asks for `--recreate`.

## 0.4.101

- **A container box says when the out-of-memory killer took processes in it.** Before, only a command that itself ended
  with exit 137 got a line; a process it started (a test worker, a compiler) could be killed while the command went on,
  and the run showed only that step failing. Now any call or detached run during which the kill count of the box's own
  cgroup rose ends with `boxd: the out-of-memory killer ended <n> processes in box <box> during this command; the box's
  limit is <mb> MB (kernel log: dmesg)`, whatever the exit code. Seen on 3 Dec 2026: five killed attempts of a harness at
  a 6144 MB box limit, with nothing said.
- CI: the tests pass in a Gitea job container too (ended processes are collected with `tini -s`; the contract test sees
  a call queued on a lock through `/proc/<pid>/wchan`, as `/proc/locks` is empty in a container), the release workflow
  runs only on GitHub, and the test job takes about 3 minutes instead of 4.

## 0.4.100

- The build sshd now refuses every kind of forwarding (`DisableForwarding yes`); before, a listed key, a read-only one too,
  could forward a Unix socket of the build account.
  **After the upgrade, on every host:** `/etc/boxd/sshd_config` is kept when it was edited (`boxd-setup --view-key` may
  have edited it). Check that it has the line `DisableForwarding yes`, add it if not, then run `boxctl reload`.
- **The documentation was checked against the code and refreshed.** A new `docs/troubleshooting.md` goes by symptom, with
  every exit code of `box`; the skill is organized by task and lists the exit codes; `docs/settings.md` explains every
  setting of `boxd.conf` (`BOXD_IDLE_IGNORE`, `BOXD_VM_TMP_DISK` and `BOXD_VM_IDLE_MIN` were missing on one side); the
  contract, the packaging documents, the dashboard install and `docs/development.md` (all 24 test files) match the code;
  the designs say what was built differently. A new test, `tests/docs-check.sh` (run by `tools/test-shell`), fails when
  settings, links, test files, documented options or the lists the documents repeat from the code drift.
- `BOXD_USER`, like `BOXD_WORK`, is chosen before the first `boxd-setup`: `boxd-setup` never handed the old account's
  files to a new one, though its header said to run it again after a change. The header and the documents now say so.
- `box --help` says how a machine made again is sized (from its recorded memory peak, large at most).

## 0.4.99

- **`pod forward` ends the channel the moment the box's server closes the connection.** socat waited half a second for the caller to
  end too, and a request the caller sent on that dead connection meanwhile was lost: an HTTP client that reuses a kept-alive connection
  through `box serve` lost 29 of 47 model requests on 2 December. The call now reads socat's notices and ends it on the server's end of
  file (exit 0); an end on the caller's side keeps the half second for the reply. `box forward` and `box serve` write out what they still
  hold for the local connection before they close it.

## 0.4.98

- After a move for load (0.4.97), a worktree stays where it went for an hour before load can move it again. On its first night a
  worktree moved to the idle host at 00:01 and back at 00:28, because its own build and others moved the load with it; each move costs a
  sync and, the first time, a cold build.

## 0.4.97

- **A worktree leaves a host that has been overloaded for minutes.** A placed container worktree moved only when its host had no memory
  for the call, so on 30 Nov builds waited behind one host at load 20 to 52 on 16 processors for hours while the other idled. Now, at most
  once in 5 minutes per worktree, a call asks its host's load; when it is above the processors now and over 5 minutes, and another host
  with room is idle (load below a quarter of its processors, or asleep), the worktree moves there and one line says so and that the
  next build starts cold. Decided after asking the agents that use boxd; their limits are kept: never while a run of the box still runs
  on the old host, never for a worktree placed with `--host` (that now pins it), never for a call with `BOXD_STAY=1`, for scripts whose
  calls must stay together. A normal call pays one `pod status` at most every 5 minutes.

## 0.4.96

- **`box --git` run from a git hook no longer damages the worktree.** git gives a hook `GIT_DIR` and `GIT_INDEX_FILE`, and the git calls
  that build the temporary repository for the box inherited them, so they acted on the hook's own worktree: its branch was
  detached and its index replaced (staged work lost from it), then the call failed with `ENOENT: scandir /tmp/boxd-git-.../.git`
  (reported on 30 Nov, from a pre-commit hook in a linked worktree). Every git call on another repository than the caller's (that
  temporary one, and the other worktrees `box list` and `box gc` look at) now runs without the variables `git rev-parse
  --local-env-vars` names. A test replays a real pre-commit hook in a linked worktree.

## 0.4.95

- A call with `--host <name>` that moves the worktree to another server now says so on standard error: `box: --host moves this
  worktree from <old> to <new>: later calls go there; ...`. It moved silently before, so an agent that looked for a file on both servers
  with `box --host <name> sh -c ls ...` moved its worktree without knowing, and its next run went to the other server (reported on
  29 Nov). The skill now says how to look without moving: `box pull --host`, `box log --host`, `box ps --host`.

## 0.4.94

- The skill, `box --help` and the line `box --detach` prints said to keep a detached run's results under `/job/src`, but every
  call syncs `/job/src` to match the worktree and deletes the files it does not have, so a result file git does not ignore was gone
  after the next `box` call (reported on 29 Nov: a run's `full.log`, lost to a `box sh` and run again). They now say: under `/job/src`
  at a path git ignores. Files git ignores were already kept by the sync; nothing in the sync changes.

## 0.4.93

- `box list` marks `moved` the box a worktree left on its old host after it moved (by itself when its host had no room, or with
  `--host`): that host removes the copy after its time limit, and calls go to the new host. Both rows used to read `here`, as if the
  worktree had a live box on each (reported on 29 Nov).

## 0.4.92

- The time bump after a sync (0.4.91) also reads the log of an rsync that writes a line break of a file name as is
  (the public test machine's rsync did; 3.5.2 writes it as \#012): such a name was split in two and its file kept the old time. Found by the
  public release tests of 0.4.91, whose release was therefore not made on GitHub.

## 0.4.91

- A sync no longer brings back a stale build. rsync gives a file it rewrites the local modification time, so a file changed
  inside the box and built there came back older than that build, and cargo kept the stale binary (reported on 29 Nov:
  two full test suites, about 50 minutes, ran an old build). The server now logs what the sync wrote and gives every
  existing file whose size (or, with `--checksum`, content) changed one common time, the end of the sync. New files keep
  their local times. A box-side edit that kept the file's size is still not seen without `--checksum`.

## 0.4.90

- The collector no longer removes the box of a live worktree when it runs inside a sandbox. A call from a bubblewrap sandbox that hides
  other projects (on 2026-11-28, an agent in such a sandbox) ran the pass after it, saw two live worktrees as missing, and removed their
  boxes 15 minutes later. Every record now keeps the mount namespace of the call that made it, and a missing worktree is judged only from
  that view, or from the widest view once no process sees through that namespace any more. `box gc` names a record it cannot judge
  (`is not visible from here`), `box list` marks it `unseen`, and `box drop --pod` counts its worktree as present.

## 0.4.89

- **`box stop` and `box drop` say when a forward channel holds the box.** A `box forward` channel holds the box's busy
  lock for as long as it is open, so a stop was refused with "still has a command running in it" and no word of the
  forward; an agent found its own forward only after listing runs and processes. The `box` line of `pod report` now ends
  with `forwarding=yes` or `forwarding=no`, and the refusal adds "a box forward channel into it is open: end that box
  forward first".

## 0.4.88

- **The sync now carries the files of a checked-out git submodule.** The client lists the worktree's files with
  `git ls-files`, where a submodule is one entry, so every file inside it was left out: a cargo build in a box failed with
  `no matching package named ... found` for a vendored crate until `--include` named the folder, and two more agents hit
  the same wall. git is now asked again inside every checked-out submodule, nested ones too, with that submodule's own
  ignore rules. A submodule that is not checked out still arrives as an empty folder.
- **`pod status` says how long the host keeps an unused box folder.** Its new last word `keep_days` is the host's
  `BOXD_KEEP_DAYS`. The skill and the dashboard said 14 days for every host, but a host that shares its disk with its owner
  keeps folders 3 days, and an agent that trusted the 14 lost a virtual machine disk it then had to rebuild for 15 minutes.
  `box hosts` shows the word.
- **A new box that no sync reached says so.** A call with `--no-sync` where no box existed made one with no source and the
  default options, without a word; the real start then needed `box drop`, because `--kvm` cannot be added without
  `--recreate`. The server now prints `boxd-pod: box <box>: /job/src is empty: no sync has reached this new box ...` once.
- **The skill says that `/cache` belongs to the box's root** when the box was made without `--user`: an account made inside
  the box (for abuild) gets "Permission denied" there and needs `--user` or its own `CARGO_HOME`.

## 0.4.87

- **A forward whose caller hung up during a reply is no longer logged as a failure.** socat exits 1 both for a closed port
  and for a caller that stops reading before the reply ends (a streaming model client, a killed ssh), and a session without
  a terminal gets no hangup signal, so such channels were logged with exit 1. On the tower 636 of 1,108 calls of one night
  were these, with every request answered; the call log and the dashboard showed them as failures. The server now keeps
  socat's error line and passes it on when the channel ends: an error on the caller's side is exit 129 with reason
  `caller gone`, as the contract always said for a hangup. A closed port still gives 1, which `box serve` probes read.

## 0.4.86

- **Two calls of one worktree no longer collide in the file sync.** The server let two syncs into the same box run at once,
  and each rsync's `--delete` removed the other's half-written temporary files, so a builder that ran two `cargo test`
  calls in parallel had one of them fail in the sync. A sync into a box now waits for the one already running there
  (`jobs/<box>/.sync`); a pull does not wait.
- **The host watcher now flags a host kept awake by an open login.** The sleep module counts every connection on the admin
  port 22 as work, and the watcher only flagged a host awake without work when the keepawake lock was held; a terminal left
  logged in on the tower (a system monitor, no input for 3 days) kept it from sleeping since 23 Nov without a finding. A host
  awake with no work whose last busy reason is ssh for 24 samples in a row (2 hours) is now a warning that says how to list
  the logins.
- **The contract test no longer leaves runs behind.** At exit it waited for every process it had started, but a run a
  failed case left blocked on the fake engine never ends, so the wait hung and a test killed meanwhile left that run alive
  (one lived from 24 to 26 Nov on the client machine). Unless every case passed, the test now ends its processes itself.
- **The skill no longer suggests pinning `box hosts --pick` with `--host` for a placed worktree.** It said a script could use
  it to force `--host` for an already placed worktree; a caller that did so before every call moved its worktree whenever the
  load shifted, and each move built the box again on the other host and left the old one holding memory (seen 26 Nov).
- **A client test that failed now and then is fixed.** The dashboard capture ran the real server without its card-folder
  setting, so the machine's own graphics card description (written by the driver tools at some boots) made the report say
  `gpus=2` against the recorded `gpus=0`. The capture now points that folder at an empty path, like the other host files.
- **Two lock checks of the contract test no longer race the idle watcher.** They tried the lock on `.forwarding` once,
  without waiting, while the run's watcher takes it for an instant at every look; they now wait for it, with a bound.

## 0.4.85

- **A model server is not a build.** 0.4.84 counted every box with a call or a run going in the `busy` word, so a model
  server started by `box serve` (a detached run with `--idle-exit`) made its host look half loaded for hours while its
  processors idled (seen 25 Nov: a server on the graphics card at load 0.8 steered every build away from that host). A box
  whose live run was started with `--idle-exit` is no longer counted. Known limit: a build called into that same box while
  its server runs is not counted either.
- **A test that failed under load is fixed.** One check of the forward idle timer moved the test clock back and released the
  channel in one step, so a look that read the old clock ended the run; it now lets the timer look twice on the new clock first.

## 0.4.84

- **Two builds placed seconds apart no longer land on the same host.** The 0.4.83 rule counts spare processors from `load1`,
  the load of the last minute, which has not moved seconds after a build starts (measured 25 Nov 06:05: two new boxes placed
  7 seconds apart both went to the 16 processor host; ten minutes later it was at load 16.9 while the 12 processor host sat at
  0.19). `pod status` now ends with `busy=<n>`, the boxes a call or a run holds right now (one non-waiting lock test per box
  folder, no engine call). For a container call the client counts the load as at least `busy * cpus / 2`: one running call is
  half the host, two or more are all of it. A server without the word leaves the rule as it was. Unchanged: the sort around
  it (asleep last, a host with load above its processors last, steps of 2, then free memory), and that flag still reads the
  measured `load1` only. Known limit: a box that holds its lock while idle, such as a model server started by `box serve`,
  counts as a running call and makes its host look half loaded.
- **`box drop` is logged as what it is.** The server wrote the reason `worktree gone` for every removal through `pod drop`,
  also for an explicit `box drop` whose worktree still exists (seen 25 Nov: the host's report and `cache/evictions.log`
  said `worktree gone` for a live worktree, and the box's next call repeated it). The plain `pod drop <box>` now says
  `dropped on request`; the collector's `pod drop <box> idle` keeps `worktree gone`. The client reads only the sizes of
  that line, so older clients are unaffected.

## 0.4.83

- **A container call goes to the host with more spare processors.** Among the hosts with room, the client used to take the
  one with the most free memory, so a big host took every build until its load passed its processor count while a small one
  idled (measured: load 12 on 16 processors against 0.5 on 12). It now looks first at spare processors (`cpus` minus `load1`,
  counted in steps of 2 so a small difference decides nothing), then at free memory. `box hosts --pick` and the choice log
  name this reason `calm`. Unchanged: the memory admission of the server, the rule for machines (the smallest cap that
  fits), a host with load above its processors still comes last, a sleeping host keeps its place. Known limit: the load is
  that of the last minute, and a host is chosen once when a box is made, so two builds placed minutes apart can still land
  on the same host.
- The skill text says how to send many short commands through one `box forward` channel with ssh connection sharing, and
  that `box pull` fetches a file git ignores.
- The README's first screen has a terminal recording, the install lines and a comparison table; the repository has a
  contributing guide, a code of conduct, a security policy, issue forms and a pull request template.

## 0.4.82

- `box serve --ready-path <path>`: the server counts as started only when an HTTP GET of that path answers with status 200,
  for servers that accept connections while they still load (a model server). Without it nothing changes.
- `box serve`: a server that ends while its port is awaited fails the connection at once (`the server ended with exit
  <code> before the port answered`) instead of after the whole `--start-wait`; that wait now counts from the end of the
  start call, so a long file sync or image build no longer eats it; a relay started while the server still runs uses it
  and starts no second one; a client that hangs up during a restart no longer leaves a connection behind that kept the
  idle stop from firing.
- Idle stop (`--idle-exit`): a connection that opens while the run is being stopped is no longer killed with it (it waits
  and then finds the run gone); a relay process killed hard no longer makes a long connection count as idle; late output
  of the run no longer overwrites the lines the build server appended to its log.
- `BOXD_REFUSAL_JSON=1`: the line lists every server the client asked, not only the refusing one, and `text` is never
  empty. `box list` marks `gone` exactly when the collector counts the worktree as gone.

## 0.4.81

- `box list`: every box this machine recorded and the worktree that owns it, from the local record only (no server is
  contacted), tab separated: host, box, worktree, then `here` for the worktree you are in or `gone` for one that no longer
  exists. The "no box" hint of `box ps` names it.
- `BOXD_REFUSAL_JSON=1`: a call that ends with exit 75 because no build server has room adds one last line on standard error,
  `box-refusal: ` and one JSON object (`exit`, `waitable`, per host the state or reason and the figures it reported, and the
  sentence already printed). Without the variable nothing changes.
- The shared package caches are no longer cleaned while a build is live on the server: under disk pressure the caches wait
  until no box is busy, unless the disk is at or above a hard level halfway between the eviction level and full (85 percent
  for the default 70). A build can no longer lose cache files it is reading. `evictions.log` says when the caches were kept
  and when they were cleaned although a build was live.

## 0.4.80

- `box serve <local-port> <box-port> -- <box arguments>`: a server in a box that runs only while it is used. It listens on
  127.0.0.1, starts the server on the first connection (any command, any image, with the usual box arguments), holds that
  connection until the port answers (`--start-wait`, 180 seconds unless given) and relays like `box forward`. The build server
  ends the run when no connection has been open for `--idle` seconds (300 unless given), so a model server gives its memory
  back and a host that sleeps can sleep; the next connection starts it again. A start that fails closes the connection
  without a byte and says why on standard error.
- `--detach --idle-exit <seconds>` (container boxes, 10 to 86400): the same rule for a run started by hand. The host ends the
  run when no `pod forward` channel into the box has been open for that long, counted from the start until the first
  channel, and writes the reason into the run's log.

## 0.4.79

- `--gpu`: a container box can use the build server's NVIDIA graphics card, for compute (CUDA) and for accelerated rendering
  (EGL, Vulkan). The card comes through the Container Device Interface: device files, driver libraries and the Vulkan and EGL
  vendor files are put into the box; the CUDA toolkit, a Vulkan loader or Mesa utilities belong in the image. Kept by the box
  like `--kvm` (adding it needs `--recreate`), refused for virtual machine boxes and on a server without a card. Every `--gpu`
  box sees the whole card and shares its memory with the others; there is no admission for it yet.
- A server needs the NVIDIA driver and nvidia-container-toolkit; `boxd-setup` says whether `--gpu` boxes are available. The
  device description is written to `/var/run/cdi/nvidia.yaml` at every start of the build service, unless `/etc/cdi` already
  holds one, and removed when the card is gone.
- `pod status` and `box hosts` end with `gpus=<n>`. A first call with `--gpu` goes only to a server with a card (an awake one
  that reports a card before a sleeping one); none has one: exit 75, `no graphics card`. `box hosts --pick --gpu` answers the
  same question. The dashboard shows the card count on a server that has one.

## 0.4.78

- Swap on zram now counts at its full size against the memory cap of the boxes. The default cap is 85 percent of the host's
  memory less the whole swap the boxes may put on zram (it was less half of it, a fixed 2 to 1 guess). Measured on two hosts:
  model weights in swap do not compress (5335 MB swapped took 4952 MB of memory), and the peak passed the reserved half on
  both. A host with zram swap gets a lower default cap at the next start of `boxd-sshd`; a set `BOXD_MEM_MAX` is kept, and the
  start warns when it plus the swap limit is over 90 percent of the host. To keep a higher cap, lower `BOXD_SWAP_MAX`.
- The host watcher's zram finding follows: it fires when the peak is above the swap limit of the boxes. It no longer reads a
  machine placed on a busy host as a placement without room.

## 0.4.77

- `box hosts --pick` (and `box hosts --pick --vm`) prints the one build server a first call for a new box would pick now, as one
  tab separated line: host, reason, each host's state. Exit 75 with the reasons on standard error when no server has room. It
  places nothing, records nothing and never wakes a host. A script that has to choose a host itself (to force `--host` for a
  worktree that is already placed) no longer compares the status numbers by hand: one such script took "room, lower load" and
  landed on a server at five times its processors.
- `box hosts` with an unknown argument now exits 2 with a usage line; it was ignored before.

## 0.4.76

- The first call of a worktree now passes over a busy build server: among the servers with room, one whose load is above its
  processor count comes after every calm one (for `--vm` too). Until now the choice looked at free memory only, and the same test
  suite was measured at 1015 seconds on a loaded server against 443 on a calm one. It is only an order: a busy server is still
  chosen when it is the only one with room, and a server that reports no load behaves as before. The choice line names the
  reason: `<host>=busy, load 35 on 12 processors`.

## 0.4.75

- `box ps` without `--pod`, when the build server has no such box, now adds one line: the name it asked is this worktree's own
  box, and a box started with `--pod <name>` is asked with `box ps --pod <name>`. A caller whose boxes all have names read the
  bare "no box" as "my box is gone".
- Skill text: a tool kept in `/cache` may still need its system libraries in each new box.

## 0.4.74

Two faults found within the hour of 0.4.72 and 0.4.73, on real hosts.

- `pod log` for a running run started without `--alive` printed the shell's own complaint on standard error at every call (`boxd-pod: line 949: …/runs/<run>.alive: No such file or directory`), so `box log <run> --state` and the new `--quiet-limit` showed it each time they asked. The answer itself was right. It is silent now.
- The host watcher's new zram finding compared its two numbers as text, so a peak of 24 MB counted as more than a 3934 MB swap limit and a false finding was written. They are compared as numbers.

## 0.4.73

Following a run can give up when the run goes silent, a call can say where its time went, and the toolbox image carries the compose plug-in.

- `box log <run> --follow --quiet-limit <seconds>`: follows as before and, when the run is still running and has written nothing for that long (`quiet` as `--state` shows it, so `--alive` counts), stops following, says `box: run <run> on <host> has written nothing for <n> s (limit <l> s); it is still running, nothing was stopped` and exits 4. The run is not touched. It replaces a caller's own loop over `box log <run> --state`. The state is asked every 30 seconds (`BOXD_RUNS_POLL_MS`).
- `BOXD_PHASES=1`: a call that runs a command prints one more line on standard error before `box: exit`: `box: phases room=<s> sync=<s> run=<s> on <host>`, whole seconds for waiting for room, the file sync and the command on the server. Without the variable nothing changes. Not with `--shards`.
- The toolbox image (`localhost/toolbox`) now installs `docker-compose`, so `docker compose` works in a machine box without a preparation step. A host has it after its image is built again (`boxd-setup --images`).

## 0.4.72

The memory that compressed swap really takes is in the host report, and the host watcher says when it passed what the cap leaves for it.

- `pod report`: two more words end the host line, `zram_used_mb` and `zram_peak_mb`: the memory the zram devices hold now and at their peak since boot (`mem_used_total` and `mem_used_max` of `/sys/block/zram*/mm_stat`, summed, megabytes rounded down), a dash for each without a zram device. They count the whole host, not only the build group. `group_swap_used_mb` stays the logical size of what the group swapped out; the new words are what that costs in memory.
- The memory cap leaves half of the group's swap limit for zram, a fixed 2 to 1 guess. The host watcher (`tools/host-watch`) now writes both words in its summary line and raises one finding when the peak is above that half: `zram held <n> MB of memory at its peak since boot, more than the <half> MB the memory cap leaves for it …`. The guess itself is unchanged.

## 0.4.71

A build server that cannot be reached is named, and does not hold a worktree it never ran.

- A call whose sync fails because ssh got no answer now asks that server once and says `box: <name> is unreachable (ssh got no answer); nothing was started` (exit 255, as before). Until now only rsync's own lines and `box: sync failed (rsync exit 255)` were printed.
- `box --host <name>` towards a server that is unreachable no longer leaves the worktree placed there: the placement is put back as it was before the call. Until now the next call without `--host` went to the same unreachable server although another one was free.
- A worktree placed on a server that is unreachable stays placed (its box and caches may be there) and is told the way out: `box: this worktree is placed on <name>; hosts that have room: <list>. Run it there with: box --host <first> …`.

## 0.4.70

A new box says that its cache is shared.

- When a call makes a box, a second line on standard error follows the one about the account: `boxd-pod: box <box>: /cache is kept and shared by every box of this host (package caches, XDG_CACHE_HOME=/cache/xdg): a job finds there what earlier jobs put`. A browser that one job installed under the cache made a test in a later box stop skipping and hang; the skill said so, the box did not.

## 0.4.69

A build host that reboots comes back by itself.

- After a reboot every `pod` command could fail with `current system boot ID differs from cached boot ID; an unhandled reboot has occurred` and `boxd-pod: podman ps failed`. The build account has no runtime folder, so podman keeps its run state under the work area, on disk, and refuses to work after a reboot until two folders there are gone. The once-per-boot step of the build sshd (`boxd-pod clear boot`) now removes exactly those two folders before it clears the boxes.
- Under runit the build sshd computed the memory cap before the zram service had switched its swap on, so the half of that swap that counts as memory was not taken off and the cap came out too high (about 2 GB on a 16 GB host). It now waits up to 30 seconds for the zram swap when the `zramen` service is enabled, and says so when it never comes. Under systemd the unit is ordered after `zramswap.service`.

## 0.4.68

- A call made with `--wait` that had to wait now says when it goes on: `box: room on <host> after waiting <time>; starting`, on standard error, right before the command is handed to the host. Until now the caller saw `box: waiting for room, ...` and then nothing until the command's own output, and could not tell how long the wait had been. The time counts from the first wait; if the host refuses again (a lost race) and the call waits again, the line comes again before the next attempt. A call that never waited prints nothing new. Client only.

## 0.4.67

- `box pull <path>... --to <folder>`: the pulled paths land under that folder instead of the worktree, each keeping its relative form (`box pull out/report.txt --to /tmp/results` gives `/tmp/results/out/report.txt`). Before, results always landed inside the calling worktree and had to be moved out by hand. `--to` without a folder is refused (exit 2). Without `--to` nothing changes. No server change.

## 0.4.66

- New option `--alive <path>` for a detached run (`box --detach --alive <path> ...`): a file or folder of the worktree the run writes its progress to. Its newest change counts as output, so `quiet=` of `box log --state` and the silence line of `box runs` follow the job's own records. Before, a job that wrote only to its own files was reported as silent for hours while it worked. The path is relative, with no `..` part; a folder is read at most 4 levels down and links are never followed; a missing path changes nothing. The server keeps the path in `runs/<run>.alive` and removes it with the run. The silence line of `box runs` now names the option. With `--shards` every shard's run gets it.

## 0.4.65

- New word `box pull <path>... [--host <name>] [--pod <name>]`: copies paths of this worktree's box (its files under `/job/src` on the build server) back into the working folder and runs nothing in the box, so a stopped box, also a stopped virtual machine, stays stopped and needs no room on the host. Before, fetching results later meant `box --no-sync --pull <path> true`, which started a stopped machine for every read. A leading `/` or a `..` in a path is refused (exit 2); a path that is not in the box prints `box: nothing at <path> in the box, nothing pulled`. The hints after a detached run name the new form. Because `pull` is now a box word, a program of that name run in the box needs `--` before it. No server change.

## 0.4.64

- `box drop` and `box stop` wait as long as the server needs. Before, the client gave the removal 30 seconds: a box with a large folder on a busy host printed `removing <box> failed (exit 255); record kept` while the server went on removing, and a second try met that removal's lock.
- A refused `box drop` or `box stop` prints the server's own words: `box drop: <host>: removing <box> failed (exit 125): box <box> is being made or removed right now; not removed; record kept`. Before, only the exit code was shown. The server's text for a held lock now says `made or removed`, since a removal still going on holds the same lock.

## 0.4.63

- The host line of `pod report` ends with two new fields, `group_swap_used_mb` and `group_swap_max_mb`: the swap the build group uses and its limit (`memory.swap.current`, `memory.swap.max`; a dash when unreadable or unlimited). When the two are close the group has no swap left to give, and the next memory burst at the cap ends in a kill; until now nothing in the report showed that state.

## 0.4.62

- `box runs` says when a running run looks hung: a run that wrote nothing to its standard output or standard error for an hour or more gets one line on standard error, `box runs: <box> run <id> on <host> has written nothing for <time>; it may hang (box log --state shows quiet=, box stop --run ends it)`. The table on standard output is unchanged. A run hung for four hours unseen because only `box log --state` showed the silence.

## 0.4.61

- `--host <name>` written after the command, where `<name>` is one of your build servers, is now refused (exit 2) before anything runs. Before, the client only warned and went on: `box ls --host big` ran `ls --host big` as the command, and when the worktree's own server was full it made a new box on another server and moved the worktree there. The refusal prints the corrected call (`box --host big ls`) and names `box ps` and `box runs` as the listings. A value that is no build server (`vite --host 0.0.0.0`) keeps the warning, and `--` before the command hands the option to the command as before.

## 0.4.60

- A call waiting with `--wait` no longer stays behind idle machines. An idle machine (no run or call for `BOXD_VM_IDLE_MIN`, 300 seconds) gives its room to the next machine that asks, but the waiting line's own check (`pod queue`) still counted the memory such machines hold and answered no, so the call that removes them was never made: two waiting launches sat 15 minutes and more behind two machines whose runs had ended. `pod queue` now answers yes when only the measured memory refuses and an idle machine exists.
- A call that runs a command on a host whose 1 minute load is above its processor count is told so once on standard error: `boxd-pod: this host is busy: load <load> on <n> processors, <k> other boxes run commands; this command will be slow (wait, or use another build server)`. Admission stays by memory; the line only tells.

## 0.4.59

- The line of a box made again over its kept folder (0.4.58) ends with the way to keep what it names as new: `...; build those into the image with --image-file to keep them`. A Containerfile in the worktree, given with `--image-file`, is the place for setup that must come back after a stop, for a container box and a machine box alike.

## 0.4.58

- A box made again over its kept folder (after `box stop`, the idle time limit, an eviction, `--recreate` or an image rebuild) says so once on standard error: `boxd-pod: machine box <box>: made again from its image: /job and /cache were kept; everything else is new (the home folder outside /job, packages installed with the system's package tool)`, the same for a container box; a `--user` box, whose home is `/job/home`, is told only of the packages. A plugin in the home folder and libraries installed in a stopped machine were gone on its next call and nothing said why. A first call prints what it printed before.
- The help and the contract say that `quiet=` of `box log <run> --state` is the silence of the run's standard output and standard error; files the run writes do not count.

## 0.4.57

- `box log <run> --state` on a running run adds `age=<seconds since the run started>` and `quiet=<seconds since its log last grew>` after `exit=-`, both computed on the host: a silent run shows without a call into the box, and a clock difference between the host and the caller cannot mislead. An ended run's line is unchanged. `pod log` sends the two words after `exit` for a running run.
- A run's event record (`box log <run> --events`, `pod events`) ends with `machine_size=` and `machine_mb=`: the size a machine box's run began with, from the start record; a dash for a container box and for records written before this version. They never change `complete` or `why`.

## 0.4.56

- `box log <run> --follow` ends standard error with `box: run <run> exit <code> on <host>` once the run has ended (also with 129, when the run ended without a code), as a foreground call ends with `box: exit <code> on <host>` since 0.4.54: long work goes detached, and that is where a wrapper that loses the exit code needs it in its log. Not printed without `--follow`. Standard output is unchanged.

## 0.4.55

- Two machines whose sizes sum exactly to the cap of a host fit again. A running machine measures its size plus a few megabytes of the engine's own memory (measured: 12312 to 12326 MB for a 12288 MB machine), so the measured rule refused the second one by 38 MB (`12326 MB in use + 12288 MB asked > 24576 MB cap`). The measured rule now allows 64 MB for each running machine; the rule on the sum of the sizes is unchanged.

## 0.4.54

- A foreground `box` call ends standard error with `box: exit <code> on <host>` once its command was handed to a build server (also when that server refused): the code `box` exits with and the host it ran on, so a wrapper that loses the exit code still shows it in its log. Not printed with `--detach` or `--shards`, by the other subcommands, or by a call that ended before a host was chosen. Standard output is unchanged.

## 0.4.53

- A run's event record (`box log <run> --events`) has three more words. `guest_kills`: processes the kernel INSIDE a machine box killed for lack of memory during the run (counted from the guest's kernel log; a dash for a container box, whose `box_kills` says it). `job_disk_pct`: how full the file system behind `/job` was when the run ended. `disk_full`: `yes` from 99 percent. A run killed by its own machine's limits was invisible to the host before.

## 0.4.52

- A machine size that can never fit a host is refused for good: `boxd-pod: a machine of size xlarge (12288 MB) never fits this host: its cap is 11410 MB; use a smaller --size here or another host`, exit 125, from `pod run` and from `pod queue`. Before, the answer was `no room ... yet` (exit 75) and a call with `--wait` waited for ever.
- The client skips a host whose cap is below the asked size when another host fits, and a `--wait` ends with the server's line when every server asked says the size never fits.

## 0.4.51

- A new machine box says what its size gives on this host: `boxd-pod: machine box <box>: size large on this host is 4096 MB of memory and 4 processors (--size small, medium, large or xlarge at creation)`. The size `large` is each host's own default, so the same call got 8 GB on one host and 4 GB on another without a word.
- A shared image that the disk pressure pass removed and a call had to load again says so in one line: `boxd-pod: image <ref> was no longer in this host's store; loaded again from its archive`.

## 0.4.50

- The client's collector no longer removes a box while a run or a call is going in it. It sends `pod drop <box> idle` to a server from 0.4.50; the server keeps a busy box (exit 75) and the collector says `kept until it ends` and asks again at its next pass. Before, the removal was forced: on 2026-11-19 a box with a detached run was removed because a worktree had been deleted. `box drop` (an explicit order) still removes at once.
- A box named with `--pod` stays with the worktree that made it for as long as that worktree exists. Before, the last caller became the owner, so a look into the box from another worktree, followed by deleting that worktree, removed the box.
- A build from `--image-file` loads a `FROM localhost/<name>` base image from its archive when the store no longer has it (the disk pressure pass removes unused images). Before, the build failed with `unable to copy from source docker://localhost/...`.

## 0.4.49

- Fixes a fault of 0.4.48 that removed live files from the shared package caches (`/cache` of the boxes). The daily pass of 0.4.48 judged a file by its modification time, and package tools keep the upstream's old times on files they unpack, so files written an hour before were removed: the content of unpacked cargo sources (their markers stayed, so builds failed with `failed to find <crate> in path source`) and parts of the Maven, npm, pnpm and Go caches. If a host ran 0.4.48: remove the folders under `cache/pod/cargo/registry/src` in its work area once, so cargo unpacks them again.
- The daily pass no longer touches the package caches. They are cleaned only under disk pressure, as before 0.4.48, and now by the time a file was written on the host, so an unpacked package goes whole. The daily pass keeps the image archives of boxes that no longer exist and the unused images.

## 0.4.48

- The shared caches and unused images are cleaned by age, once a day, without waiting for the disk to fill. Until now they went only under disk pressure, and some never. What goes when it is older than `BOXD_KEEP_DAYS`: files of the shared package caches (`/cache` of the boxes), saved image archives of boxes that no longer exist, and images that no box uses. What stays: the host's own shared images (those with an archive in `BOXD_IMAGES_DIR`), the built image of a box whose folder exists, and any image that an existing box folder names, so a stopped box does not pull its image again.
- Each kind that removed something writes one line to the removal log, as box removals do.

## 0.4.47

- A detached run started in a box that already has a detached run going says so: `boxd-pod: run <id> is still going in this box; both use the same /job/src`. The run starts as before. Two runs in one box share its source folder, and nothing told the caller.
- The build of a box's own image (`--image-file`) is quiet. Until now every call printed the whole build output on standard error, also when nothing had changed. Now: nothing when the image is unchanged; one line `boxd-pod: built the box's image from <image file> (<n> s)` when it is new or changed; the build's output only when the build fails; and `boxd-pod: building the box's image, <n> s so far` every 20 seconds while a long build runs.

## 0.4.46

- In a machine box `/job` and `/cache` could hold only 4 GiB: the machine engine gives a mounted host folder that quota when none is named, and boxd named none. A run that wrote more ended with "No space left on device". The quota is now set: 64 GiB each by default, new settings `BOXD_VM_JOB_DISK` and `BOXD_VM_CACHE_DISK`. Container boxes were never limited.
- A machine made by an older server keeps its 4 GiB until it is made again. A call into such a machine says so once: `boxd-pod: machine box <box> was made with a 4 GiB limit on /job and /cache (an older server); --recreate gives it 64G and 64G (files stay)`.

## 0.4.45

- `boxd-setup` on btrfs puts the image archive folder (`BOXD_IMAGES_DIR`, default `/var/lib/boxd/images`) into a subvolume of its own, `@boxd-images`, mounted by a line in `/etc/fstab`. Until now it sat inside the system's file system, so every snapshot of the system kept an old copy of the archives (about 4 GB per image rebuild). A folder that exists is moved without copying data and with its sizes and times kept, so no image is loaded again; a rerun changes nothing; it is skipped while an image build runs. `boxd-reset` leaves the subvolume alone.

## 0.4.44

- A host whose work area shares its disk with the system no longer starts with cleanup levels meant for a disk of its own. `boxd-setup` now writes `BOXD_EVICT_AT` (the disk's fill plus 20 points, at most 70), `BOXD_EVICT_TO` (10 below) and `BOXD_KEEP_DAYS=3` into the settings file on such a disk, when none of them is set, and prints what that means in GB. On a laptop with one 954 GiB disk the defaults (70 and 60 percent, 14 days) had let build data grow to hundreds of GB before anything was removed.
- `pod report`: the host line gains `work_own` (the work area is a file system of its own: `yes`, `no`, or `folder` on a host without btrfs), `work_shared` (it sits on the same disk as the system) and the levels in force, `evict_at`, `evict_to`, `keep_days`.
- `tools/host-watch` warns when a work area is not a file system of its own (the system's snapshots then keep build data) and when a shared disk still has a cleanup level of 60 percent or more.

## 0.4.43

- A run ended with `box stop --run` always says so in its log: the line `boxd: ended by box stop --run` is written before the run is ended. In 0.4.42 it was missing whenever the run's own wrapper wrote the ending first, which on a real host was every time (exit 143 from a container box, 255 from a machine box).

## 0.4.42

- `box stop --run <run id>` ends one detached run and nothing else (server word `pod end <box> <run>`): the processes of that run inside the box, then its wrapper; the box, its files and its other runs stay. The log ends with `boxd: ended by box stop --run` and `EXIT 143`. Until now a detached run could only be waited out, because `box stop` and `box drop` refuse a box with a running command; that refusal now names the run: `…; end a detached run with: box stop --run <id>`.
- The event record of a detached run gains `siblings=<run ids>`: the other detached runs of the same box whose window overlaps, a dash for none.
- A detached run now carries its own call marker (`BOXD_CALL=run-<id>`), as foreground calls do.

## 0.4.41

- Calls that wait for room are served in turn. Until now `box --wait` asked again every 30 seconds and held no place, so a call that arrived late could be served before one that had waited for an hour. Now a waiting call holds a ticket on the server (`cache/queue`, new server word `pod queue`), and nobody takes room that an earlier waiter could take at its next ask. A waiter whose need does not fit anyway holds nobody back, and a call into a box that is already busy is never held back.
- The refusal tells a waiting call its place and what holds the room: `2 calls wait ahead of this one (since 01:16, 01:33); busy now: x (since 23:13)`.
- `pod status` and the host line of `pod report` gain `waiting=<number of waiting calls>`. New setting `BOXD_QUEUE_LIVE` (seconds a ticket lives without a new ask, default 120).
- The client sends the new words only to a server of this version or later; with an older server `--wait` works as before.

## 0.4.40

- The event record of a detached run (0.4.39) was never written on a real host: its folder was to be made at the top of the work area, which belongs to root, not to the build account. The records now go to `cache/events/<box>` in the work area, which the build account owns and no box sees. With 0.4.39 every record read `complete=no`, `why=no-start-record`, never a false "nothing happened".

## 0.4.39

- The event record of a detached run. A run started with `--detach` now leaves on the server, outside every folder the box can write, the host's counters at its start and at its end. `box log <run> --events` (server word `pod events <box> <run>`) prints what happened in between, one `key=value` per line: the window (`start`, `end`, `seconds`), memory stall time of all boxes and of the box itself, kills for memory split by whose limit called the killer (`kills`, `kills_by_cap`, `box_kills`, `box_limit_kills`), transmit timeouts and link changes of the host's network card, and the other boxes that were busy in the window (`others`).
- A record that does not cover the whole window never reads as "nothing happened": `complete=no` with the reason in `why` (`running`, `no-start-record`, `no-end-record`, `host-restarted`, `counter-unreadable`, `calls-log-short`), and `box log --events` exits 3.
- Limits, stated in the contract: a machine box has no memory group of its own, so its box words are dashes and only the figures of all boxes together apply; no name of a killed process, no times of network stalls, nothing about kills made inside a machine by its own kernel.
- The record is removed with its box.

## 0.4.38

- `pod report`: the host line gains four counters that only grow, so two reports say what happened in between: `pressure_some_ms` and `pressure_full_ms` (milliseconds in which memory stalled some, or all, processes of the boxes) and `net_tx_timeouts` and `net_link_changes` (transmit timeouts and link changes of the network card of the default route). A dash when a value cannot be read.
- `tools/host-watch`: every progress line shows `stall_ms` (the increase of `pressure_full_ms` since the previous sample), `tx_timeouts` and `link_changes`, and a finding is logged when the transmit timeouts rise: `<host>: the network card stalled while sending (transmit timeouts <new>, were <old>)`. It works unchanged against an older server.
- Agent guide: a sandbox that mounts its own `/proc` needs a machine box; a container box refuses it.

## 0.4.37

- **A box that runs an older copy of the shared image says so, once.** A box keeps the image it was made from; a
  rebuilt `localhost/` image reaches it with `--recreate`, or when the idle rule has removed the box and the next
  call makes it again. Nothing told the user which of the two a kept box had: a user could not tell whether a tool
  added to the image was missing from the image or only from the old box. A call into an existing box that was made
  from an older copy now prints one line on standard error,
  `boxd-pod: box <box> runs an older copy of localhost/<name> (the image was rebuilt since the box was made); --recreate gives it the new one`,
  once per box and per rebuild. A container box is judged by the image it was made from against the image the name
  has now; a machine box by the archive it was made from (recorded from this release on; an older machine says
  nothing). Never for an image built from the worktree's own file or pulled from a registry.

## 0.4.36

- **The files of the repository in the box keep their times between calls on the same commit.** With `--git` or
  `--commit` the client builds the box's small repository new at every call, and every file under `/job/src/.git`
  got the time of that call. A build script that watches `.git/HEAD` or `.git/index` (the usual way to embed a
  version) therefore ran again at every call on an unchanged worktree, and what depends on it was rebuilt. Everything
  under `.git` now carries the committer time of the commit that is sent, so a second call on the same commit changes
  nothing there; a new commit, or a tag added or removed with `--history`, changes what really differs. git in the box
  answers as before (`git status`, `git diff`). Found by a user whose Rust build recompiled one crate at every run.

## 0.4.35

- **An option before one of box's own words is refused instead of run.** The words of `box` (`drop`, `stop`, `ps`,
  `log`, `runs`, `hosts`, `forward`, `vnc`, `gc`, `image`, `setup`) must come first. With an option before the
  word, as in `box --host tower drop`, the word was taken as the command to run in the box: the box was made or
  started, `drop` was not found inside (exit 127) and nothing was dropped. A clean-up line of that form, with its
  output thrown away, left every box of a user to the idle rule for two days. Such a call now exits 2 with one line
  that names the right form (`box drop --host tower`), before anything is contacted. A program that really has such
  a name runs with `--` before it: `box --host tower -- drop`.

## 0.4.34

- **A call for a container box removes idle machines before it is refused for room.** A machine counts its full size
  while it exists. When a machine was asked for and there was no room, idle machines (no run or call, unused for
  `BOXD_VM_IDLE_MIN` seconds) already went, the longest unused first, their files kept. A call for a container box did
  not do that: on a host that held one busy machine and one whose run had ended, a small container box was refused
  (`no room for another busy box`). It now removes idle machines the same way, and none when all of them together
  would not make the call fit. `pod status` answers `box_room` by the same rule.
- When a machine without a run is still too young to count as idle, that refusal ends
  `, or stop a machine that has no run (box stop)`. Otherwise its text is unchanged.

## 0.4.33

- **A machine box made after an image rebuild gets the rebuilt image.** `images-build` builds the shared image into
  the store that container boxes use and writes its archive, but the machine engine has its own store, and the server
  loaded the archive into it only when the tag was missing there. So machine boxes kept the copy that was loaded first,
  for good: on a host a fresh machine still ran an image from days before, without tools the image had long had, while
  a fresh container box had them (a user's suite skipped 67 tests in a machine against 39 elsewhere). The server now
  records which archive (size and time) the machine store was loaded from, in `cache/loaded-vm-<checksum>`, and when
  a machine is created from a local image whose archive differs from the record, or there is no record, it loads the
  archive first. One lock keeps two creations from loading at once. A machine that exists keeps its image until
  `--recreate`. `pod report` shows the record as `vm_loaded=` on the image line.

## 0.4.32

- **`--history`: the repository in the box carries the full history and the tags.** With `--git --history` or
  `--commit <rev> --history` the box gets every commit reachable from that commit and exactly the tags that point into
  that history (annotated and lightweight), still detached, with no branches, no remote, no hooks and no reflog. The
  repository is built new at each call, so a tag deleted or moved in the source is gone or moved in the box at the next
  call. The history carries the authors' names and mail addresses of its commits. Without the option nothing changes:
  one commit, no tags. Asked for by a user whose hosted jobs check out the full history and whose tests read tags.
- **`box runs` takes `--host <name>`**: only the runs on that host are listed and followed; the other hosts are not
  asked. An unknown host and an unknown option each get one line and exit 2 (`box runs --follow --host <name>` used to
  print the whole help and return).
- The toolbox image recipe makes the folder of the TypeScript interface before it installs into it: the image build of
  0.4.26 to 0.4.31 failed at that step on a host (`canonicalizing the --dir argument`). The recipe was built for real
  under a throwaway name before this release.

## 0.4.31

- **The home of a `--user` machine box is writable.** In a machine made with `--vm --user` (0.4.28 to 0.4.30)
  `/job/home` belonged to root inside the machine: `touch: cannot touch '/job/home/x': Permission denied`, git could
  not write its settings file and npm not its cache. The home was made by root in the guest, and only what the host
  makes is presented as the account's. The server now makes it on the host before each call, and a home that is
  already wrong is handed over once, so existing machines heal at their next call without `--recreate`. Found by a
  user; the proof of 0.4.28 had tested the source folder and the caches, not the home.
- **`--wait` no longer gives up when the call builds its image.** A refusal for room was recognised by the server's
  line at the start of the call's error output. With `--image-file` the build's lines come first, so the client took
  exit 75 for the command's own and returned it: no waiting, no try on the next host, no move, no hint. The client now
  keeps the end of the error output and looks at its last line, which is where the server writes a refusal. A command
  that exits 75 by itself is still not taken for one. Found by a user who started several such calls side by side.
- The toolbox image recipe gains `bubblewrap` (a sandbox tool some test suites need); `toolbox-check` checks it. A host
  gets it at its next image build.

## 0.4.30

- **`--commit <rev>`: the box's source is exactly one commit, as a fresh clone and checkout gives it.** Tracked files
  of that commit only, with their modes and links, submodule folders empty, as a repository at that commit (as `--git`
  makes it: one commit, detached, nothing that names the user). Nothing from the working folder travels: no
  uncommitted edit, no untracked file, no build output, and leftovers of earlier calls in the box's source folder are
  removed. The client makes a temporary export with its own temporary index, so the working folder, the index and the
  branches are never touched, and removes it at the end, also after a failure. It prints
  `box: source is commit <hash> (<rev>), not the working folder`. Works with `--detach`, `--shards`, `--vm`, `--user`
  and `--image-file` (the file of the commit); not with `--git`, `--snapshot`, `--no-sync`, `--include` or
  `--clean`. A later call without it syncs the working folder again. `--git` copies the working folder, so a build
  passed in a box and failed in the repository's own automation on stray files that only a fresh clone shows.

## 0.4.29

- **`box --shards <n>`: several commands side by side from one worktree in one call.** It makes `<n>` boxes for the
  worktree (its box name with `-s1` to `-s<n>`), starts the command in each with `{shard}` and `{shards}` filled in
  (`box --shards 5 -- npx vitest --shard={shard}/{shards}`), waits for all, prints one line as each ends
  (`shard 2/5  <host>  <box>  run <id>  exit=0  118 s`), then the last 20 lines of the log of every run that failed
  (`--tail <n>` for another count or for all), stops the boxes (files and caches kept) and exits 0 only when every
  run ended with 0. Each box is admitted like any other; a start refused for room ends the call, leaves the earlier
  runs going and says how to follow them. `box runs --follow` takes `--tail <n>` too. Asked for by a user who started
  the five parts of a test suite by hand and wrote a waiting loop each time.
- **The box's folder remembers what kind of box it was.** After `box stop` or the idle removal of a box, a call that
  named no engine made a plain container running as root on the same folder, although the box had been a machine
  with an ordinary account (seen on a real host). The server now records engine, account, `--kvm` and a named image
  in the folder (`.kind`) and makes the box again as it was when the call names none of them; a call that names
  another engine, or `--user` or `--kvm` against the record, gets the usual refusal and needs `--recreate`. A box that
  stands gets its record at its next call; a folder left by an older server without one behaves as before.

## 0.4.28

- **A `--user` machine box gets its files and the shared caches through the mounts, not through a walk before each
  call.** 0.4.27 handed the account every file under `/job/src` before each call and left `/cache` to root, so
  cargo, pnpm, npm, Go and Maven could not write their caches as the account (`Permission denied`, seen on a real
  machine). A machine made with `--user` is now created with `uid=1000,gid=1000` on its `/job` and `/cache` mounts:
  inside, every file made on the host shows as the account's, also those a later sync writes, and on the host they
  stay the build account's. The account is the image's own one with that number when it has one, else `box`; the
  command runs with `HOME=/job/home`. A machine made by 0.4.27 with `--user` needs `--recreate` once.

## 0.4.27

- **`--user` works for machine boxes.** `box --vm --user --git ...` now gives all three at once: an ordinary account,
  the machine's container runtime and the worktree as a git repository, which is what a hosted runner gives. A machine
  made with `--user` keeps it (also through `--recreate`), as a container box does. Before each call the server makes
  the account `box` in the machine when it is missing (home `/job/home`, member of group `docker` when the image has
  it) and hands it every file under `/job/src` and `/job/home` that is not its own, so files written by a later sync
  are covered; the command then runs as that account. An image without `useradd` is refused with
  `boxd-pod: --user needs useradd in the machine's image`. `pod report` shows `user=yes` for such a machine and the
  creation line names the account. Asked for by a user whose tests fail as root for reasons that are not the code.

## 0.4.26

- **`box stop`: free a box's memory and keep its files.** Stops this worktree's box on its host; the folder with the
  build outputs stays, so the next call makes the box again on the same files and the build is warm. Same guards as
  `box drop` (your own box only, refused while a call or a run is going in it, a sleeping host is not woken). Prints
  `box stop: stopped <host> box <box>; its files are kept`. `box drop` removes the folder too and is for a worktree
  that is going away: a user who dropped after every run to free memory lost 22 GB of build output each time.
- **The machine engine's own line no longer reaches the caller of `pod stop`.** `ssh boxd-<host> pod stop <box>` on a
  machine box printed the engine's `✓ Removed pod-<box>`. Every removal of a machine now goes through one helper that
  is silent on success and says `boxd-pod: removing <name> failed: <engine output>` with a failing exit otherwise.
- **The toolbox image carries the JavaScript interface of TypeScript at a fixed path.** Version 6.0.3 in
  `/opt/typescript-api/node_modules/typescript` (with `lib/typescript.js`), for tools and tests that load the compiler
  as a library; version 7 on the path is the native compiler and no longer ships it. `toolbox-check` checks it. A host
  gets it at its next image build (`boxd-setup --images`).

## 0.4.25

- **A run in a machine box writes its output as it comes.** The machine engine's command runner held the output of a
  command without a terminal until the command ended, then wrote it at once: `box log` of a detached run in a machine
  box stayed empty (`bytes=0`) for the whole run, `--follow` printed nothing until the end, and a machine that died
  took the output with it. The detached run and the foreground call without a terminal now start with the engine's
  `--stream` option (measured: lines arrive at once, output and error stay apart, the exit code is kept). Needs
  microsandbox 0.7.15, the packaged version. Container boxes never had the problem. Reported by a user who watched a
  45 minute run with an empty log.
- **Each machine box records what it really needs in memory.** Seen from the host a machine always uses its whole size,
  because the system inside fills spare memory with file cache. A small loop inside the machine now keeps the highest
  `MemTotal - MemAvailable` in `jobs/<box>/.mem-peak`; `pod report` shows it as `mem_peak_mb` on the box line; when
  the box's folder goes, one line (time, box, size, megabytes of the size, peak) is appended to
  `cache/mem-peaks.log`. The peak belongs to the box: it is kept and only grows when the idle machine is made again;
  `--recreate` starts from nothing.
- **`box drop` and the collector say what a removed machine box needed**, with advice where it helps:
  `...freed; it needed 2900 MB of its 8192 MB at most (--size medium would have held it)`, or
  `(close to the limit: --size xlarge gives 12288 MB)` above 80 percent.
- **A machine made again without `--size` takes the smallest size that held its past need** with a quarter to spare
  (small, medium or the host's default, never above it) and says so:
  `boxd-pod: machine box <box>: size medium chosen from its past need of 2900 MB (give --size to choose yourself)`.
  Admission is unchanged: it counts sizes, now possibly a smaller one.

## 0.4.24

- **Container boxes are admitted, no longer only limited by the cap.** A call that would start work in a container box is
  refused with exit 75 when the memory already counted plus a reserve for the new work does not fit the cap:
  `boxd-pod: no room for another busy box (<counted> MB counted + <reserve> MB reserve > <limit> MB, <percent>% of the
  <cap> MB cap); wait for one to end`. Counted are the sizes of the running machines and the measured memory of every
  container box, where a box whose work started in the last `BOXD_VM_IDLE_MIN` seconds counts at least the reserve (it has
  not claimed its memory yet). New host setting `BOXD_BOX_RESERVE` (megabytes, default 4096; 0 turns the rule off). A call
  into a box that is already busy is never refused, nor are reads. Machine admission counts young busy container boxes the
  same way. `pod status` gains `box_room`, `box_fit_mb` and `box_reserve_mb`; the client judges a container call by
  them, tries the next host, waits with `--wait`. Before this, ten builds started at once all began and the kernel killed
  a process of some box past the cap, possibly another user's long run.
- **Machine boxes go to the smallest host that fits.** Among the hosts where the asked size fits, the client takes the one
  with the smallest memory cap (`group_mem_max_mb`), so small machines no longer fill the big host and leave no room for a
  big one. Logged as `fit` in `choices.log`. Container boxes still go to the host with the most free memory.
- **A box whose own host is full comes back on another host by itself.** When a placed worktree is refused for room and
  another host has room, the client moves it there as `--host` would and says so first:
  `box: <old> has no room; this worktree moves to <new> (its caches on <old> are kept until that host's time limit)`.
  Never when the old host still lists a box or a run of this worktree, cannot be asked, or when `BOXD_HOST` or `--host`
  named the host.

## 0.4.23

- **`--git`: the box gets a git repository at the worktree's real commit.** With it, `/job/src` in the box is a shallow
  repository whose `HEAD` is the commit the worktree is on (the same hash, that one commit, no history, detached, no
  branch names, no hooks, no remote, nothing that names the user), and `git status` there shows exactly what differs
  between the synced files and that commit. The repository stays on later calls until a call with `--git` refreshes it.
  `--snapshot` is unchanged (a repository with one new commit); the two together, or `--git` with `--no-sync`, are
  refused. A machine box now trusts `/job/src` for git inside the guest, where root is not the owner of the synced files.
  Asked for by a user whose tools record their own commit at the start of a run and whose tests need a repository.
- **A new box says which account its commands run as.** Once, on standard error, when a call creates the box:
  `boxd-pod: new container box <box>: commands run as root; an ordinary account needs --user at creation`, the same
  for a box made with `--user`, and for a machine box. Tests that fail only as root were taken for real failures.
- **`box drop` removes a box whose image runs its own services.** It refused a machine made from the toolbox image with
  "still has a command running in it", because the image's own `dockerd` and `containerd` were counted. It now asks the
  server whether a call or a detached run is going in the box (`busy=` of `pod report`) and refuses only then. A server
  too old to say keeps the old rule.
- **The "no room" refusal says what fits now.** After the lines per host it names the largest smaller size that fits and
  where (`fits now: --size large on laptop (11400 MB free; ...)`) and, unless the call already waits,
  `or wait for room: add --wait`. Computed from what the hosts already answered; exit code and the other lines unchanged.

## 0.4.22

- **A fourth machine size: `--size xlarge`, 8 processors and 12 GB.** For work that needs more than the 8 GB of `large` in
  one machine. Admission counts it as 12288 MB in every rule (the sum of the running machines' sizes, the room for one
  more, the removal of idle machines to make room, the refusal text with its numbers); a host whose cap cannot hold it
  refuses with the usual line (`0 MB in use + 12288 MB asked > 8192 MB cap`). The size is fixed and does not follow
  `BOXD_VM_LIMITS`. As with the other sizes, a box keeps the size it was made with and another one needs `--recreate`.
  The client sends a worktree that asks for it to a host that can fit 12288 MB when another registered host cannot
  (`vm_fit_mb` of `pod status`). Take it only when the work needs it: fewer machines fit beside it. Asked for by a user
  whose three reviewers ran one after another only for lack of memory.

## 0.4.21

- **GitHub makes the public release by itself.** A pushed tag `v<version>` runs the tests, builds the Void packages in a Void
  container and signs them, builds and checks the Debian packages, creates the release with all of them
  (`tools/release-github`) and proves in fresh Void and Debian containers that both kinds install from it. A tag with a
  suffix (`v0.4.21-citest1`) is a trial that makes a prerelease. The tests also run on every push. New tools:
  `tools/sign-repo` (the index and signing step, now shared with `tools/sign-and-publish`), `tools/release-version`,
  `tools/test-shell`, `tools/ci-build-void`, `tools/ci-build-deb`, `tools/ci-prove`.
- **Tests no longer depend on the machine.** The retention case measures what an empty folder weighs on the file system
  it runs on (0 MB on btrfs, 1 MB on ext4). The call log case uses any installed locale with a decimal comma. The process
  report test no longer starts `sleep` through a link with another name (on Ubuntu 26.04 that ends at once and the test
  waited for it without end) and fails at once when a helper process is gone. `tools/test-shell` names and stops
  whatever a test leaves behind. The checks that the compiled client files are fresh look for the compiler in `BOXD_TSC`,
  then on the path, and are skipped with a reason where there is none.
- The README has an Acknowledgements section for what boxd ships and what it is built on.
- No behaviour of `box`, `boxd-pod` or the dashboard changes in this release.

## 0.4.20

- **boxd is public, under the MIT license.** The source is at https://github.com/gsalucci/boxd. The packages state the
  license (`license="MIT"` with the license file in the Void packages, the Expat text in the Debian copyright file).
- **Every release on GitHub carries the built packages.** New tool `tools/release-github <version>` creates the release
  `v<version>` with the change log section as its notes and attaches the signed Void packages with their index, the Debian
  packages and a `SHA256SUMS` file, then downloads everything again and compares. A Void host installs straight from it:
  `repository=https://github.com/gsalucci/boxd/releases/latest/download` in `/etc/xbps.d/boxd.conf`. A Debian host
  downloads the `.deb` files. `tools/release-deb` keeps its built packages in `BOXD_DEB_KEEP` when that names a folder.
- **The release tools have no default registry.** `tools/sign-and-publish` needs `BOXD_REGISTRY`; `tools/publish-deb` and
  `tools/release-deb` need `GITEA_URL` and `GITEA_OWNER`. Unset, each prints one line that names the variable and exits 2.
- **Documents for a first reader.** New README; the settings table is now `docs/settings.md`, the development notes
  `docs/development.md`. Examples in documents, tests and comments use neutral host names and the documentation address
  range 192.0.2.0/24.
- `tools/host-watch` keeps its state in `~/.local/state/boxd/watch` unless `HOST_WATCH_DIR` says otherwise. The dashboard
  stack runs in UTC. Node type definitions for the compile come from `package.json` (`pnpm install`).
- No behaviour of `box`, `boxd-pod` or the dashboard changes in this release.

## 0.4.19

- **A removal says how much disk it freed.** The server measures a box's folder before it removes it and answers
  `evicted <box> (<reason>), <n> MB freed`; `box drop` and the collector (`box gc`) print `..., <n> MB freed` after `and its
  files`. Measured in the build account's user namespace, where files made by other users inside a box are readable. Limits:
  the image built from a box's own Containerfile, removed in the same step, is not counted; a box without a folder, a failed
  measurement or a server older than this release leave the line as before. `evictions.log` keeps its three fields. Asked for
  by a user who wants cleanup reports to quote a measured number.
- **`box log <run> --state` says when an ended run ended and how long it ran.** The line gains `ended=<time>` (the last write
  of the run's log, in UTC as `2026-11-16T17:48:47Z`) and `seconds=<n>` (from the creation of the log at the run's start to that
  last write). The server sends both as new words at the end of the `pod log` header of an ended run; readers that take the
  words by key are not disturbed. `seconds` is absent on a file system that reports no creation time; a running run and an
  older server print the line as before. Asked for by a user who computed wall minutes from the log.

## 0.4.18

- **`box drop` removes this worktree's box at once.** Run from inside a worktree you are about to delete, it removes the box and
  its files on the build server and the record on this machine, without the collector's two passes 15 minutes apart. It refuses
  while a command still runs in the box (no force), never wakes a sleeping server (the collector removes the box when it wakes),
  and with `--pod` removes only a box this machine recorded for this worktree or for a worktree that is gone. A box the server
  already removed for idleness is cleaned too (its folder and record). Each removal is a line in `gc.log` ending in `asked`.
  Client only, the server is unchanged. Asked for by a user whose rule is to clean up before reporting done.

## 0.4.17

- **`box log <run> --state` says in one line whether a detached run still runs.** It prints `<run>`, `state=running|ended` and
  `exit=<code>` (a dash while running, or when the run ended without a code because its box or host went down), tab separated,
  and no log text; it exits 0. One `pod log` call, the box is not started. Asked for by a user who read the log tail for `EXIT`.
  Limit: it does not say when the run ended.
- The host watcher (`tools/host-watch`) no longer reports the record of a box on a sleeping host as left behind: the collector
  wakes no host, the record waits for it.

## 0.4.16

- **A machine's process limit is raised from 4096 to 32768.** The guest kernel microsandbox boots (6.12.117) is built small and
  logs `pid_max: default: 4096 minimum: 301`: all processes and threads of a machine share 4096 numbers, whatever `threads-max`
  says. Measured on the build host on 2026-11-16: a loop of 4300 background processes died with `sh: 0: Cannot fork`, and a
  user's detached runs (three browsers and docker containers inside 4 GB machines) lost containers three times in one night with
  `OCI runtime exec failed: ... error executing setns process`, with memory to spare and no kernel kill line, which is what a failed
  fork looks like. Creating a machine, and every later start of a stopped one (the setting does not survive a stop), now writes
  32768 to `/proc/sys/kernel/pid_max` in the guest call that already prepares it, before the user's command; a call into a running
  machine and container boxes are not touched, and a guest that refuses the write keeps its limit without any message. Limit:
  32768 is this guest kernel's ceiling (4194304 is refused); the real fix is a guest kernel not built small, which is microsandbox's.

## 0.4.15

- **A removed idle machine is said in one line.** The first removal on a real host (laptop: a machine idle for 315 seconds
  gave its slot to a new one, as designed) put the engine's own `✓ Removed pod-...` into the caller's output. The caller now
  reads `boxd-pod: the idle machine of box <box> was removed to make room for this one` on standard error.
- `tools/bump-version <new>` moves every place that carries the release version and compiles the client.

## 0.4.14

- **`box log <run> --tail <n>` prints only the last lines.** `box log <run> --follow` started near or after the end of a run
  printed the whole log (megabytes) when the reader wanted the last lines and the exit code, and piping through `tail` hid
  the exit code. `--tail <n>` (a whole number from 0 to 100000) holds the output back until the first catch-up, keeps only the
  last `<n>` lines, prints them, and with `--follow` goes on with everything that comes after; `--tail 0 --follow` prints
  only what comes after. The exit code rules are unchanged.
- **`box gc --dry-run` says when a box will go.** For a box whose worktree is gone and was seen before, the message now says
  how long ago the worktree was first seen missing and in how many minutes a pass removes the box (`is missing since 6 minutes;
  a pass in 9 minutes or later removes it`), from the collector's own clock. Only the words changed; a dry run still records nothing.

## 0.4.13

- **The guest kernel's kill lines also come from a guest without `dmesg`.** The first run on a real host after 0.4.12 (a
  small machine from the plain Void image on the tower) showed the lines never came: that image has no `dmesg`, and the run
  was then left unwrapped. The kernel's own device `/dev/kmsg` is now read in that case, without blocking; seen working in
  that machine. A guest where neither can be read still runs as before and adds nothing.

## 0.4.12

- **`pod status` says the largest machine that fits.** `vm_room` and `vm_why` are judged for the default size (8192 MB), so a
  user asking for `--size medium` (4096 MB) was told "no room" on a host that would have admitted it. A new last word,
  `vm_fit_mb`, is the largest size `pod run` admits now (the smaller of the cap minus the measured use and the commit share
  minus the running machines minus the container boxes' use; `0` at the count ceiling; a dash when memory cannot be measured
  or on a host without machines). One computation now feeds `pod run`'s refusal, `vm_room`, `vm_why` and `vm_fit_mb`; the
  refusal text and exit code are unchanged.
- **What the guest's kernel killed is written into the detached run's log.** On 2026-11-15 and 2026-11-16 a docker container
  inside a 4 GB machine died under a detached run, the host killed nothing, and the guest's kernel log went with the machine.
  The log of a detached run in a machine now gets the guest's `Killed process` lines that appeared during the run, each as
  `[boxd] guest kernel: ...`, before the `EXIT` line. Nothing is added when there are none; the exit code is unchanged.
- **Idle machines give their room back.** An idle machine held its whole size until the reaper's 30 minutes, also on a full
  host with callers waiting. When a new machine has no room,
  `pod run` now removes idle machines first, the longest unused first and no more than needed: unused for
  `BOXD_VM_IDLE_MIN` seconds (300), with no run or call in them. A machine with a run in flight is never touched; none is
  removed when that would not make the room. `pod status` counts the room idle machines would give, and each removal is an
  `evicted` line in `pod report`.
- **Room is judged for the size asked.** The client refused a `--size small` or `--size medium` request by the server's
  answer for the default size; it now reads `vm_fit_mb` and says the numbers when it refuses (`3000 MB fit, 4096 MB asked`).
- **`box runs --pod <pattern>`**, with and without `--follow`: only the runs of boxes whose name matches (`*` and `?`,
  repeatable); the exit code of `--follow` then reflects only them.

## 0.4.11

From the second round of feedback of the tool's users.

- **`pod status` says why no machine fits.** `vm_room=no` gave no reason: a user with four machines on a group at 16.5 of
  24.6 GB could not tell when a slot would open. A last word `vm_why` is appended: empty when a machine fits, otherwise the
  sentence `pod run` refuses with (sizes of the running machines, memory used by container boxes, the size asked, the cap).
  `box hosts` shows it, and the client's "no room" lines and `--wait` use it in place of their own shorter words.
- **`box --version`** prints the client's version; `tools/release` refuses a release whose client is not at that version.
- **`box runs --follow`.** Waits for the detached runs that are running now, on every awake host, prints one line for each as
  it ends (host, box, run id, exit code) and exits 0 when all ended with 0, otherwise 1. It replaces polling `box log` per run.

## 0.4.10

From feedback of the tool's users.

- **`pod status` and `pod report` print the release version.** `VERSION` in `server/boxd-pod` was a hard-coded `0.4.0`, so a
  0.4.9 install answered `version=0.4.0` and a user took a fix for not installed. It is now `0.4.10`, equal to `version=` of
  `srcpkgs/boxd/template`. `tests/contract-pod-test.sh` fails when the two differ, and `tools/release` refuses a release whose
  `server/boxd-pod` is not at the version being released.
- **`pod status` shows the host's memory.** `mem_free_mb` is boxd's accounting (the group cap minus what boxes use, never below 0)
  and read 0 while the host had 9.5 GB available. It stays as it is. Three words are appended after `images`, so readers by
  position and by key keep working: `mem_avail_mb`, `group_mem_used_mb`, `group_mem_max_mb`, with the meaning and the code of the
  `host` line of `pod report`. The contract now says plainly what `mem_free_mb` is and is not.
- **`pod help`.** `ssh <host> pod help` lists the commands the server accepts, one line each; read only, also for keys that may
  only read. The `unknown command` error is unchanged: the client and the dashboard match its text to detect old servers.
- **`box` ends quietly when its output pipe is closed** (exit 0, no output), as in `box hosts | head -1`; it used to crash with
  `EPIPE`.
- **A warning for a box option after the command.** `--pull`, `--include`, `--env`, `--detach`, `--host`, `--pod`, `--no-sync` or
  `--wait` written after the command without `--` is handed to the command; `box` now says so once and goes on.
- **`--pull` of a path that is not in the box** prints `box: nothing at <path> in the box, nothing pulled` in place of rsync's words.
- **`box runs`.** The detached runs still running on the awake hosts, for this machine's boxes: host, box, run id, age, worktree
  and last output line. It never wakes a sleeping host.
- **`--wait`.** When no host has room the call asks again every 30 seconds in place of exit 75 at once. It holds nothing and gives
  no order among waiting callers; a refusal that waiting cannot fix still exits at once; a wait whose starter is gone ends (129).
- **`--detach` tells where results live.** `--pull` does nothing with it (now a warning); results must be under `/job/src`, files
  outside `/job` go with the idle box, and the printed command fetches them later (`box --no-sync --pull <path> true`).
- **Skill text:** the clock in a box is coordinated universal time, a synced tree has no git data without `--snapshot`, how to see
  out-of-memory kills in a machine box, `box runs`, `--wait`, `box log` keeps the full output.
- **`tools/host-watch`** (for the owner of the hosts): a read-only watcher of both hosts that reports machines over the cap, kernel
  kills, cleanup that did not happen and placements past a host with room.

## 0.4.9

From the machine box killed on the tower on 2026-11-15 (see 0.4.8): the rule of 0.4.7 and 0.4.8 counted only machines, so
machines could reserve 100 % of the cap while a container box (12 GB limit by default) grew on top, and the build running at
the kill was in a container box. When the cap was hit the kernel picked its victim by size, a machine (one large process),
not the container process that grew. The design: machines hold reservations, container boxes are best effort.

- **Container memory counts in the commitment.** A machine is admitted when the sizes of the running machines + the memory the
  running container boxes use now + the asked size fit `BOXD_VM_COMMIT` percent of the cap. The container figure is measured
  as the cap check measures (anonymous, shared and swapped memory, no file cache) in the cgroup of each box's init process. The
  refusal names the three numbers: `... (4096 MB of running machines + 4096 MB used by container boxes + 2048 MB asked >
  8192 MB, 100% of the 8192 MB cap) ...` (the container term is left out when it is 0). A running container whose memory
  cannot be read counts as its `--memory` limit; with no limit to assume, the call is refused (`the running container boxes
  cannot be measured now`). `pod status` (`vm_room`) follows, as the one rule is `vm_refusal`.
- **The grower dies, not a machine.** New container boxes are made with `--oom-score-adj 1000`: the kernel adds that share
  (a thousandth) of the cgroup's limit to the badness of every process, so when the build cgroup is full a container process
  ends before any machine. Boxes made before 0.4.9 keep their old score until recreated (marked `shortcut:` in `server/boxd-pod`).
- **A killed container run says so.** A command in a container box that ends with 137 while the cgroup's `oom_kill` count rose
  gets `boxd: the command in box <box> was killed (exit 137): the host's out-of-memory killer ended a process of the boxes
  meanwhile (kernel log: dmesg)` on stderr, or in the run log before `EXIT 137` (the same mechanism as 0.4.8's machine line).
- Judged and not built: refusing container boxes by load or memory (rejected in 0.4.8: a container has no size to check and
  refusing would stop the work the box is for), and a score for boxes made earlier (needs a write into processes owned by the
  container's user namespace on every call; not small).

## 0.4.8

0.4.7 was committed but never published; this release carries it too. From a machine box killed on the tower on 2026-11-15
at 13:38 (reported from use): the kernel's out-of-memory killer, host-wide, ended the largest
machine (8 GB) with three detached runs in it. Eight machines were running (36 GB of sizes on the 28 GB cap) plus a CUDA
build, and the cap did not protect the host: its swap is zram, kept in RAM.

- **Swapped-out memory counts as in use.** Admission and `mem_free_mb` (and the dashboard's `group_mem_used_mb`) read the
  build cgroup's `anon` plus `shmem`, which leave RAM when swapped: the tower's group read 23713 MB with 7.7 GB more in swap
  and kept admitting machines. They now add `memory.swap.current`. `mem_free_mb` is never below 0.
- **`BOXD_VM_COMMIT` defaults to 100** (was 150 in 0.4.7): the sizes of the running machines never exceed the cap. At 150 the
  eight machines of the incident (36864 MB on 28672) would still have been admitted.
- **The memory cap leaves room for swap kept in RAM.** When swap is on zram, half of what the group may swap there (up to
  the zram size) is taken off the default `BOXD_MEM_MAX`; a set cap that, with that share, is over 90 % of the host's memory
  logs a warning in the `boxd-sshd` log. Takes effect when `boxd-sshd` restarts.
- **A machine that ends under a command says so.** The run log, before its `EXIT` line (stderr for a foreground call):
  `boxd: the virtual machine of box <box> ended under this run`, with `: the host's out-of-memory killer ended a process of
  the boxes meanwhile (kernel log: dmesg)` when the build cgroup's `oom_kill` count rose during the run. Before, the log said
  only `exec session ended without exit event`.
- `pod ps` (`box ps`) on a stopped machine box: `virtual machine box <box> is stopped; the next command in it starts it again,
  when the host has room` (was `box <box> is not running`, read as the container box).
- **A new worktree goes to the build server with the most free memory** (`mem_free_mb`; ties keep `box hosts` order; a
  sleeping server counts as empty). It went to the first server in order with room, which filled the tower while laptop
  stayed idle unless a session named it. `choices.log` names such a choice `spread`. Worktrees already placed stay.
- Judged and not built: a limit by load (load lagged and was a symptom: processes waiting for memory; memory is what kills
  boxes), and refusing to end a box with live runs (boxd did not end it, the kernel did).

## 0.4.7

- **Machines are also admitted by their sizes, not only by measured memory.** Reported from use: twelve 4 GB machines were
  admitted on the tower's 28 GB cap, because a young machine has not claimed its memory yet, and free memory fell to 2 GB once the builds
  grew. The sizes of the running machines plus the new one must now fit `BOXD_VM_COMMIT` percent of the cap (default 150: ten 4 GB
  machines on 28 GB; 100 means the sizes never exceed the cap). Refusal: `no room for another virtual machine (<sizes> MB of running
  machines + <asked> MB asked > <limit> MB, 150% of the <cap> MB cap)`. Machines already running are never stopped by the rule.
- **The build account's sshd accepts more connections that have not logged in yet** (`MaxStartups=100:30:200`, was sshd's default of 10).
  Four sessions following their runs at once were dropped (`drop connection #10 ... MaxStartups` in the log, "Connection reset by peer"
  on the client). Takes effect when the `boxd-sshd` service restarts.

## 0.4.6

- **`BOXD_MAVEN_MIRROR`: a host setting that points every box's Maven at a caching repository on the local network.** Asked by a user
  after Maven Central refused the network's address: a repository manager on the homeserver now serves Java packages. The server
  writes the settings file into the shared cache and adds `-s /cache/maven-settings.xml` to `MAVEN_ARGS`. Unset by default; a machine box
  also needs the address in `BOXD_VM_NET_ALLOW`. With the repository's server off, Java builds that need a new file fail with a clear
  network error; files already in `/cache/m2` still serve.

## 0.4.5

- **The shared package cache covers Maven and Gradle.** Every box already had `/cache` (one folder per host for cargo, go, npm, pnpm and
  everything under `XDG_CACHE_HOME`); new boxes now also get `MAVEN_ARGS=-Dmaven.repo.local=/cache/m2` and `GRADLE_USER_HOME=/cache/gradle`.
  Reported from use: dozens of Java builds in fresh machines, each downloading its whole dependency set, and Maven Central
  answered the network's one public address with 429 for a day. A box made before this release gets the settings when it is made
  again (the reaper removes idle boxes after 30 minutes). Builds in nested containers must mount `/cache` themselves (skill).
- Under disk pressure, files of the shared package caches not written for `BOXD_KEEP_DAYS` are removed.
- Judged and not built: a caching proxy per package source on each host (a service per source to run and keep; the shared folder gives
  most of it) and a report of which sources refuse the address (not boxd's to probe).

## 0.4.4

- **A foreground call keeps the host awake by itself.** Until now only its ssh connection did, and a connection from an address of
  `BOXD_IDLE_IGNORE` does not count: a quiet foreground call from such an address (the package pipeline's runner shares the dashboard's
  address) could have had the host sleep under it. The call now holds the keep-awake lock for as long as it runs, like a detached run
  and a forward. Consequence: `boxd-reset` refuses while a foreground call runs, as it does for a detached run.

## 0.4.3

- **`boxd-setup --add-key <file> [--from <addresses>]` and `--remove-key <file>`: further keys with full run rights**, for another client
  machine (asked for a package pipeline whose runner calls `box` from the homeserver). Listed in `/etc/boxd/run_keys`, kept across reruns and
  across a new `--key`, each removable on its own; `--from` limits a key to source addresses (sshd's `from="..."`). The first key is
  never removed this way. Server command set unchanged (`version=0.4.0`).

## 0.4.2

- Defect of 0.4.0 and 0.4.1: `pod report` and `pod log` wrote a "No such file or directory" line to standard error for every ended run
  (seen in `box log` and in the dashboard's polls; the answers themselves were right). The contract test now reads standard error too.
- Acceptance on two hosts: the second host's own build account and work area (`BOXD_TEST_USER2`, `BOXD_TEST_WORK2`), a machine ceiling the
  scenarios set and take back themselves, and the sleep scenarios are skipped with the reason while someone is logged in on the host.

## 0.4.1

The server's command set is unchanged except for the new `evicted` lines of `pod report`, so `pod status` keeps reporting `version=0.4.0`.

- **Retention covers images.** The image built from a box's Containerfile goes with the box's folder. When disk pressure starts, the images
  no box uses go before the first folder does (both engines), with the dangling layers. They come back by themselves, except an image
  sent with `box image push`, which must be pushed again. Not by age: images were 6 GB of 953 on the tower.
- **The dashboard shows what retention removed**: `pod report` lists the removals of the last day and the dashboard raises one alert per host
  with what went and why (nothing to do; so that a missing folder is no surprise).
- Acceptance 44 counts the relay itself (it read 3 for one relay on a real host).
- The dashboard is reachable at `https://boxd.example.com` behind your reverse proxy, limited to your own network.

## 0.4.0

The server's command set changes (`pod drop`, `pod forward`, `--delete-excluded` in the sync), so `pod status` and `box hosts` report `version=0.4.0`.
The client works against a 0.3.x server except for `box forward`, `--clean` and the removal of box folders.

- **Retention: boxd keeps the build host clean by itself** (owner decision 2026-11-14: nobody cleans by hand). Measured on the tower that day:
  143 box folders in 36 hours, 136 GB, and nothing removed a folder short of the wipe of the whole work area at 85 percent. Now the reaper
  removes whole box folders: unused for 14 days (`BOXD_KEEP_DAYS`), or least recently used first, one per minute, while the work area is
  70 percent full until it is under 60 (`BOXD_EVICT_AT`, `BOXD_EVICT_TO`); the client's collector removes the folder of a worktree that
  is gone with the new verb `pod drop <box>` (before: it only stopped the box, and forgot a box the reaper had already removed).
  Never a folder in use (a run, a sync, a pull, a box being made), never single files inside a box. Every removal is a line in
  `cache/evictions.log`, and the next call of that box says once that its folder was removed and why.
  **Behaviour change for callers: `/job` is not an archive. Pull what must last.**
- A sync or pull now holds its box folder busy and renews its stamp.
- From a user's feedback after a day of use (about 40 model-driven runs):
  - `--include <path>` sends a named file or folder although git ignores it. Their run journal was a `*.log` file, never synced, so a run
    continued in a fresh box started from nothing.
  - `--clean` makes the box's source folder exactly the worktree: ignored files of earlier runs are deleted first (the history of
    `--snapshot` is kept). Results of an earlier run had sat in the folder of the next measurement. Needs server 0.4.0 (an older one
    refuses the sync: nothing starts).
  - **Defect: `box log --follow` waited for ever on a run whose host lost power or whose box was killed**: the run's record stayed, so it
    read as running. The server now checks that the recorded process group is alive; the client says the run ended without an exit
    code and exits 129 (before: 1 for a run without an `EXIT` line).
  - Help: `--pull` transfers only changed files; a `--pod` box belongs to the worktree that called it last.
  - Judged and not built: a volume that outlives the box (`/job` already does; see retention), copying results out when a detached run
    ends and redacting credentials in pulled files (the caller's job), `--wait-room` (exit 75 is the contract), a user for machine boxes
    (deferred: larger), `pod top` (`pod report` has the memory per box), the workstation as a build host (it is never loaded).
- **`box forward` and `box vnc`: reach a port inside a running container box.** A box can run a VM desktop (QEMU in a `--kvm` box,
  x11vnc on 127.0.0.1:5900, noVNC on 6080) that only listens inside the box. New server verb `pod forward <box> <port>` relays the ssh
  channel to `127.0.0.1:<port>` in the box's network namespace with the host's socat (`podman unshare nsenter --net=/proc/<pid>/ns/net socat`,
  so no image needs socat); the build sshd still has `AllowTcpForwarding no`. Port checked 1 to 65535 on the server; never creates or starts a
  box (missing or stopped: 125; a vm box: 125 `forward is for container boxes`). Each channel holds the box busy like a foreground call (shared
  lock on `.running`, `boxd-keepawake`) and ends with the channel; one call-log line per channel, command `forward <port>`.
  The forwarder ends when the process that started it is gone (exit 129), like a foreground call: nothing of boxd stays running on the workstation by itself.
  Client: `box forward [--host] [--pod] <local-port> <box-port>` listens on 127.0.0.1 only, one ssh per connection; `box vnc` forwards 5900 and
  runs `xdg-open vnc://127.0.0.1:<port>`. `socat` is a new dependency of `boxd-server` (void and deb). Command set 0.4.0; the client says so against an older server.

- **The sync no longer prints a line that reads like a failure when it succeeded.** Defect report from a user who lost money:
  `cannot delete non-empty directory: <folder>` is rsync's remark (exit 0) for a folder deleted in the worktree that still holds
  ignored files on the server (build output, caches; they stay on purpose). The run started, an agent read the line as "not
  started" and relaunched it four times into the same box. The client now writes
  `box: sync complete; 1 folder deleted here stays on the server because it holds files git ignores: <folder>`.
  A sync that really fails says `box: sync failed (rsync exit <code>); nothing was started` and exits with that code.
  The rule for callers: exit 0 and a `run <id>` line mean started; anything else means not started.

## 0.3.1

The server's command set is unchanged, so `pod status` and `box hosts` keep reporting `version=0.3.0`; the package version says which build runs.

- **Behaviour change: a foreground call now ends with the process that started it. Work that must outlive its starter needs `--detach`.**
  Stranded boxes, reproduced on a real host: `box -- sh -c 'sleep 100000'` without a terminal, then the client and its ssh killed: the sleep kept
  running, `podman exec -i` stayed on the host holding the box's `.running` lock, and the reaper never took the box. Server: without a terminal the dispatcher runs the engine in the
  background with a marker (`BOXD_CALL=<marker>`) in the call's environment and watches its parent (sshd's session process); when that is gone,
  or on a hangup, termination, interrupt or broken pipe, a second exec in the box (the same account, both engines) sends TERM then KILL to every process
  carrying the marker, the host-side engine process ends, the lock is released (exit 129, call log reason `session gone`). Detached runs and calls on a terminal are
  untouched. Client: a non-terminal foreground call notices that its parent process id changed, prints
  `box: the process that started this call is gone; ending the call (use --detach for work that must outlive its starter)`, ends its ssh and exits 129;
  `BOXD_KEEP_ORPHAN=1` turns that off. Limits: a command that clears its environment (`env -i`) is not found. Tests: contract cases in
  `tests/contract-pod-test.sh` (fake engines, fifos), `tests/box-client.test.mts`, acceptance scenario 43.
- The collector, inside the client (no service, timer or daemon): `box gc [--dry-run]` and a quiet pass after an ordinary call at most every 15 minutes
  (`BOXD_GC=0` turns it off). Every call records its box, host and worktree under `~/.local/state/boxd/boxes/`; a box whose worktree is gone (or is no longer a
  git worktree top folder) is stopped, also with a run going, once two passes at least 15 minutes apart found it missing (`~/.local/state/boxd/gc.log`); a sleeping
  host is never woken, a host that is down is skipped; boxes no record names are listed as "unknown owner" and never touched; commands running over 6 hours are reported, never ended.
- `box log <run> [--pod <name>] [--host <name>] [--follow]` reads a detached run's log with `pod log`: a stopped box is no longer recreated empty by a late
  `box -- cat /job/runs/<run>.log`. `box --detach` now prints this command.
- Fixed: `pod status` and `pod report` counted active file cache as used (an idle host right after a big file copy reported `mem_free_mb=133`). Free memory is now the
  cgroup's limit minus `anon` plus `shmem` (the figure the admission already used); `group_mem_used_mb` follows. Cases changed: the free-memory case of `pod status` and the
  `group_mem_used_mb` figure of the `pod report` case.
- Fixed: `pod list` (and `pod status`, `pod report`) hid a failed engine listing: `box_rows` ran in a pipeline, so a failing `podman ps` or `msb ls` gave the other engine's boxes alone
  (a running machine missing from the list) with exit 0. A failed listing is now exit 125 with one reason line. Four contract cases.

## 0.3.0

- `box --kvm`: a container box made with it gets the host's `/dev/kvm` (`--device /dev/kvm --label boxd.kvm=1`), for QEMU on KVM
  inside a box; opt-in per box and sticky like `--user`, refused with `--vm`, when the build account may not open the device, and when the device has no access rule for it.
  `boxd-setup` installs acl-progs (Void) or acl (Debian) and gives the build account an access rule on `/dev/kvm` (`setfacl`, kept by
  `/etc/udev/rules.d/70-boxd-kvm.rules`): rootless `runc` drops the `kvm` group inside a box, the user id stays; the device stays 0660.
  Tests: ten `pod` cases and one `client` case in `contract/cases.json`, acceptance scenario 42.
- The dashboard as a docker stack for the homeserver (`dashboard/stack/`), in place of the system package that was planned: `Containerfile` (node 26.13.1 on alpine,
  the ssh client, user 10001, a health check, the service as the only process), `compose.yaml` (network `proxy` only, no published port, read-only root file system,
  all capabilities dropped, memory and process limits), `dashboard.json.example`, `make-bundle` (a reproducible tar.gz of exactly the files the stack needs) and
  `INSTALL.md` (every step, host side included). New dashboard setting `listenAnywhere`: without it a non-loopback `listen` address stays refused. Tests:
  `tests/dashboard-stack-test.sh` (builds and runs the stack, needs docker) and `tests/dashboard-bundle.test.mts`.
- Debian packages proven on a real systemd (`tests/deb-systemd-test.sh`, run inside a boxd virtual machine box; see `docs/packaging-debian.md`,
  "Proven on systemd"). Three defects found and fixed, none changes the Void behaviour: `sshd-run` looked for sshd only in `/usr/bin` (Debian has
  it in `/usr/sbin`, so `boxd-sshd.service` could never start); `boxd-sshd.service` could not start again after a plain stop while boxes were still running
  (`Device or resource busy`): it now has `DelegateSubgroup=sshd`, and `sshd-run` accepts the child cgroup as its own; every podman call of the build
  account failed on Debian with `permission denied` in `/run/user/<uid>`: `work-setup` now enables lingering for the account on systemd hosts
  (`postrm` removes it on purge). `sshd-run` also no longer prints a raw shell error on a kernel without swap support (the swap cap is skipped, said plainly).
- The dashboard page (`dashboard/web/`: `index.html`, `boxd.css`, fonts, and plain JavaScript modules the browser loads directly): the designed interface
  fed by `/api/fleet.json` (asked again every 15 seconds, drawn again only when it changed, focus, scroll, sorting and filters kept). Read only: no
  button changes a host, and where the prototype had one the page shows the command to run as copyable text. The box page reads `/api/ps` and `/api/log`.
  The service now also serves these files (GET and HEAD, a fixed list made at start, anything else 404) under a content security policy that
  allows only the page's own origin. `tests/dashboard-web.test.mts` renders every view from the fixture in node.
- The dashboard service (`dashboard/boxd-dashboard.mjs`, source `.mts`, node built-in modules only): polls each build host over ssh every
  minute (`pod report`, `pod calls`; a server on 0.2.0 is read with `pod status` and `pod list`), keeps seven days of calls, load samples
  and events in plain files under its state folder, and serves `GET /api/fleet.json`, `GET /api/ps` and `GET /api/log` on a loopback
  address; every other path is 404 and every other method 405. It never sends anything to a host that does not answer on its port, so it
  cannot wake one. The web page and the packages follow (`docs/designs/dashboard.md`, workstreams 3 and 4).
- Server 0.3.0: the read-only verbs the dashboard (`docs/designs/dashboard.md`) reads, all with no lock, no stamp and no call log line:
  `pod report` (the facts of the host, its boxes, their detached runs and its image archives, with `busy` and `mem_mb` of each box),
  `pod calls [<offset>]` (the call log in windows of at most 1 MB, whole lines, from a byte offset) and `pod log <box> <run> [<offset>]`
  (a detached run's log without starting the box). `pod status` reports version 0.3.0 and is otherwise unchanged. Needs nothing from
  the client. Formats and exit codes: `docs/pod-contract.md`, "The reading verbs".
- The call log `$BOXD_WORK/cache/calls.log` gains two columns after the refusal reason: the run id of a detached run and the first 200
  characters of the command (control characters and tabs become spaces; values passed with `--env` are never on a command line, so
  never in it). Owner decision 2026-11-13. Seven-column readers such as the usage monitor keep working (the reason is still column 7);
  readers must split on tabs and ignore extra fields. A credential written in a command's text is now kept in that log: use `box --env`.
- Keys that may only read: `/etc/boxd/view_keys` lists keys that can run only `pod status|list|ps|report|calls|log` (everything else, the
  rsync passthrough included, exits 125 `this key may only read`). The build sshd's `sshd_config` gains `ExposeAuthInfo yes` so `boxd-pod`
  knows which key logged in; with view keys listed and no such line every command is refused, loudly (the file is kept on upgrade:
  `boxd-setup --view-key <public key file>` adds the line, lists the key and allows it, then `boxctl reload`). Owner decision 2026-11-13.
- New power module setting `BOXD_IDLE_IGNORE` (addresses): connections on the build port from them are not work, so the dashboard's polls
  never keep a host awake; port 22 always counts. Owner decision 2026-11-13.

- Debian packages (`boxd`, `boxd-server`, `boxd-client`, `microsandbox-bin`) for Debian-based distributions, first target Debian 13
  (LMDE 7). `tools/build-deb` builds them with `dpkg-deb` (no root, from a checkout or a tag archive); `tools/publish-deb`
  uploads them to a Gitea Debian registry; the file list is the new Debian table of `docs/designs/layout.md`;
  `tests/deb-package-test.sh` builds and checks them inside a Debian container box. How to build, publish and install:
  `docs/packaging-debian.md`. The power module is not packaged for Debian yet (the first Debian host never sleeps).
- systemd support next to runit, one program for both: `boxctl` detects the service manager (`BOXD_MANAGER=runit|systemd` forces
  one) and calls `systemctl`/`journalctl` instead of `sv`/the log file. The units `boxd.service` and `boxd-sshd.service`
  (`server/systemd/`) run the same `run` and `finish` files as the runit services (installed as `/usr/libexec/boxd/boxd-run`,
  `boxd-finish`, `sshd-run`), which now call `systemctl` when `BOXD_MANAGER=systemd`. The build sshd runs in the cgroup of its own
  unit (`Delegate=yes`, `KillMode=process` so a plain stop never kills running builds) instead of one it makes at the
  cgroup root; it refuses to start when that cgroup is not the one `BOXD_CGROUP` names.
- New setting `BOXD_CGROUP`: the folder of the build cgroup that `boxd-pod` measures for virtual machine admission and that holds
  the caps. Default `/sys/fs/cgroup/boxd` (unchanged on Void); the Debian package enables
  `/sys/fs/cgroup/boxd.slice/boxd-sshd.service` in `/etc/boxd/boxd.conf`. `BOXD_CGROOT` stays the test hook.
- The work area works without btrfs: `work-setup` picks directory mode when the file system is not btrfs (setting
  `BOXD_WORK_FS=auto|btrfs|dir`), keeping the work area as a plain folder with a marker and a pristine copy next to it
  (`<work>-clean`); `boxd-reset` then refreshes it with `rsync` (takes as long as deleting the files; btrfs hosts keep the instant swap).
  `work-setup` skips the Void-only hardening (`/var/tmp` in memory, mail folder, `rc.conf`, `rc.local`) on systemd hosts and links
  the podman storage settings as a drop-in instead of replacing `/etc/containers/storage.conf`. `boxd-setup` installs
  `microsandbox-bin` with `apt-get` where `xbps-install` is absent, enables `boxd.service` for boot without starting it
  (the owner may need to set `BOXD_PORT` first), and tunes `zram-tools` where `zramen` is not used.

## 0.2.0

- `box --vm --size small|medium|large` (server `pod run --size`): the size of a virtual machine box. `small` is 2
  processors and 2 GB, `medium` 4 and 4 GB, `large` is `BOXD_VM_LIMITS` (4 and 8 GB by default, the machine every box
  had before; no `--size` means `large`). Sticky like engine and image: the size is recorded when the box is made
  (`jobs/<box>/.vm-size`), a later call without `--size` keeps it, naming another size is refused with exit 125
  (`box <box> is <have>, asked for <want>; add --recreate`) and `--recreate --size <size>` replaces the box at the new
  size. `--size` with a container box is refused (125); the client refuses an unknown size word (2). Owner decision
  2026-11-13. Needs a server of this version.
- Virtual machines are admitted by measured memory instead of a count: a new machine (creation or start) is admitted
  when the memory the build cgroup really uses (`anon` plus `shmem` of its `memory.stat`) plus the memory of its size
  fits the cgroup's `memory.max` (the host's memory when that reads `max`). The refusal still starts with `no room for
  another virtual machine` and now gives megabytes. `BOXD_VM_MAX` is now an optional hard ceiling (unset: none; was 3).
  When the cgroup files cannot be read the count rule with 3 applies. Known limit: overcommit; machines admitted
  while light can later fill their size together, and the cgroup's cap then ends a process in the group, usually a
  whole machine (the host stays safe).
- Several build servers: with two or more hosts set up (`box setup` for each), the first call of a worktree picks the first
  host, in the order of `~/.config/boxd/hosts.order`, that has room for the call, and the worktree stays on it (recorded in
  `boxd-host` inside the worktree's own git folder). A host that sleeps counts as having room and is never woken just to ask;
  a host that is down is skipped. A placed worktree whose host is full is refused with the exact `box --host <name> ...`
  command that moves it, never moved by itself. `--host` names a host and records it; `BOXD_HOST` is for one call.
  Every placement decision is one line in `~/.local/state/boxd/choices.log`. New: `box hosts` (state of every host) and,
  on the server, `pod status` (one line of facts: engines, load, machines used and `vm_room`, boxes, disk, memory, local
  images). The client decides virtual machine room only from the server's own `vm_room`, not from the counts. Needs a server
  of this version for the choice; a host with an older server is used only when no other host has room.
- Changed: a refusal for lack of virtual machine room now exits **75** (was 125), still with `boxd-pod: no room for another
  virtual machine (...)` on stderr, so a client can tell "nothing ran, try another host" from other refusals. The client also
  exits 75 when no host has room. Anything that tested for 125 after a full machine limit must test for 75. Owner decision
  2026-11-13. A new `~/.config/boxd/hosts.order` file is written by `box setup`; older clients ignore it.
- `box image push [--host <name>] [--vm|--container] <ref>` (server `pod image has` and `pod image load`): sends an image from the caller's
  machine to the host's store for one engine, for images of private registries. The build host never holds registry credentials: the client
  pulls `<ref>` with the caller's own login (podman, else docker), asks the host whether it already has the same image id (then nothing is
  sent), and otherwise streams `save` over ssh into `load`, with no archive file on the client. The host writes the stream to a fresh file under
  `cache/images`, loads it, checks the reference is in the store and removes the file. The reference goes through the allowed-registries list like
  `--image`. A box created with `--image <ref>` afterwards uses the pushed copy: `podman run` now says `--pull=missing` explicitly. Needs a server of
  this version. Owner decision 2026-11-13.

## 0.1.7

- `box --env <NAME>` (server `pod run --env`, repeatable): hands a credential from the caller's environment to the
  command, in both engines, foreground and detached. The value travels in ssh's own environment passing
  (`BOXD_SECRET_<NAME>`, `AcceptEnv BOXD_SECRET_*` in the build sshd's configuration), never on a command line, in a
  synced file or in the call log. Only names ending in `_TOKEN`, `_KEY`, `_SECRET` or `_PASSWORD`. Needs a server
  of this version (its `sshd_config` included). Owner decision 2026-11-13.

- `box --image-file <path>` (server `pod run --image-file`): the box's image is built from a Containerfile in the worktree
  (`podman build`, output on stderr, image `localhost/built-<box>`). The box is replaced by itself when the built image
  changes (files under `/job` stay) and reused when it does not; a failed build exits 125 and keeps the old box. Virtual
  machine boxes get the new image through an archive in `cache/images`. `BOXD_REGISTRIES` does not limit `FROM` lines
  or downloads inside the build. Needs a server of this version; private registry credentials are not supported.

## 0.1.6

- `BOXD_VM_NET_ALLOW` (host setting): home-network services virtual machine boxes may reach, for example model
  servers, while the rest of the local network stays blocked. Lets work that needs podman or docker inside AND a
  service on the local network run in a vm box. Admin-set only; empty by default (no change).

## 0.1.5

- A foreground `box` call that prints nothing for 15 minutes gets the `box ps` table on stderr, every line prefixed
  `[box ps] `, repeated while the silence lasts (owner decision, from the sessions' answers). `--ps-after <minutes>` or
  `BOXD_PS_AFTER` shortens it; `0` turns it off for callers that parse stderr strictly. Not on a terminal, not for
  `--detach`. Client only; servers from 0.1.4 on answer `pod ps`.

## 0.1.4

- `box ps` (server `pod ps <box>`): the processes running in a box, oldest first, with age, processor time, working
  folder and command, for both engines. Read only. Asked for by an agent whose test run hung for two hours unseen.

## 0.1.3

- `box --pull <folder>` copies the folder itself; before, a pulled folder landed inside itself (`out/out`).
  A trailing slash is accepted. Missing parent folders are created.

## 0.1.2

- Virtual machine boxes get `/tmp` on its own sparse disk (`BOXD_VM_TMP_DISK`, default 64G, mode 1777, gone with
  the box): the guest root has about 4G free, too little for tools that need tens of GiB. Boxes made earlier keep
  the small `/tmp` until `--recreate`.
- The toolbox image has the official TypeScript compiler (`tsc` 7.0.2) next to `tsc-rs`.

## 0.1.1 (tagged, never built or published; its changes ship in 0.1.2)

- The sync skips links that point outside the worktree (`--safe-links`): a `node_modules` linked to the main
  checkout no longer dangles in the box. A dangling link synced by an older client stays until removed once.
- The sync carries exactly the files git counts as part of the worktree: tracked files under an ignore rule
  (`git add -f`), negated ignore patterns, `.git/info/exclude` and the global excludes are honoured.
- `boxd-pod` logs every `pod run` in `$BOXD_WORK/cache/calls.log` (one tab separated line: start, box, engine,
  lock wait, exit code, duration, refusal reason), for a usage monitor.
- `box --user`: a container box runs every command as an unprivileged user that owns the synced files
  (`podman --userns=keep-id`, `HOME=/job/home`, label `boxd.user=1`). Sticky; refused for virtual machine boxes.
- The toolbox image has GNU `patch`.
- `boxd-pod` passes only the client's own rsync lines: short options, `--server`, `--sender`, `--delete`, `--mkpath`,
  `--safe-links`, `.` and paths `jobs/<box>/src[/...]`. A destination outside a box or an option such as
  `--log-file=` exits 125. The race free creation of the sync folder stays.
