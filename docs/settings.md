# Settings

All settings live in `/etc/boxd/boxd.conf` (sh syntax, kept on upgrade). The shipped file (`server/boxd.conf`) shows every
setting as a commented line with the default the code uses when the line is missing; remove the leading `#` to change one.

Most changes take effect with `boxctl reload`, which restarts only the build ssh server (`boxd-sshd`) and, when
`BOXD_POWER=on`, the power module (`boxd-power`); boxes are not touched (exceptions below). Boxes pick up `BOXD_LIMITS`,
`BOXD_VM_LIMITS` and `BOXD_IMAGE` when they are created.

A reload is not enough in these cases:

- `BOXD_USER`: choose it before the first `boxd-setup`. boxd has no procedure for changing the account of a host in use:
  `boxd-setup` would make the new account but not hand it the old one's files in the work area (its own, those its
  subordinate ids made inside container boxes, its container image store), so the new account could not use or remove the
  existing box folders.
- `BOXD_WORK`: choose it before the first `boxd-setup`. Changing it later is not a move and boxd has no procedure for
  one: `boxd-setup` leaves the old path mounted, with its `fstab` lines, and does not change the home folder of an existing
  account. On a btrfs work area the new path mounts the same two subvolumes, so every box folder and cache appears at both
  paths: **deleting files at the old path deletes the live ones**. A plain folder work area (directory mode) starts empty
  at the new path.
