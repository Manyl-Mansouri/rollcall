# Launch posts for Rollcall

Drafts to edit and post by hand. Put them in your own words before sending: Hacker News and most subreddits dislike text that reads as generated, and each subreddit's rules on self-promotion should be read on the day.

**Link:** https://github.com/Manyl-Mansouri/rollcall

**Pictures:** `docs/panel-dark.png`, `docs/settings.png`, `docs/social-preview.png`

**Before posting widely:** people without a compiler can't install it yet. A signed download needs an Apple Developer ID certificate (see `release-1.1.md`). Posting to Hacker News and r/homelab is fine before that; wait with r/macapps.

## Show HN

**Title:** Show HN: Rollcall, a Mac menu bar monitor for all your machines over SSH

**URL:** the repo

**First comment:**

Rollcall answers one question: which of my computers is struggling right now? It puts one small bar per machine in the menu bar and shows CPU, memory, GPU and disks when you click it.

It installs nothing on the other machines. It opens one ssh connection to each, sends a short read-only script, and reads the numbers that come back every ten seconds. It uses the ssh that comes with macOS, so your config, keys and jump hosts work as they are.

Two things I learned:

- Windows doesn't stop a script when the ssh connection drops, so the PowerShell one watches its own sshd process and leaves when that ends.
- The Linux script is plain sh and awk reading /proc, so it runs on BusyBox too.

It's about a thousand lines of Swift and shell, MIT licensed. There's no history or alerting; Beszel does that well. You build it with one command, since I don't have a signed download yet. Linux is only tested in containers so far, and I'd like to hear how it does on real hardware.

## r/homelab and r/selfhosted

**Title:** A Mac menu bar monitor for your servers that needs nothing installed on them

If you use a Mac and have a few machines at home, this shows CPU, memory, GPU and free disk space for each of them in the menu bar. It works over SSH with your existing keys, so there's no agent, container or web page to run.

It covers Macs, Linux and Windows. A bar turns orange or red when a machine is low on memory or a disk is over 90% full. It keeps five minutes of CPU history and sends no alerts, so it sits beside something like Beszel or Uptime Kuma rather than replacing it.

Free and MIT licensed. You build it yourself with one command.

## r/macapps (once there's a signed download)

**Title:** Rollcall: a free menu bar monitor for this Mac and all your other computers

Use the homelab text, and start with the picture of the panel.

## Short captions

- One small bar in the menu bar for every computer you own. Rollcall is free and open source.
- If you can ssh into it, Rollcall can watch it: Macs, Linux servers and Windows PCs.
- CPU, memory, GPU and disk for all your machines, one click away in the Mac menu bar.

## Answers to likely questions

- **Does it see my SSH keys?** No. It runs macOS's own `ssh`, which uses your keys and configuration.
- **What does it run on my server?** The three scripts in `Collectors/`. They only read.
- **Why build it myself?** A download that opens without a warning needs a paid Apple certificate.
- **Intel Macs?** It compiles for them but hasn't been run on one.
