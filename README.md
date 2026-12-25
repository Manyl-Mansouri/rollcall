<img src="docs/icon.png" width="96" alt="Rollcall app icon">

# Rollcall: monitor all your computers from the Mac menu bar

Rollcall is a small, open source Mac menu bar app that shows the CPU, memory, GPU and disk use of all your computers: Macs, Linux servers and Windows PCs.

It's an agentless system monitor for a homelab, a home server or a few remote machines. It reads them over SSH, so **there's nothing to install on the other machines**, and no server or account to set up. If you can run `ssh my-server` without typing a password, Rollcall can watch it.

<p>
  <img src="docs/panel-dark.png" width="340" alt="Rollcall, a Mac menu bar system monitor, showing CPU, memory, GPU and disk for a Mac, a home server and a Windows PC, with the PC opened to show its CPU chart and busiest apps">
</p>

## What it shows

- **In the menu bar:** one bar per machine, filled to its CPU load. A bar turns orange or red when that machine needs a look (low memory, or a disk over 90% full) and goes faint when it can't be reached. A busy CPU on its own isn't a warning.
- **In the panel:** CPU, memory, GPU and free disk space for each machine.
- **Click a machine** for its CPU over the last five minutes, the apps using the most CPU and memory, and its network speed.

| | Mac | Linux | Windows |
|---|---|---|---|
| CPU, memory, disks, network, top apps | Yes | Yes | Yes |
| Swap | Yes | Yes | No |
| GPU load | Yes | NVIDIA, AMD | NVIDIA |
| GPU temperature and memory | No | NVIDIA | NVIDIA |

It keeps no history beyond those five minutes and sends no notifications. If you want either, look at [Beszel](https://github.com/henrygd/beszel).

## Install on macOS

There's no ready-made download yet, so you build it yourself. It takes about a minute. You need macOS 15 or later and Apple's command line tools (`xcode-select --install`).

```bash
git clone https://github.com/Manyl-Mansouri/rollcall.git
cd rollcall
./build.sh
```

This builds Rollcall, puts it in your Applications folder and opens its panel. Rollcall lives in the menu bar, with no Dock icon: look for a small upright bar near the clock. If macOS asks to let it find devices on your local network, allow it; otherwise it can't reach machines at home.

- **Update:** in the same folder, run `git pull`, then `./build.sh`. Your machines are kept.
- **Remove:** turn off **Open at login** in Rollcall's settings, choose **Quit**, and move Rollcall from Applications to the Trash. `defaults delete com.manyl.rollcall` clears its saved settings. There's nothing to clean up on the other machines.

## Add a Mac, Linux or Windows machine

Click the bars, then **Settings**, then **Add machine**. Enter a name and its SSH address: either `user@address` or a name from your `~/.ssh/config`. Rollcall works out which system it runs.

<img src="docs/settings.png" width="520" alt="Adding remote machines to monitor over SSH in the Rollcall settings">

Each machine needs:

1. **SSH turned on.**
   - **Mac:** System Settings > General > Sharing > Remote Login.
   - **Linux:** the OpenSSH server, which most servers already have.
   - **Windows:** Settings > System > Optional features > OpenSSH Server, then start the "OpenSSH SSH Server" service.
2. **A key that signs in without a password prompt.** On Macs and Linux, `ssh-copy-id user@address` sets this up. Windows needs the key [added by hand](https://learn.microsoft.com/windows-server/administration/openssh/openssh_keymanagement).
3. **One connection from Terminal first** (`ssh user@address`), so you can check and accept its identity. Rollcall never accepts an unknown machine for you.

For a custom port or a jump host, add the machine to `~/.ssh/config` and use its name there.

### When a machine won't connect

The panel says why, and Rollcall keeps trying by itself, about once a minute.

| It says | What to do |
|---|---|
| Off, or not on this network | Check that the machine is awake and that `ssh user@address` works from Terminal. |
| Local Network access is turned off | Allow Rollcall in System Settings > Privacy & Security > Local Network. |
| First connection: run "ssh ..." once in Terminal | Do that, and accept the machine's key. |
| It refused the sign-in | Set up a key (step 2). If the key has a passphrase, run `ssh-add --apple-use-keychain` with it once. |
| Its SSH identity has changed | If you reinstalled that machine, run `ssh-keygen -R address`, then connect once from Terminal. |

## How it works: monitoring over SSH, without an agent

Rollcall reads the Mac it runs on through system calls. For every other machine it keeps one `ssh` connection open and sends a short script over it, which prints a few lines of numbers every ten seconds. The scripts only read. They write no files, and they end when the connection closes.

- [`Collectors/mac.sh`](Collectors/mac.sh)
- [`Collectors/linux.sh`](Collectors/linux.sh), which needs only `sh`, `awk`, `df`, `ls` and `sleep`, so it also runs on BusyBox
- [`Collectors/windows.ps1`](Collectors/windows.ps1)

It uses the `ssh` that comes with macOS, along with your own keys and configuration, and never sees your keys itself. It connects only to the machines you add, and collects nothing about you.

Each script prints tab-separated lines ending with `end`. To support another system, write a script that prints the same lines and add it to `Kind` in [`Sources/RemoteReader.swift`](Sources/RemoteReader.swift).

## What's been tested

This is a personal project. It was built and tested on Apple silicon Macs and a Windows 11 PC with an NVIDIA card. Linux was tested in Alpine and Debian containers, not yet on a physical machine, so GPU readings there are untested. It compiles for Intel Macs but hasn't been run on one. Issues and pull requests are welcome, but there's no promise of support.

## Licence

[MIT](LICENSE)
