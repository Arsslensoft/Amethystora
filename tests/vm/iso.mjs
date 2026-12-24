// The lab's half of iso.sh: an ISO of a build installed as a person installs it, and the machine it made started and
// looked at. Everything runs in the lab container, beside the other VMs, with the lab's helper reaching each system as a
// systemd credential (lab.mjs), the installer's and the live session's too.
//
//   node iso.mjs installer ISO [--digest sha256:...] [--files SHA]   the installer ISO (<image>-non-uefi.iso, bootc-image-builder's)
//   node iso.mjs live ISO [--digest sha256:...] [--files SHA]        the live ISO (<image>.iso, Titanoboa's)
//
// 1. The ISO is started by the firmware, Secure Boot on with Microsoft's keys, from its own boot menu's first entry: its
//    shim, GRUB, kernel and system start, and are looked at (the installer's, or the live session).
// 2. It installs onto a blank 40 GiB disk, in the system step 1 started, through Anaconda's web interface, page by page,
//    as a person clicks through it (webui.mjs, a headless Chromium in the lab): the language, the keyboard, the disk,
//    all of it, encrypted, the review, the installation, and Reboot. The live session starts the installer from its
//    launcher first, as a click on it does.
// 3. The disk alone is started under Secure Boot, the passphrase handed to systemd-cryptsetup as a credential, and
//    looked at: the signed origin, the layout, SELinux, the firewall, the first boot's setup, GNOME Initial Setup; then
//    once more after a restart.
//
// Writes TAP-style lines (ok, not ok with indented lines saying why, skip) to stdout and DIR/results.tap, a screenshot
// after each step, and exits 0 only when every line is ok. --digest is the image the live ISO copies, --files the checksum
// of the image's helpers and recipes (sha256sum of FILES_OF, then of that), which the installed machine must match; the
// installed machine must run.
import { execFileSync, spawn } from 'node:child_process';
import fs from 'node:fs';

import { agent, credentials, decode, screendump } from './lab.mjs';
import { browser } from './webui.mjs';

const ROOT = process.env.VMLAB_DIR || '/vm';
const VMS = `${ROOT}/vms`;
const OVMF = '/usr/share/edk2/ovmf';
const PASSPHRASE = 'amethystora-lab-passphrase';
// What the installed machine follows: @IMAGE@:stable in iso.toml, BASE_IMAGE in installer.ks
const FOLLOWS = process.env.ISO_IMAGE_REF || 'ghcr.io/arsslensoft/amethystora:stable';
const option = (flag) => (process.argv.includes(flag) ? process.argv[process.argv.indexOf(flag) + 1] : undefined);
const [kind, iso] = process.argv.slice(2);
const DIGEST = option('--digest');
// --files: the checksum of the image's helpers and recipes, made by FILES_OF in the image (lab-iso.yml)
const FILES = option('--files');
const FILES_OF = '/usr/libexec/amethystora-* /usr/share/amethystora/just/*.just';
if (FILES && !/^[0-9a-f]{64}$/.test(FILES)) throw new Error(`iso.mjs: no checksum ${FILES}`);
if (!['installer', 'live'].includes(kind) || !iso || !fs.existsSync(iso)) throw new Error('iso.mjs installer|live ISO [--digest D]');
if (DIGEST && !/^sha256:[0-9a-f]{64}$/.test(DIGEST)) throw new Error(`iso.mjs: no digest ${DIGEST}`);
const NAME = `iso-${kind}`;
const DIR = `${ROOT}/iso/${kind}`;
const file = (ext) => `${VMS}/${NAME}.${ext}`;
const DISK = file('qcow2');
const VARS = file('vars.json');
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const began = Date.now();
fs.rmSync(DIR, { recursive: true, force: true });
fs.mkdirSync(DIR, { recursive: true });
fs.mkdirSync(VMS, { recursive: true });
const tap = fs.openSync(`${DIR}/results.tap`, 'w');
const out = (line) => {
  console.log(line);
  fs.writeSync(tap, `${line}\n`);
};
const note = (line) => out(`# [${((Date.now() - began) / 60000).toFixed(1).padStart(5)} min] ${line}`);
let failed = 0;
const say = (ok, what, why = '') => {
  out(`${ok ? 'ok' : 'not ok'} - ${what}`);
  if (!ok) {
    failed++;
    // The first lines say what failed, the last what the installer logged: a long account keeps both, not its middle
    const lines = String(why).trim().split('\n');
    if (lines[0]) out(`  ${(lines.length > 60 ? [...lines.slice(0, 20), '…', ...lines.slice(-40)] : lines).join('\n  ')}`);
  }
  return ok;
};
const skip = (what) => out(`skip - ${what}`);

// --- What the ISO carries ----------------------------------------------------------------------------------------------
const work = `${DIR}/iso`;
fs.mkdirSync(work, { recursive: true });
const extract = (inside, to) => {
  try {
    execFileSync('xorriso', ['-osirrox', 'on', '-indev', iso, '-extract', inside, to], { stdio: 'ignore' });
    return fs.existsSync(to);
  } catch {
    return false;
  }
};
// The first boot menu entry that starts a system (bootc-image-builder's EFI menu, or Titanoboa's)
let entry = null;
for (const cfg of ['/EFI/BOOT/grub.cfg', '/boot/grub2/grub.cfg']) {
  const local = `${work}/${cfg.replaceAll('/', '_')}`;
  if (!extract(cfg, local)) continue;
  const lines = fs.readFileSync(local, 'utf8').split('\n');
  for (let i = 0; i < lines.length && !entry; i++) {
    if (!/^\s*menuentry /.test(lines[i])) continue;
    const linux = lines.slice(i + 1).find((l) => /^\s*linux(efi)?\s/.test(l));
    const initrd = lines.slice(i + 1).find((l) => /^\s*initrd(efi)?\s/.test(l));
    if (!linux || !initrd || /check|basic graphics|without touching|rescue/i.test(lines[i])) continue;
    const [, kernel, ...args] = linux.trim().split(/\s+/);
    entry = { name: lines[i].trim(), kernel, initrd: initrd.trim().split(/\s+/)[1], args };
  }
  if (entry) break;
}
if (!say(entry !== null, 'the ISO has a boot menu entry that starts the system', 'no menuentry with a linux and an initrd line')) process.exit(1);
note(`boot entry: ${entry.name}: ${entry.kernel} ${entry.args.join(' ')}`);