- After changing `BOXD_TRUSTED_NET` (the main ssh server's exemption) or `BOXD_POWER`, run `boxd-setup` again, then
  `boxctl reload`.
- `BOXD_POWER=off` with the power module running: the reload leaves it running, and it keeps suspending the host. Stop
  it as root with `sv stop boxd-power`.

## The host and the build account

| Setting | Default | Meaning |
|---|---|---|
| `BOXD_USER` | `boxd` | The build account. |
| `BOXD_WORK` | `/var/lib/boxd/work` | The work area: every box folder, cache and log lives under it. `boxd-setup` mounts a btrfs subvolume there. Set it before the first `boxd-setup` (see above). |
| `BOXD_WORK_FS` | `auto` | How the work area is kept clean: `btrfs` uses subvolumes (a reset takes milliseconds), `dir` uses a plain folder that `boxd-reset` refreshes with rsync (seconds to minutes). `auto` takes btrfs when the file system under the work area is btrfs. Only the first `boxd-setup` decides: the work area records its kind afterwards. |
| `BOXD_PORT` | `2222` | Port of the build ssh server. The power module also reads it, to tell build connections from other ones. After a change, run `box setup <host> --port <n>` (with the other options of the first setup) on every client machine, and change a dashboard's `port`. |
| `BOXD_TRUSTED_NET` | empty | An address range (network/length) that the build ssh server never penalizes for connections that do not log in. Clients probe the port before every ssh. Empty means no exemption. |

## Boxes and memory

| Setting | Default | Meaning |
|---|---|---|
| `BOXD_LIMITS` | `--memory 12g --memory-swap 16g --pids-limit 4096 --cpu-shares 1024` | Limits of every new container box, as `podman run` options: 12 gigabytes of memory and 4 more of swap, equal processor weight. |
| `BOXD_TTL` | `1800` | Seconds a box may stay unused before the boxd service removes its container. Its files stay. A box folder used within this time is also never taken by disk pressure cleanup. |
| `BOXD_REGISTRIES` | `docker.io ghcr.io` | Registries a box image may come from (space separated words, no patterns). A short name such as `rust:1.83` means docker.io. |
| `BOXD_IMAGE` | `docker.io/library/debian:stable-slim` | Image of a box when the client names none. |
| `BOXD_BOX_RESERVE` | `4096` | Megabytes that a call starting work in a container box that is not busy must find free, after the sizes of the running machines and the memory the other container boxes use, within `BOXD_VM_COMMIT` percent of the memory cap. A box with a call or run begun within `BOXD_VM_IDLE_MIN` seconds counts at least this much, as a young machine counts its size. Otherwise the call is refused with exit 75 (`no room for another busy box`), and `--wait` waits for room. `0` turns the rule off: container boxes are then limited only by the cap of the whole build group. |
| `BOXD_QUEUE_LIVE` | `120` | Seconds after which the place in line of a waiting call (the ticket of a call made with `box --wait`) counts as given up when nobody asked again. The client asks every 30 seconds, so 120 is four asks. A call that is in line for the host's room lock keeps its place however long that takes (since 0.4.103). |
| `BOXD_MEM_MAX` | 85 % of the memory of the host, less the zram share described under `BOXD_SWAP_MAX` | Memory cap of the whole build cgroup (`memory.max`), computed when `boxd-sshd` starts. |
| `BOXD_SWAP_MAX` | 25 % of the memory of the host | Swap cap of the whole build cgroup (`memory.swap.max`), computed when `boxd-sshd` starts. Swap on zram is kept in memory, so the swap the group may put there (at most the size of the zram devices) counts in full and is taken off the default memory cap. `boxd-sshd` logs a warning when a set `BOXD_MEM_MAX` plus that share is over 90 % of the memory of the host. Under runit it waits up to 30 seconds for the zram swap to be on before it computes the defaults. A change takes effect when `boxd-sshd` restarts; lowering the cap under what the boxes use makes the kernel kill one. |
| `BOXD_STALL_PCT` | 10 | Since 0.4.109. Callers are told when the boxes are short of memory: a line at the start of a call, and a line with the time while a command runs (looked at every 15 seconds; a detached run's log gets it), once the share of the last minute in which every process of the boxes waited for memory (`full avg60` of the build cgroup's `memory.pressure`) reaches this percent. Read on every call. |
| `BOXD_CGROUP` | `/sys/fs/cgroup/boxd` (Debian package: `/sys/fs/cgroup/boxd.slice/boxd-sshd.service`) | The folder of the build cgroup that holds the caps and that virtual machine admission measures. Change it only together with the service. |
| `BOXD_MAVEN_MIRROR` | unset | Address (http or https) of a caching repository for Java packages on your own network. Every box's Maven uses it in place of the public central source. A machine box reaches it only when its address and port are also in `BOXD_VM_NET_ALLOW`. |

## Virtual machine boxes

A virtual machine box (`box --vm`) has a size: `small` is `-c 2 -m 2G`, `medium` is `-c 4 -m 4G`, `large` is the value of
`BOXD_VM_LIMITS`, `xlarge` is `-c 8 -m 12G` (chosen by the user only). A new machine is admitted when the memory the build
cgroup really uses plus the machine's size fits its `memory.max`; each other running machine adds 64 megabytes to that
`memory.max`, for the engine's own memory. A young machine has not claimed its memory yet, so the sizes of the running
machines plus the new one must also fit `BOXD_VM_COMMIT` percent of `memory.max`.

| Setting | Default | Meaning |
|---|---|---|
| `BOXD_VM_LIMITS` | `-c 4 -m 8G` | Options of `msb create` for the `large` size. |
| `BOXD_VM_MAX` | unset | A hard ceiling on running machines, on top of the memory rule. Unset means no count limit. When the cgroup cannot be read, 3 is used. |
| `BOXD_VM_COMMIT` | `100` | Percent of `memory.max` that the sizes of the running machines may add up to. 100 means the sizes never exceed the cap; higher admits more machines, on the bet that they do not all fill up at once. The memory the running container boxes use counts too. |
| `BOXD_VM_IDLE_MIN` | `300` | Seconds without use after which a machine with no run or call in it counts as idle. It is also how long a call or run counts as young for `BOXD_BOX_RESERVE`. When a new machine or a call into a container box has no room otherwise, idle machines are removed, the longest unused first (their folders stay). |
| `BOXD_VM_ENGINE_DISK` | `32G` | Size of each owned disk for docker and for podman inside a machine. |
| `BOXD_VM_TMP_DISK` | `64G` | Size of the owned disk for `/tmp` in a machine (the machine's own root has about 4G free, so tools that check free space or write large temporary files find room). |
| `BOXD_VM_JOB_DISK`, `BOXD_VM_CACHE_DISK` | `64G`, `64G` | Size limit of `/job` and of `/cache` in a machine box. The engine limits a mounted folder to 4G unless told. A machine made earlier needs `--recreate`. |
| `BOXD_VM_NET_ALLOW` | empty | Home-network services that machine boxes may reach (they reach only the public internet otherwise), for example model servers. Space separated words `<address[/bits]>:<tcp\|udp>:<port[-port]>` with the address in the four-number form. Applies to machines created after the change. |

The owned disks are sparse files under the work area; unused space costs nothing on the host.

## Retention and disk

boxd removes whole box folders (`jobs/<box>`) by itself, never single files of a box. Each such removal is one line in
`cache/evictions.log` in the work area. A reset (`boxd-reset`) also removes every box folder and writes no line there.

| Setting | Default | Meaning |
|---|---|---|
| `BOXD_KEEP_DAYS` | `14` | A box folder with no call for this many days is removed. The same number is the age after which the image archive of a removed box and an image no box uses (and no shared archive holds) go, once a day at any fill level. A shared package cache file goes only under disk pressure, when it was not written on the host for this many days. |
| `BOXD_EVICT_AT` | `70` | Fill level of the file system the work area is on (percent of the whole disk, as `df` shows it) from which the least recently used box folder goes, one per pass of the reaper (about one a minute). While a build is live on the host the shared package caches are kept, until the fill level is halfway between this value and 100 percent. |
| `BOXD_EVICT_TO` | `60` | Fill level under which that stops. |

On a disk the system shares, `boxd-setup` writes lower values to the file once, when none of the three is set yet: the fill
of the disk plus 20 points rounded up to the next 5 and at most 70 for `BOXD_EVICT_AT`, ten less for `BOXD_EVICT_TO`, and 3
days for `BOXD_KEEP_DAYS`. The defaults above suit a disk that is boxd's own.

## The power module

Core boxd never touches sleep or wake settings, running or stopped; only the power module does.

| Setting | Default | Meaning |
|---|---|---|
| `BOXD_POWER` | `off` | `on` makes `boxctl start` also start the power module. Not supported on systemd hosts yet. |
| `BOXD_IDLE_CHECKS` | `20` | Quiet checks in a row (one a minute under runit) before the host sleeps. |
| `BOXD_IDLE_LOAD_MAX` | `0.5` | The one-minute load below which the host counts as quiet. |
| `BOXD_RESET_AT` | `85` | Fill level in percent of the root file system (`/`, not of the work area when that is on another disk) from which the build area is reset before a sleep. |
| `BOXD_WIRED`, `BOXD_WIFI` | empty, empty | The network cards that wake-on-network is armed on before a sleep (cable and wifi). At least one is needed: with neither, the host never sleeps. |
| `BOXD_IDLE_IGNORE` | empty | Addresses (space separated, single addresses, compared whole) whose connections on the build port `BOXD_PORT` are not work for the power module, so that the dashboard's polls never keep the host awake. A build started from one of them is still kept awake by its load. Port 22 always counts. Empty means every connection counts. |

## Keys are not settings

Keys are not in `boxd.conf`. A second client machine gets a key with full run rights:
`boxd-setup --add-key <public key file> [--from <addresses>]`, listed in `/etc/boxd/run_keys`; `--remove-key <file>` takes it
out. A key that may only read (the dashboard's) is listed in `/etc/boxd/view_keys`: add it with
`boxd-setup --view-key <public key file>`, then `boxctl reload`. Such a key can run `pod status`, `list`, `ps`, `report`,
`calls`, `log`, `events` and `help`; it needs `ExposeAuthInfo yes` in `/etc/boxd/sshd_config`, which `--view-key` sets.
