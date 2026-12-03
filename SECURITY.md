# Security policy

## Supported versions

Only the latest release gets security fixes. Upgrade to it before you report, if you can.

## Report a vulnerability

Do not open a public issue. Use GitHub's private vulnerability reporting: open the "Security" tab of this repository,
then "Report a vulnerability". A private report is visible only to the repository's maintainers.

A usable report has:

- the version of the client (`box --version`), the version of the server package, and the distribution of the build server;
- the engine of the box (container or virtual machine);
- the steps to reproduce, with the exact commands and the exact output;
- what an attacker gains, meaning which guarantee below breaks;
- your proposed fix, if you have one.

Replace machine names and addresses you do not want shared, and never include a real secret.

## What is in scope

The guarantees below are what the code does today (`server/sshd_config`, `server/boxd-setup`, `server/boxd-pod`). A report is
in scope when it shows that one of them breaks:

- The build account can do one thing over ssh: run `boxd-pod` (`ForceCommand /usr/bin/boxd-pod`). It logs in only on the
  build port with a key (`PasswordAuthentication no`), the main sshd refuses it (`DenyUsers`), and the build sshd allows
  no forwarding of any kind, ports and Unix sockets included (`DisableForwarding yes`). That line is in
  `/etc/boxd/sshd_config`, which an upgrade keeps when it was edited: on an upgraded host, make sure the file says
  `DisableForwarding yes` and run `boxctl reload`. A way to run anything else as
  that account, or to go beyond what `boxd-pod` allows, is in scope.
- The keys the build account accepts are the ones the owner listed with `boxd-setup --key` and `--add-key` (a listed key can
  be limited to addresses with `--from`) and the keys that may only read, listed with `--view-key`. A read-only key can run
  only `pod status`, `pod list`, `pod ps`, `pod report`, `pod calls`, `pod log`, `pod events` and `pod help`. A way around
  either limit is in scope.
- Boxes are isolated from each other: each is a rootless podman container or a microsandbox virtual machine with its own
  folder. A box that reads, changes or stops the files or processes of another box is in scope. Known sharing, by
  design: the package caches (`/cache`, which every box of a host can read and write, so one box can change a cached
  package that another box then builds with; do not run untrusted code, in a container box or a virtual machine, on a
  host whose other boxes rely on that cache), the boxes share one memory cap, every `--gpu` box sees the whole graphics
  card, and a `--kvm` box gets the host's `/dev/kvm`.
- A secret reaches a command only through `--env <NAME>` (a name that ends in `_TOKEN`, `_KEY`, `_SECRET` or `_PASSWORD`). The
  client sends it as an ssh environment variable (`BOXD_SECRET_<NAME>`), never on a command line, and `boxd-pod` clears
  the carrier variables before the command runs. A secret that leaks into a command line, a file of `boxd-pod` or the
  client, or a log of boxd is in scope. A command that prints or stores its own secret is not.

Out of scope: a build server whose owner gave the build account more access than the packages do, software you run inside
your own box, and files you send yourself: the sync sends every file git does not ignore, so an untracked `.env` that
`.gitignore` does not name is copied to the host.