// --- The machine ---------------------------------------------------------------------------------------------------------
const alive = () => {
  try {
    return !/^\d+ \(.*\) Z/.test(fs.readFileSync(`/proc/${Number(fs.readFileSync(file('pid'), 'utf8'))}/stat`, 'utf8'));
  } catch {
    return false;
  }
};
function stop() {
  if (!alive()) return;
  try {
    process.kill(Number(fs.readFileSync(file('pid'), 'utf8')));
  } catch {
    // Gone already
  }
}
// QEMU as the lab starts it (lab.mjs's vm_start): UEFI with its variables in QEMU, Secure Boot by those variables
async function start({ cdrom = false, kernel, extra = [], creds = {}, memory = 8192, forward }) {
  stop();
  for (const ext of ['pid', 'agent', 'qmp', 'console']) fs.rmSync(file(ext), { force: true });
  const args = ['-name', NAME, '-enable-kvm', '-machine', 'q35,smm=off', '-cpu', 'host', '-smp', '4', '-m', String(memory),
    '-global', 'ICH9-LPC.disable_s3=1', '-bios', `${OVMF}/OVMF.qemuvars.fd`, '-device', `uefi-vars-x64,jsonfile=${VARS}`,
    // A kernel handed over directly takes boot index 0 (QEMU's linuxboot), so the disks then have none
    '-drive', `file=${DISK},if=none,id=disk,format=qcow2,discard=unmap`, '-device', `virtio-blk-pci,drive=disk${kernel ? '' : ',bootindex=1'}`,
    ...(cdrom ? ['-drive', `file=${iso},media=cdrom,if=none,id=cd,readonly=on,format=raw`,
      '-device', `ide-cd,drive=cd,bus=ide.0${kernel ? '' : ',bootindex=0'}`] : []),
    ...(kernel ? ['-kernel', kernel.kernel, '-initrd', kernel.initrd, '-append', kernel.append] : []),
    ...extra,
    '-netdev', `user,id=n0${forward ? `,hostfwd=tcp:127.0.0.1:${forward}-:${forward}` : ''}`, '-device', 'virtio-net-pci,netdev=n0',
    '-device', 'virtio-serial-pci', '-chardev', `socket,id=lab,path=${file('agent')},server=on,wait=off`,
    '-device', 'virtserialport,chardev=lab,name=org.amethystora.vmtest',
    '-device', 'VGA,id=vga1,xres=1280,yres=800', '-device', 'qemu-xhci', '-device', 'usb-tablet', '-display', 'none',
    '-chardev', `socket,id=con,path=${file('console')},server=on,wait=off,logfile=${file('serial')},logappend=on`, '-serial', 'chardev:con',
    '-qmp', `unix:${file('qmp')},server=on,wait=off`, '-pidfile', file('pid'), ...credentials(creds)];
  const log = fs.openSync(file('log'), 'a');
  const qemu = spawn('qemu-system-x86_64', args, { detached: true, stdio: ['ignore', log, log] });
  qemu.unref();
  for (let i = 0; i < 50 && !alive(); i++) await sleep(200);
  if (!alive()) throw new Error(`QEMU did not start: ${fs.readFileSync(file('log'), 'utf8').trim().split('\n').slice(-10).join('\n')}`);
}
const sh = async (command, timeout = 120) => {
  const a = await agent(NAME, { op: 'exec', command, timeout }, timeout);
  return { rc: a.rc, out: decode(a.stdout), err: `${decode(a.stderr)}${a.error || ''}` };
};
const yes = async (command, timeout) => (await sh(command, timeout)).rc === 0;
const value = async (command, timeout) => (await sh(command, timeout)).out.trim();
async function write(target, text) {
  const a = await agent(NAME, { op: 'write', path: target, data: Buffer.from(text).toString('base64'), mode: '0644' });
  if (a.rc !== 0) throw new Error(`writing ${target}: ${a.error}`);
}
// Until the helper answers from the system itself: the firmware, the boot menu's timeout and, under nested
// virtualization, a slow first start. It starts in the initramfs already (systemd hands it the credential there), where
// nothing of the system is to be seen yet, so an answer from the initramfs is waited past; with initramfs, it is enough
async function answers(minutes, initramfs = false) {
  for (const until = Date.now() + minutes * 60000; Date.now() < until; await sleep(5000)) {
    if (!alive()) return 'stopped';
    try {
      await agent(NAME, { op: 'ping' }, 5);
      if (initramfs || (await sh('test ! -e /etc/initrd-release', 10)).rc === 0) return 'answers';
    } catch {
      // Not yet, or switching from the initramfs to the system
    }
  }
  return 'silent';
}
// Secure Boot as the firmware says it, which needs no mokutil (the installer's system has none): the SecureBoot variable's
// last byte
const SECURE_BOOT = 'test "$(od -An -t u1 /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null | awk \'{ print $NF }\')" = 1';
async function shot(step) {
  try {
    fs.writeFileSync(`${DIR}/${step}.png`, await screendump(NAME));
  } catch {
    // No screen to take
  }
}
const serialTail = () => {
  try {
    return fs.readFileSync(file('serial'), 'utf8').replace(/\x1b\[[0-9;?]*[A-Za-z]/g, '').split('\n').slice(-40).join('\n');
  } catch {
    return '(no serial console)';
  }
};
async function poweroff(minutes = 3) {
  await sh('systemctl poweroff', 20).catch(() => {});
  for (let i = 0; i < minutes * 60 && alive(); i++) await sleep(1000);
  stop();
}

// --- The installed machine ----------------------------------------------------------------------------------------------
async function installed(step) {
  const s = await answers(20);
  await shot(`${step}-booted`);
  if (!say(s === 'answers', `${step}: the installed disk starts under Secure Boot and answers`, `${s}\n${serialTail()}`)) return false;
  const state = await value('systemctl is-system-running --wait', 900);
  say(state === 'running', `${step}: the start ends with every unit started (${state})`,
    await value('systemctl --failed --no-pager --plain; journalctl -b -p err --no-pager -n 40'));
  say(await yes(SECURE_BOOT), `${step}: Secure Boot is on`);
  const origin = await value("grep -h '^container-image-reference=' /ostree/deploy/*/deploy/*.origin");
  say(origin.split('\n').every((l) => l === `container-image-reference=ostree-image-signed:docker://${FOLLOWS}`) && origin !== '',
    `${step}: it follows ${FOLLOWS}, signature-checked`, origin);
  // Not by digest: bootc-image-builder repacks the image onto the ISO, so the installed manifest is a new one. The image's
  // own helpers and recipes, which nearly every change touches, tell this build from a published one
  if (FILES) {
    const installed = await value(`export LC_ALL=C; sha256sum ${FILES_OF} | sha256sum | cut -d' ' -f1`, 60);
    say(installed === FILES, `${step}: it runs the image the ISO was built from`, `installed ${installed}\nbuilt     ${FILES}`);
  }
  say(await yes('[ "$(findmnt -no FSTYPE /sysroot)" = btrfs ] && lsblk -nro TYPE,FSTYPE | grep -qx "crypt btrfs"'),
    `${step}: the system is btrfs on an encrypted partition`, await value('lsblk -o NAME,TYPE,FSTYPE,MOUNTPOINTS'));
  say(await yes('dev="$(lsblk -nrpo NAME,FSTYPE | awk \'$2 == "crypto_LUKS" { print $1; exit }\')" && cryptsetup luksDump "$dev" | grep -Eq "^Version:\\s+2$"'),
    `${step}: the encryption is LUKS2`);
  say(await value('getenforce') === 'Enforcing', `${step}: SELinux enforces`);
  say(await value('stat -c %C /etc/shadow') === 'system_u:object_r:shadow_t:s0' && await value('stat -c %C /var/log') === 'system_u:object_r:var_log_t:s0',
    `${step}: what the installation wrote has its SELinux labels`, await value('stat -c "%n %C" /etc/shadow /var/log'));
  const zone = await value('firewall-cmd --get-default-zone');
  say(zone === 'amethystora', `${step}: the firewall's default zone is the image's`, zone);
  say(await yes(`! firewall-cmd --zone=${zone || 'amethystora'} --query-service=ssh`), `${step}: the installation opened no SSH port`);
  say(await yes('! rpm -q fedora-logos fedora-release >/dev/null 2>&1 && rpm -q generic-release >/dev/null'), `${step}: no Fedora logo or release package`,
    await value('rpm -q fedora-logos fedora-release generic-release 2>&1'));
  say(await value('systemctl get-default') === 'graphical.target', `${step}: it starts to the desktop`, await value('systemctl get-default'));
  const lang = await value('. /etc/locale.conf 2>/dev/null; echo "${LANG:-}"');
  say(lang === `${LANGUAGE}.UTF-8`, `${step}: the language chosen in the installer is the system's (${LANGUAGE}.UTF-8)`, await value('cat /etc/locale.conf 2>&1'));
  const keymap = await value('. /etc/vconsole.conf 2>/dev/null; echo "${KEYMAP:-}"');
  say(keymap === KEYBOARD, `${step}: the keyboard layout chosen in the installer is the console's (${KEYBOARD})`, await value('cat /etc/vconsole.conf 2>&1'));
  if (kind === 'live') {
    say(await yes(`grep -qw rhgb /proc/cmdline && grep -qw quiet /proc/cmdline && grep -qw "vconsole.keymap=${KEYBOARD}" /proc/cmdline`),
      `${step}: the splash and the keyboard's layout are in the kernel's arguments`, await value('cat /proc/cmdline'));
  } else {
    skip(`${step}: the kernel arguments of the installer ISO's ostree path are the image's to catch up (hook 32)`);
  }
  return true;
}

// --- 2: the web interface, as a person goes through it ----------------------------------------------------------------------
// The installer ISO's system starts Anaconda's web interface by itself; the live session starts it from the installer's
// launcher, as its dash and its welcome window do. cockpit-ws serves it on the loopback alone, to the installer's own
// window. A forwarder started there through the lab's helper opens it on WEBUI_PORT (in the live system's firewall too, for
// as long as the session lasts), which QEMU forwards to the lab, where a headless Chromium (webui.mjs) clicks through every
// page. A language and a keyboard other than the defaults are chosen, so that the installed system can show they were taken.
// The pages the ISO hides must not appear; the others are passed with Next as they come. Reboot ends QEMU, which runs with
// -no-reboot, and the disk is then started alone (step 3).
const WEBUI_PORT = 9919;
const LANGUAGE = 'en_GB';
const KEYBOARD = 'gb';
// iso/product/etc/anaconda/conf.d/99-amethystora.conf, iso/live/amethystora-live.conf
const HIDDEN = kind === 'installer' ? ['network', 'date-time', 'accounts'] : ['accounts'];
const PASSED = ['network', 'date-time', 'installation-source', 'software-selection'];
// Two hours from the live ISO: the copy it installs is read from the squashed system on a virtual DVD
const INSTALL_MINUTES = kind === 'live' ? 120 : 75;
// ...but neither the page nor the installer's logs changing for this long is a hang, not a slow copy
const STALLED_MINUTES = 20;
// The live session's Install entry, which runs liveinst. anaconda-live installs it as liveinst.desktop, and livesys's
// GNOME setup renames it anaconda.desktop at every start (GNOME Shell's dash wants that name): the session has only that one.
// Not a glob of *anaconda*: it finds anaconda-webui's anaconda-gnome-control-center.desktop first, which is not the installer
const LAUNCHER = '/usr/share/applications/anaconda.desktop';
const LIVEINST_LOG = '/tmp/lab-liveinst.log';
const FORWARDER = `import socket, sys, threading

def pipe(src, dst):
    try:
        while data := src.recv(65536):
            dst.sendall(data)
    except OSError:
        pass
    try:
        dst.shutdown(socket.SHUT_WR)
    except OSError:
        pass

server = socket.create_server(("0.0.0.0", int(sys.argv[1])))
while True:
    client, _ = server.accept()
    try:
        upstream = socket.create_connection(("127.0.0.1", int(sys.argv[2])))
    except OSError:
        client.close()
        continue
    for a, b in ((client, upstream), (upstream, client)):
        threading.Thread(target=pipe, args=(a, b), daemon=True).start()
`;
// The installer's own window is a second copy of the same page, and one Anaconda does not serve two: on the installer ISO it
// stays open on the review, and an open review applies whatever partitioning appears (anaconda-webui 90, usePageComplete.jsx,
// useApplyStorageOnReview), without the passphrase, while the lab's browser applies the one it has just made. That left the
// storage page's Next off for good. A person has the one window, so its Firefox is stopped (SIGSTOP), once Anaconda is ready
// for a page. Stopped, not ended: Anaconda ends with webui-desktop, which waits for it, and which the page's Reboot kills by
// its own pid. By its executable, since the installer's system has no pgrep, and webui-desktop's wrappers name Firefox too.
// Again until a look finds none running: it can still be starting its processes
const HOLD_WINDOW = `for i in $(seq 120); do [ -e /run/anaconda/backend_ready ] && break; sleep 5; done
[ -e /run/anaconda/backend_ready ] || { echo 'Anaconda is not ready for its web interface after 10 minutes'; exit 1; }
held=0; quiet=0
for i in $(seq 60); do
  found=0; running=0
  for p in /proc/[0-9]*; do
    case "$(readlink "$p/exe" 2>/dev/null)" in */firefox/*) ;; *) continue ;; esac
    state="$(sed -n 's/^State:[[:space:]]*\\(.\\).*/\\1/p' "$p/status" 2>/dev/null)"
    case "$state" in ''|Z|X) continue ;; esac
    found=$((found + 1))
    [ "$state" = T ] || { running=$((running + 1)); kill -STOP "\${p#/proc/}" 2>/dev/null; }
  done
  if [ "$found" -gt 0 ] && [ "$running" -eq 0 ]; then quiet=$((quiet + 1)); held=$found; else quiet=0; fi
  [ "$quiet" -ge 3 ] && { echo "$held processes"; exit 0; }
  sleep 1
done
echo "Firefox: $found processes, $running of them running"; exit 1`;
const onPage = (id) => `location.hash === '#/anaconda-screen-${id}'`;
// What the installer was doing when a step failed: its own log, and, for an installation that hangs (one stopped on the live
// ISO at "Setting disklabel on /dev/vda" with nothing in anaconda.log to say why), what storage and the programs it ran
// say, the kernel's hung tasks, and who holds the disk
const installerLog = async () => (await value('echo "--- anaconda.log"; grep -vE " DBG " /tmp/anaconda.log 2>/dev/null | tail -n 25 | cut -c1-300; ' +
  'echo "--- storage.log"; grep -vE " DBG " /tmp/storage.log 2>/dev/null | tail -n 25 | cut -c1-300; ' +
  'echo "--- program.log"; tail -n 20 /tmp/program.log 2>/dev/null | cut -c1-300; ' +
  'echo "--- the kernel"; journalctl -k -b --no-pager -o cat -n 400 2>/dev/null | grep -iE "blocked for more than|hung_task|vda|I/O error|dm-" | tail -n 15 | cut -c1-300; ' +
  'echo "--- the disk"; lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS /dev/vda 2>&1 | head -n 12; fuser -vm /dev/vda* 2>&1 | head -n 10; ' +
  'echo "--- udisks and blivet"; journalctl -b --no-pager -o cat -n 15 -u udisks2 2>/dev/null | cut -c1-300', 60).catch(() => '(the installer does not answer)'));

async function webInstall() {
  if (kind === 'live') {
    // In the live account's session, in a scope of its own so that it outlives the helper's command: its launcher's entry,
    // which runs liveinst, which asks polkit to run Anaconda as root, as a click on it does. liveinst keeps what it was given
    // for its output for as long as the installer runs, and the helper reads the command's to its end: it writes to a file
    const a = await agent(NAME, { op: 'exec', user: 'liveuser', session: true, timeout: 60,
      command: `systemd-run --user --scope --unit=lab-liveinst gio launch ${LAUNCHER} </dev/null >${LIVEINST_LOG} 2>&1 || { cat ${LIVEINST_LOG} >&2; exit 1; }` }, 60);
    if (!say(a.rc === 0, 'the installer starts from its launcher in the live session', `${decode(a.stderr)}${a.error || ''}`)) return false;
  }
  // The web interface starts after Anaconda's modules, slower under nested virtualization
  // Its port by ss, or, in a system without ss, the ports cockpit-ws takes (80, 9090 before) once it runs. The installer ISO
  // is such a system: its builder's runtime cleanup removes ss, and pgrep and pkill with it, so the process is looked for by ps
  const port = await value('for i in $(seq 120); do p="$(ss -Hltnp 2>/dev/null | awk \'/cockpit-ws/ { n = split($4, a, ":"); print a[n]; exit }\')"; ' +
    'if [ -z "$p" ] && ! command -v ss >/dev/null && ps -C cockpit-ws -o pid= >/dev/null; then for q in 80 9090; do (echo >/dev/tcp/127.0.0.1/$q) 2>/dev/null && { p=$q; break; }; done; fi; ' +
    '[ -n "$p" ] && { echo "$p"; exit; }; sleep 5; done', 660);
  if (!say(/^\d+$/.test(port), 'the installer serves its web interface (cockpit-ws)',
    await value('ps -eo args | grep -E "[c]ockpit|[a]naconda|[l]iveinst|[f]irefox|[w]ebui" | cut -c1-200 | head -n 40; ' +
      'echo "--- listening"; ss -Hltnp 2>&1 | head; echo "--- webui-cockpit-ws"; systemctl status --no-pager -l -n 0 webui-cockpit-ws 2>&1 | head -n 12; ' +
      'journalctl -b --no-pager -o cat -n 30 -u webui-cockpit-ws 2>&1; echo "--- /tmp/webui-cockpit-ws.env"; cat /tmp/webui-cockpit-ws.env 2>&1; ' +
      'echo "--- SELinux: $(getenforce 2>&1)"; journalctl -b --no-pager -o cat -t audit -g "avc:.*denied" -n 10 2>&1 | cut -c1-300; ' +
      'echo "--- /tmp/webui-browser.log"; grep -vE "dbus-daemon|^ *$" /tmp/webui-browser.log 2>&1 | tail -n 5; ' +
      `echo "--- ${LIVEINST_LOG}"; tail -n 10 ${LIVEINST_LOG} 2>&1; ` +
      'journalctl -b --no-pager -n 15 -t polkitd -t pkexec -t liveinst 2>/dev/null', 30))) return false;
  note(`the web interface: cockpit-ws on the installer's port ${port}`);
  await sh('mkdir -p /run/lab');
  await write('/run/lab/forward.py', FORWARDER);
  // The live system's firewall, which the installation does not carry over, is opened to the forwarder until it shuts down
  const forwarding = await sh(`systemd-run --unit=lab-webui-forward /usr/bin/python3 /run/lab/forward.py ${WEBUI_PORT} ${port} && ` +
    `if firewall-cmd --state >/dev/null 2>&1; then firewall-cmd -q --add-port=${WEBUI_PORT}/tcp; fi`, 30);
  if (!say(forwarding.rc === 0, 'the web interface is forwarded to the lab', forwarding.err)) return false;

  const held = await sh(HOLD_WINDOW, 720);
  await shot('2-own-window');
  if (!say(held.rc === 0, "the installer's own window is held still, for the lab's browser to be the only one", `${held.out}${held.err}`)) return false;

  const b = await browser(`${DIR}/browser`);
  let shots = 0;
  const step = async (what, act) => {
    const name = `2-${String(++shots).padStart(2, '0')}`;
    try {
      await act();
      await b.shot(`${DIR}/${name}.png`);
      return say(true, what);
    } catch (error) {
      await b.shot(`${DIR}/${name}-failed.png`);
      await shot(`${name}-screen`);
      const where = await b.evaluate('`${location.href}\\n${document.body.innerText.slice(0, 1200)}`').catch(() => '(no page)');
      return say(false, what, `${error.message}\n--- the page\n${where}\n${await installerLog()}`);
    }
  };
  const exists = async (selector) => b.evaluate(`Boolean(${b.q(selector)})`);
  const checked = async (selector) => b.evaluate(`Boolean(${b.q(selector)}?.matches(':checked'))`);
  const next = async () => b.click('#installation-next-btn', 'Next');
  const optionOf = (prefix, id) => `[id^="${prefix}-option-"][id$="-${id}"]`;
  // Next, and Next again past the pages a person passes as they come, to target: any other page is an error. A hidden page
  // passed on the way is caught at the review
  // A click on Next as soon as it can be clicked is sometimes lost while the page still checks what was typed (the page
  // stayed, Next shown and usable, for 180 s): clicked again after 30 s while the page has not moved and Next is usable
  // again, which can never pass a page, since a page that moved has no such Next. While Next is off the installer is busy
  // with the click (the storage configuration applies the partitioning, longer with encryption on a slow runner), which is
  // waited for, up to NEXT_SECONDS in all
  const NEXT_SECONDS = 300;
  const nextFrom = async (from) => {
    const moved = `location.hash !== ${JSON.stringify(from)} && location.hash`;
    const usable = async () => b.evaluate(b.usable('#installation-next-btn')).catch(() => false);
    const end = Date.now() + NEXT_SECONDS * 1000;
    for (let tries = 1; ; tries++) {
      await next();
      for (const again = Date.now() + 30000; ;) {
        const at = await b.evaluate(moved).catch(() => false);
        if (at) return at;
        if (Date.now() > end) throw new Error(`waited ${NEXT_SECONDS} s for the page after ${from} (Next clicked ${tries} times)`);
        if (tries < 4 && Date.now() > again && (await usable())) break;
        await sleep(1000);
      }
      note(`Next on ${from} led nowhere in 30 s and can be clicked: clicked again (${tries + 1})`);
    }
  };
  const nextTo = async (target) => {
    for (let from = await b.evaluate('location.hash'); ;) {
      const at = await nextFrom(from);
      if (at === `#/anaconda-screen-${target}`) return;
      const page = at.replace('#/anaconda-screen-', '');
      if (!PASSED.includes(page)) throw new Error(`Next led to ${at}, not to the ${target} page`);
      await b.until(b.usable('#installation-next-btn'), `Next on the ${page} page`, 180);
      await b.shot(`${DIR}/2-passed-${page}.png`);
      note(`the ${page} page, passed with Next as it comes`);
      from = at;
    }
  };
  try {
    // The installer opened on the review, with no way past it, when its Localization module was off (iso/iso.toml).
    // The installer ISO's boot entry hands Anaconda the builder's kickstart (osbuild.ks), which makes it an automated
    // installation, and anaconda-webui opens those on the review: with what the kickstart leaves out, the language and the
    // disk, marked incomplete, and a link to the first of them, which a person follows
    const ok = await step('the web interface opens on its first page, the language', async () => {
      await b.goto(`http://127.0.0.1:${WEBUI_PORT}/cockpit/@localhost/anaconda-webui/index.html`);
      // Next is disabled on the review an automated installation opens on, until the steps it marks incomplete are done
      await b.until(`location.hash.startsWith('#/anaconda-screen-') && (location.hash === '#/anaconda-screen-review' || ${b.usable('#installation-next-btn')})`,
        'a page of the installer, with its Next button', 600);
      await b.evaluate("window.labPages = [location.hash]; addEventListener('hashchange', () => labPages.push(location.hash)); true");
      await new Promise((resolve) => setTimeout(resolve, 5000));
      let at = await b.evaluate('location.hash');
      if (kind === 'installer' && at === '#/anaconda-screen-review') {
        const jump = '#anaconda-screen-review-go-first-incomplete';
        await b.click(jump, "the review's link to the first step left incomplete (Jump to first incomplete step)", 60);
        // The link moves the wizard with PatternFly's goToStepById, which leaves anaconda-webui's own step, and the
        // location it keeps from it, on the review: the page it opens is told by what it shows, the language page by its
        // languages. The location catches up with the next Next
        at = await b.until("document.querySelector('[id^=\"anaconda-screen-language-language-option-\"]') ? '#/anaconda-screen-language' " +
          ": location.hash !== '#/anaconda-screen-review' && location.hash", 'the first incomplete step', 60);
      }
      if (at !== '#/anaconda-screen-language') throw new Error(`it opened on ${at}, not on the language page`);
    })
      && await step(`the language page lists the languages, and ${LANGUAGE} is chosen`, async () => {
        // anaconda-webui's language options: anaconda-screen-language-language-option-{common,alpha}-<locale>
        const count = await b.evaluate('document.querySelectorAll(\'[id^="anaconda-screen-language-language-option-"]\').length');
        if (!count) throw new Error('the page lists no language');
        const option = optionOf('anaconda-screen-language-language', LANGUAGE);
        if (!(await exists(option))) await b.type('.anaconda-screen-language-language-search input', 'United Kingdom', 'the language search');
        await b.click(option, `the language ${LANGUAGE}`);
        await b.until(`[...document.querySelectorAll(${JSON.stringify(option)})].some((e) => e.matches('.pf-m-selected') || e.querySelector('.pf-m-selected'))`, `${LANGUAGE} shown as chosen`, 30);
      })
      && await step(`the keyboard layout ${KEYBOARD} is chosen`, async () => {
        if (kind === 'live') {
          // In a GNOME session anaconda-webui has no keyboard dialog of its own: its Change system keyboard layout opens
          // GNOME Settings (anaconda-gnome-control-center://keyboard), which a browser in the lab cannot follow, and it reads
          // the session's layouts again whenever its window is focused. The layout is set where Settings sets it, the live
          // account's input sources, and the page is focused as the person's return to it does
          const a = await agent(NAME, { op: 'exec', user: 'liveuser', session: true, timeout: 30,
            command: `gsettings set org.gnome.desktop.input-sources sources "[('xkb', '${KEYBOARD}')]"` }, 30);
          if (a.rc !== 0) throw new Error(`the live session's input sources: ${decode(a.stderr)}${a.error || ''}`);
          await b.evaluate("dispatchEvent(new Event('focus')); true");
          await b.until("/\\bgb\\b|\\bUK\\b|United Kingdom/i.test(document.querySelector('#anaconda-screen-language-selected-keyboards')?.textContent || '')",
            `${KEYBOARD} shown as the layout`, 60);
          return;
        }
        // Choosing the language makes anaconda-webui reset the layouts in the background (XLayouts emptied, then
        // SetXKeyboardDefaults). A layout saved while that runs can leave the console keymap at something else (us-acentos
        // where gb was chosen), so the dialog waits until the language's own defaults are shown: en_GB's are gb
        await b.until("/\\bgb\\b|\\bUK\\b|United Kingdom/i.test(document.querySelector('#anaconda-screen-language-selected-keyboards')?.textContent || '')",
          `the keyboard defaults of ${LANGUAGE} applied`, 60);
        await b.click('#anaconda-screen-language-change-system-keyboard-layout-modal-open-button', 'the button that changes the keyboard layout');
        await b.until(b.usable('#anaconda-screen-language-change-system-keyboard-layout-modal'), 'the keyboard layout dialog', 30);
        const option = optionOf('anaconda-screen-language-keyboard', KEYBOARD);
        if (!(await exists(option))) await b.type('.anaconda-screen-language-keyboard-search input', 'English (UK)', 'the keyboard layout search');
        await b.click(option, `the keyboard layout ${KEYBOARD}`);
        await b.click('#anaconda-screen-language-change-system-keyboard-layout-modal-save-button', 'Save');
        await b.until("/\\bgb\\b|\\bUK\\b|United Kingdom/i.test(document.querySelector('#anaconda-screen-language-selected-keyboards')?.textContent || '')",
          `${KEYBOARD} shown as the layout`, 30);
      })
      && await step('Next leads to the installation method, the disk, past any page the ISO shows on the way', async () => {
        await nextTo('method');
      })
      && await step('the whole of the disk vda is chosen, to be erased', async () => {
        if (!(await exists('#anaconda-screen-method-target-disk-vda'))) {
          await b.click('#anaconda-screen-method-change-destination-button', 'the button that changes the disk');
          const box = '#anaconda-screen-method-disk-selection-menu-item-vda input[type=checkbox]';
          await b.until(`Boolean(${b.q(box)})`, 'the disk vda in the list', 60);
          if (!(await checked(box))) await b.click(box, 'the disk vda in the list');
          await b.clickButton('#anaconda-screen-method-change-destination-modal', 'Select');
          await b.until(`Boolean(${b.q('#anaconda-screen-method-target-disk-vda')})`, 'vda as the disk', 60);
        }
        const erase = '#anaconda-screen-method-scenario-erase-all';
        if (!(await checked(erase))) await b.click(erase, 'Use entire disk');
        await b.until(`Boolean(${b.q(erase)}?.matches(':checked'))`, 'Use entire disk chosen', 30);
      })
      && await step('Next leads to the storage configuration, where the disk is encrypted with a passphrase given twice', async () => {
        await nextTo('storage-configuration');
        if (!(await checked('#disk-encryption-encrypt-devices'))) await b.click('#disk-encryption-encrypt-devices', 'Encrypt my data');
        await b.type('#disk-encryption-password-field', PASSPHRASE, 'the passphrase');
        await b.type('#disk-encryption-password-confirm-field', PASSPHRASE, 'the passphrase again');
        // ...which the installer checks, every button off meanwhile, longer on a slow runner
        await b.until(b.usable('#installation-next-btn'), 'Next, the passphrase accepted', 180);
      })
      && await step(`Next leads to the review, which shows ${LANGUAGE} and the disk vda, with no page the ISO hides on the way`, async () => {
        await nextTo('review');
        // The review checks the configuration first, with an empty page and every button off, and shows what it found after
        await b.until("!document.querySelector('#anaconda-screen-review-validation-loading') && " +
          "Boolean(document.querySelector('#anaconda-screen-review-target-system-language, #anaconda-screen-review-incomplete-configuration'))",
          'the review, once it has checked the configuration', 300);
        if (await exists('#anaconda-screen-review-incomplete-configuration')) {
          throw new Error(`the review finds the configuration incomplete: ${await b.evaluate("document.querySelector('#anaconda-screen-review-incomplete-configuration').innerText")}`);
        }
        const language = await b.evaluate("document.querySelector('#anaconda-screen-review-target-system-language')?.textContent || ''");
        if (!/United Kingdom/.test(language)) throw new Error(`the review's language is ${JSON.stringify(language)}`);
        // The disk's row is drawn only once the planned devices have been read again, a moment after the rest of the review
        await b.until("/\\bvda\\b/.test((document.querySelector('[class*=\"wizard__main\"]') || document.body).innerText)",
          'the disk vda on the review', 60);
        const shown = (await b.evaluate('labPages')).filter((h) => HIDDEN.some((page) => h === `#/anaconda-screen-${page}`));
        if (shown.length) throw new Error(`it showed ${shown.join(', ')}`);
      })
      && await step('the erasure confirmed, the installation starts', async () => {
        // anaconda-webui renders the confirmation checkbox only when existing partitions will be destroyed or resized;
        // on a blank disk, Next ("Erase data and install") is already enabled
        if (await exists('#anaconda-screen-review-next-confirmation-checkbox')) {
          await b.click('#anaconda-screen-review-next-confirmation-checkbox', 'the box that confirms erasing the disk');
        }
        await next();
        await b.until(`${onPage('progress')} || Boolean(document.querySelector('[class*="progress-stepper"]'))`, 'the progress page', 120);
      })
      && await step('Anaconda installs, and says it has', async () => {
        // Until it ends, for INSTALL_MINUTES at most; but an installation whose page and logs have not changed for
        // STALLED_MINUTES has hung (a whole one takes about 15), and is said then, not two hours later
        const ended = "document.querySelector('.anaconda-screen-progress-status-success') ? 'success' : " +
          "(document.querySelector('.anaconda-screen-progress-status-danger, #critical-error-bz-report-modal, #anaconda-screen-progress-installation-error-dialog') ? 'failed' : '')";
        const shown = "(document.querySelector('[class*=\"wizard__main\"]') || document.body).innerText.slice(0, 2000)";
        let end = '';
        let last = '';
        let since = Date.now();
        for (const until = Date.now() + INSTALL_MINUTES * 60000; !end && Date.now() < until; await sleep(10000)) {
          end = await b.evaluate(ended).catch(() => '');
          if (end) break;
          const now = `${await b.evaluate(shown).catch(() => '')}|${await value('stat -c %s /tmp/anaconda.log /tmp/storage.log /tmp/program.log /tmp/packaging.log 2>/dev/null | paste -sd+', 30).catch(() => '')}`;
          if (now !== last) {
            last = now;
            since = Date.now();
          } else if (Date.now() - since > STALLED_MINUTES * 60000) {
            throw new Error(`the installation has not moved for ${STALLED_MINUTES} minutes, at:\n${last.split('|')[0].slice(0, 600)}`);
          }
        }
        if (!end) throw new Error(`waited ${INSTALL_MINUTES} minutes for the end of the installation`);
        if (end !== 'success') throw new Error('the installation failed');
      })
      && await step('Reboot ends the installer', async () => {
        // anaconda-webui leaves by itself after an automated installation whose kickstart asks for a reboot: the machine,
        // under -no-reboot, may be gone before Reboot is clicked
        await sleep(5000);
        if (alive()) await b.clickButton('.anaconda-screen-progress-status-success', 'Reboot').catch((error) => { if (alive()) throw error; });
        for (let i = 0; i < 300 && alive(); i++) await sleep(1000);
        if (alive()) throw new Error('the machine still runs five minutes after Reboot');
      });
    return ok;
  } finally {
    await b.close();
  }
}

// --- 1, 2: the ISO ----------------------------------------------------------------------------------------------------------
try {
  fs.rmSync(DISK, { force: true });
  fs.rmSync(file('serial'), { force: true });
  execFileSync('qemu-img', ['create', '-q', '-f', 'qcow2', DISK, '40G']);
  fs.copyFileSync(`${OVMF}/vars.secboot.json`, VARS);

  note('1. the ISO, from its boot menu, Secure Boot on');
  // -no-reboot: the installer's Reboot, at the end of the installation, ends QEMU, and the disk is started alone
  await start({ cdrom: true, extra: ['-no-reboot'], forward: WEBUI_PORT });
  const first = await answers(25);
  await shot('1-iso');
  // The installation is driven from the system the ISO started (the installer's, or the live session), so without it
  // nothing more can be tried
  if (!say(first === 'answers', `the ${kind} ISO starts under Secure Boot from its own boot menu`, `${first}\n${serialTail()}`)) throw new Error('stop');
  say(await yes(SECURE_BOOT), 'Secure Boot is on in the started ISO');
  say(await yes('! rpm -q fedora-logos >/dev/null 2>&1'), 'the started system carries no Fedora logo package');

  if (kind === 'installer') {
    say(await yes('grep -q Amethystora /etc/os-release'), 'the installer names Amethystora (its product image)', await value('cat /etc/os-release'));
    say(await yes('findmnt /run/install/repo >/dev/null'), 'the installer found the ISO it carries the image on');
    // The ISO's own kickstart, which the web interface takes as given: the image to install and the switch to the signed one
    say(entry.args.some((a) => /^inst\.ks=hd:[^:]+:\/.+$/.test(a)), 'the boot entry runs a kickstart of the ISO\'s own', entry.args.join(' '));
  } else {
    // The live session, as it starts from the ISO
    const session = await value('for i in $(seq 120); do pgrep -u liveuser -x gnome-shell >/dev/null && break; sleep 5; done; pgrep -u liveuser -x gnome-shell', 660);
    say(session !== '', 'the live session starts, signed in as the live account', await value('loginctl list-sessions --no-legend; systemctl --failed --no-pager --plain'));
    say(await yes(`test -e ${LAUNCHER}`),
      'the installer has its launcher in the live session');
    const store = await value('podman images --format "{{.Repository}}:{{.Tag}} {{.ReadOnly}}"', 120);
    say(store.split('\n').includes(`${FOLLOWS} true`), 'the image to install is in the live system, read-only', store);
    if (DIGEST) {
      const copy = await value(`podman image inspect --format '{{.Digest}}' ${FOLLOWS}`, 120);
      say(copy === DIGEST, 'the copy it installs is the image the ISO was built from', `copy  ${copy}\nbuilt ${DIGEST}`);
    }
    await shot('1-live-session');

    // The kickstart the web interface takes as given: the image to install and the switch to the signed one
    const ownText = await value('cat /usr/share/anaconda/interactive-defaults.ks');
    say(/^bootc /m.test(ownText), 'the live installer\'s kickstart installs the image it carries (bootc)', ownText.slice(0, 400));
  }
  note('2. installing through the web interface, page by page');
  if (!(await webInstall())) throw new Error('stop');
  stop();

  // --- 3: the installed machine, twice ---------------------------------------------------------------------------------
  note('3. the installed disk, Secure Boot on, the passphrase as a credential');
  await start({ creds: { 'cryptsetup.passphrase': PASSPHRASE } });
  if (await installed('first start')) {
    const setup = await value('for i in $(seq 60); do [ ! -e /var/lib/amethystora/new-installation ] && break; sleep 5; done; ls /var/lib/amethystora/new-installation 2>&1', 330);
    say(/No such file/.test(setup), 'the first boot took the new installation\'s marker', setup);
    say(await yes('systemctl is-enabled --quiet amethystora-home-snapshot.timer'), 'a new installation has the hourly snapshots of the home folders on');
    const initial = await value('for i in $(seq 60); do pgrep -f gnome-initial-setup >/dev/null && break; sleep 5; done; pgrep -fa gnome-initial-setup | head -3', 330);
    await shot('3-first-start');
    say(initial !== '', 'GNOME Initial Setup starts, to make the first account', await value('systemctl status gdm --no-pager -n 20'));
    note('restarting once');
    await sh('systemctl reboot', 20).catch(() => {});
    for (let i = 0; i < 120 && (await answers(0.05, true)) === 'answers'; i++) await sleep(1000);
    await installed('after a restart');
    await shot('3-restarted');
    await poweroff();
  }
} catch (error) {
  if (error.message !== 'stop') say(false, 'the test ran to its end', error.stack || error.message);
} finally {
  stop();
}
note(`${failed ? `${failed} not ok` : 'every line ok'}`);
fs.closeSync(tap);
process.exit(failed ? 1 : 0);
