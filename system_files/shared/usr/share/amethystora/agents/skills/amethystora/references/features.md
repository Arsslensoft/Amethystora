# What this desktop can do, and where it is explained

Every page of the manual, what it covers and the commands that go with it. Look here when you are not sure the desktop can do
something, or with which command; then read the page: `read` with `manual/PAGE`, without the `.md` (`manual/rolling-back`), or
`/usr/share/amethystora/manual/PAGE.md`. Use its command rather than a way of your own. `ame --list --list-submodules` has all.

- **Change something only when they asked for it, with the value written out** (`ame desktop sets on`, or `off`). Never run a
  command with nothing after it just to look: some say how things are, some ask in a terminal, and some flip the switch or act
  at once. To look, use the `state` tool or `/usr/libexec/amethystora-control-list --json`.
- **(theirs)**: name the command, and they run it. It asks for a finger, a phone or a choice that is theirs, lets something in or
  out, loosens a protection, or erases. The tools refuse most of these.
- **(password)**: it asks for an administrator's password. Say so before you hand it over.

## Starting, moving in

| Page | What it covers | Commands |
| --- | --- | --- |
| `welcome.md`, `getting-started.md` | What Amethystora is; the first minutes | `ame desktop hello show` |
| `installing.md`, `choosing.md` | The ISO; which of the six images | `ame system rebase` (theirs) |
| `moving.md`, `move-in.md` | From another computer or a Windows disk; a file to someone far away | `ame system bring-over` (theirs), `ame system move-in` (theirs), `ame desktop send-anyone on` (theirs) |
| `dotfiles.md`, `setup.md` | Another window manager's keys; the setup in a file | `ame setup diff`, `ame setup save -` (prints it), `ame setup apply`, `ame setup dotfiles` |
| `phone-setup.md` | Wi-Fi and the first settings from a phone | `ame system phone-setup` (theirs) |

## The desktop

| Page | What it covers | Commands |
| --- | --- | --- |
| `desktop.md`, `keybindings.md` | Getting around; every key (that page is `/usr/share/amethystora/keybindings.md`) | `ame desktop keybindings`, `ame desktop hints on`, `ame desktop show-me on` |
| `top-bar.md`, `quick-settings.md` | The bar, the clock, the menu's tiles | `ame desktop top-bar layout show`, `ame desktop clock seconds on`, `ame desktop quick-settings` |
| `pill.md`, `notifications.md`, `notification-list.md` | What is going on, in the clock's pill; notifications, quiet, digest | `ame pill start` (a job of your own in it), `ame desktop pill timer on`, `ame desktop pill off` (theirs), `ame desktop notifications`, `ame desktop quiet`, `ame desktop digest` |
| `today.md`, `search.md` | The calendar's day, breaks, the resting screen; `Super+Space` | `ame desktop today`, `ame desktop breaks on`, `ame desktop search`, `ame desktop search-actions on` |
| `power.md`, `login.md` | What uses the battery; the lock screen, the first login | `ame desktop power`, `ame system power-draw` (password), `ame desktop transition grow` |
| `control.md` | Amethystora Control, the window over the settings | `ame control`, `ame setup history` |

## Windows and workspaces

| Page | What it covers | Commands |
| --- | --- | --- |
| `tiling.md`, `strip.md`, `classic-layout.md` | The strip windows tile on; floating windows | `ame desktop layout tiling`, `ame desktop layout classic`, `ame desktop strip`, `ame desktop tiling-settings` |
| `windows.md`, `dock.md` | Keys and menus of any window; the dock | `ame desktop windows`, `ame desktop window-settings`, `ame desktop minimize droplet`, `ame desktop dock` |
| `workspaces.md`, `desks.md` | Six workspaces, their names, sets of apps; screens by place | `ame desktop space-names on`, `ame desktop sets on`, `ame desktop put-away on`, `ame desktop desks` |
| `focus.md` | Focus profiles, presenting | `ame desktop focus`, `ame desktop present` |
| `keyboard.md`, `touch.md` | Shortcuts, layouts; touch and pen | `ame desktop shortcut`, `ame desktop keyboard`, `ame desktop app-letters`, `ame desktop touch` |

## Files, sharing, sound, people

| Page | What it covers | Commands |
| --- | --- | --- |
| `files.md`, `clipboard.md` | Files' extras; clipboard history, shelf, emoji, text shortcuts | `ame desktop tidy-downloads on`, `ame desktop files-convert on`, `ame desktop clipboard restart`, `ame desktop shelf`, `ame desktop text-shortcuts on` (theirs) |
| `screenshots.md`, `share-and-record.md` | Marking up, translating, measuring; the share sheet, recording | `ame desktop screenshot`, `ame desktop translate`, `ame desktop share` |
| `sound.md`, `calls.md` | Sounds, captions, dictation; camera, second screen, help from afar | `ame desktop sounds`, `ame desktop captions on`, `ame desktop dictation`, `ame desktop camera status`, `ame desktop second-screen on` (theirs) |
| `people.md` | Lending the computer; a simpler desktop | `ame security guest-login` (theirs), `ame desktop help-me` (theirs) |
| `notes.md`, `notes-encryption.md` | Notes and tasks, encrypted. Never open their folder or ask for the passphrase | none |
| `web-apps.md` | A website as an app | `ame apps webapps` |

## Looks and comfort

| Page | What it covers | Commands |
| --- | --- | --- |
| `themes.md`, `make-a-theme.md` | Themes (this skill's `themes.md` reference), making one | `ame desktop theme`, `ame desktop accent`, `ame desktop look-files on` |
| `wallpapers.md`, `styles.md` | Wallpapers, day and night; shapes, glass, fonts, icons, pointers | `ame desktop background IMAGE`, `ame desktop day-night on`, `ame desktop style`, `ame desktop font`, `ame desktop icons`, `ame desktop pointer` |
| `comfort.md` | Text size, contrast, motion, reading aids | `ame desktop comfort reduce-motion on`, `ame desktop access`, `ame desktop text-size` |
| `widgets.md`, `plugins.md`, `plugin-safety.md` | Plugins and widgets (the `amethystora-plugins` skill), and what each may do | `ame plugin shipped`, `ame plugin list`, `ame plugin show`; `ame plugin add` (theirs), and so are `grant`, `keep`, `update`, `unblock`, `rollback`, `dev` and `open` |

## Phone, agent, routines

| Page | What it covers | Commands |
| --- | --- | --- |
| `phone.md`, `phone-sharing.md`, `phone-calls.md` | The phone link: pairing, files, notifications, texts, calls | `ame desktop phone`; showing codes, taking files unasked and the phone's camera are theirs |
| `ai-agent.md`, `agent-desktop.md` | You: the agent, its tools, the pill, questions about what is on the screen | `ame agent status`, `ame agent selection on`, `ame agent doing on` (theirs) |
| `agent-control.md`, `agent-profiles.md`, `agent-sandbox.md` | Root commands and the lock, several logins, being held to a project (this skill's `sandbox.md`) | `ame agent history`, `ame agent profile which`, `ame agent sandbox show`; every other one is theirs |
| `agent-container.md` | An agent in a container of its own: its image, home, folders, network, limits, secrets, tokens it never has, sites it only reads and what was blocked (this skill's `sandbox.md`) | `state agent-sandbox`, `ame agent sandbox blocked`; every command of it is theirs |
| `routines.md` | "When I join this Wi-Fi, do that" (this skill's `routines.md`) | `ame agent routines list`, `ame agent routines check`; keeping and running one is theirs |

## Software and development

| Page | What it covers | Commands |
| --- | --- | --- |
| `software.md`, `containers.md` | Where each kind of software goes; other distributions' packages | `flatpak`, `brew`, `ame pkg`, `ame apps unused`, `ame apps startup` |
| `windows-programs.md`, `games.md` | `.exe` files; Steam, Android apps | `ame apps will-it-run`, `ame apps gaming` (password), `ame apps android` (password) |
| `kits.md`, `terminal.md` | A dozen apps at once; the terminal | `ame apps kit`, `ame apps cli` |
| `developer.md`, `dev-services.md` | The developer image; databases and caches for a project | `ame dev ports`, `ame dev gpu`, `ame dev service list`, `ame dev service add` (theirs), `ame system dx-group` (theirs) |
| `developer-tools.md` | A secret in a commit, the name on commits, a build that will not run, a crash, old builds | `ame dev secrets status`, `ame dev identity list`, `ame dev doctor`, `ame dev crash last`, `ame dev projects list`, `ame dev clean` (theirs), `ame dev profile` (theirs) |
| `dev-projects.md` | A project opened whole, its dev container, its CI here, a name in the browser, a phone | `ame dev open`, `ame dev close`, `ame dev container` (theirs), `ame dev ci` (theirs), `ame dev name`, `ame dev names`, `ame dev share` (theirs) |
| `dev-tools.md` | Programs fetched when needed, other systems in a machine, stepping back through a run | `ame dev tools list`, `ame dev vm list`, `ame dev record` (theirs), `ame dev replay` (theirs) |
| `untrusted-code.md` | A stranger's project, script or file: read first, then run held | `ame security inspect`, `ame security inspect-script` (theirs), `ame security dissect` (theirs), `ame dev run-closed`, `ame dev try` (theirs), `ame dev install-guard status`, `ame dev https` (theirs), `ame dev slow` (theirs), `ame security watch-run` (theirs), `ame security capture` (theirs), `ame dev audit` |
| `own-image.md` | An image of one's own, tried first in a machine | `ame system trust-image` (theirs), `ame system try-image` (theirs) |

## Updates

| Page | What it covers | Commands |
| --- | --- | --- |
| `updates.md`, `whats-new.md` | How updates arrive, what they brought | `ame update check`, `ame changelog`, `ame system auto-updates on` (password) |
| `restarting.md`, `rolling-back.md`, `streams.md` | Restarting well; the system before this one; streams | `ame update restart` (closes everything at once: only when they say now), `ame update boot-guard on` (theirs), `ame system rebase` (theirs) |

## Security

This skill's `security.md` reference has what you may do with each. To look, `state security` asks for no password.

| Page | What it covers | Commands |
| --- | --- | --- |
| `security.md`, `security-switches.md`, `security-settings.md` | The report; every switch and profile | `ame security status`, `ame security profile balanced` (password), `ame security settings` (theirs) |
| `security-watcher.md`, `new-threats.md`, `app-integrity.md` | What is noticed, and what changed under the system or an app | `ame security events` (password; it also marks them as seen), `ame security app-integrity status`, `ame security allow` (theirs) |
| `viruses.md` | Scans; the hourly snapshots of the home folders and where they are kept | `ame security scan now` (password), `ame security ransomware on` (password); `ame security ransomware location` and `ame security ransomware frequency` say, and changing either is theirs |
| `app-permissions.md`, `what-leaves.md` | What each app may reach; what this machine sends by itself | `ame security apps`, `ame security sends` |
| `network-security.md`, `screen-privacy.md` | Browsers, DNS, addresses, blocked connections; what the screen shows while shared | `ame security dns quad9` (password), `ame security connections` (password), `ame security mac on` (password), `ame desktop share-guard`, `ame desktop shield` |
| `anti-fingerprinting.md` | What sites, trackers and networks recognise this computer by; blocked trackers | `/usr/libexec/amethystora-anti-fingerprint status --json` says the level and what is blocked; `ame security anti-fingerprint` (theirs) |
| `network-check.md`, `network-guard.md` | Is this network safe; somebody in the middle of it | `state network`, `ame security network status` (theirs), `ame security wifi`, `ame security trust`, `ame security proxy`, `ame security checks` |
| `outbound.md` | Ask before an app connects | `ame security ask-before-connect list` (theirs) |
| `security-tools.md`, `alarm-drills.md` | A file opened safely, known holes, what happened while away; testing the alarms | `ame apps open-safely` (theirs), `ame security advisories`, `ame security while-away last`, `ame security coverage`, `ame security drill` (theirs) |
| `evidence.md` | Freezing what happened, a record of one's work, erasing a drive | `ame security freeze` (theirs), `ame security record list`, `ame security erase` (theirs) |
| `security-downloads.md`, `security-lab.md` | Checking a download, a test browser; challenge boxes, engagement rooms, machines with no network | `ame security verify` (theirs), `ame security test-browser` (theirs), `ame lab box list`, `ame lab room list`, `ame lab vm` (theirs), `ame lab network` (theirs), `ame lab remove` (theirs) |
| `logins.md`, `pull-the-key.md` | Fingerprints, security keys, codes, lockout; locking when a USB key is pulled | `ame security fingerprint` (theirs), `ame security key` (theirs), `ame security walk-away on` (password), `ame security pull-key lock` (password) |
| `devices-security.md` | USB devices, remote control of the screen | `ame security usb on` (password), `ame security remote-screen` (theirs) |
| `disk-encryption.md`, `forensic-start.md` | The disk's PIN, the private folder; looking at a machine without changing it | `ame security disk-unlock` (theirs), `ame security private-folder` (theirs) |
| `backups.md`, `backup-other.md` | The daily backup, going back to a file, another computer's backup | `state backups`, `ame backup snapshots`, `ame backup now`, `ame backup exclude list`; `ame backup setup` (theirs), and so are `restore-from`, `recovery-key`, `other-computer`, `store` and changing `exclude` |

## The Vault

Every page of it is theirs: you never run `ame vault` (see Never in the skill). Name the page and say to open **Vault**.

| Page | What it covers |
| --- | --- |
| `vault.md`, `vault-items.md` | Opening and closing; passwords, codes, keys |
| `safe-room.md` | Moving passwords from another manager; a browser no program can look into | `ame security safe-room` (theirs: never open one, and never ask for the export) |
| `vault-certificates.md` | Certificates, signing PDFs and programs |
| `vault-secrets.md`, `vault-sync.md` | SSH keys and tools' logins without handing them over; sync, the sealed backup |

## Hardware and trouble

| Page | What it covers | Commands |
| --- | --- | --- |
| `hardware.md`, `laptops.md` | What works, drivers, firmware; batteries, lost and found | `ame system drivers`, `ame system start-times`, `ame system if-found` (theirs) |
| `displays.md`, `devices.md`, `wireless.md` | Docks and screens; printers, controllers; Wi-Fi and Bluetooth | `ame system printer settings`, `ame system network reconnect` (drops every connection for a moment), `ame system lab-devices list`, `ame desktop screen-brightness on` (theirs) |
| `disks.md` | Failing disks, pools, mirrors | `ame system disk-warning`, `ame system raid status`, `ame system free-space` (asks before it clears) |
| `troubleshooting.md`, `common-problems.md`, `logs.md` | Finding a cause (the `amethystora-diagnose` skill), the usual fixes, a computer that freezes, the journal | `ame system doctor`, `ame system freeze-guard status` for what is paused, `ame system freeze-guard resume`, `ame system freeze-guard now` (theirs), `ame report`, the `logs` tool, `ame system clock-sync` for how the clock correction stands, `ame system clock-sync on` (theirs) |
| `starting-over.md` | Resetting the settings, or everything | `ame system reset-settings` (theirs), `ame system powerwash` (theirs) |
| `faq.md`, `about.md` | Short answers; who makes it | none |
