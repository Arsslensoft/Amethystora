# Untrusted files, known holes and time away

Three protections that wait until you ask: a way to open a file you do not trust, a daily check for software that is
older than a security fix, and a word at unlock about what happened while the screen was locked.

## Open a file safely

Right-click a file in Files and choose **Open safely**, or run:

```bash
ame apps open-safely letter.pdf
```

The file is opened in its usual app, shut in for this one run:

- **No network.** The app cannot reach anything, so a document that reports back, or an app flaw that fetches more, has
  nowhere to go.
- **A copy, read-only.** The app sees a copy of that file and nothing else of your home. What it saves is gone when you
  close it.
- **None of your app's settings.** It starts as if it had never run, and keeps nothing.
- **No X11, no sound, no desktop services.** It draws its window through Wayland only.
- **Scanned first**, when the [virus scanner](viruses.md) is on. A file that is found is not opened, and you
  are asked first about one larger than the scanner reads.

It needs a Flatpak app for the kind of file. Where there is none it offers to install one. Web pages are not opened in
your browser this way. It is a sandbox, not a second computer: a flaw in the kernel or in the sandbox itself would still
reach you. For a program you do not trust, use a virtual machine.

## Know which software has a known hole

Off as shipped. Turn it on with:

```bash
ame security settings advisories on
ame security advisories
```

Once a day Fedora's list of security updates is downloaded and compared **on this computer** with every installed
package Fedora built: the image's, the kernel and the ones you layered. What you have installed is never sent. For each
package that is older than a fix it says the severity, the advisory, and whether the update that is waiting brings the
fix (`Update now`) or no image has it yet. The [security report](security.md#see-where-you-stand) warns when one is
rated high or urgent, and the administrators are told once.

It does not cover packages Fedora did not build (RPM Fusion, negativo17, Copr, NVIDIA's), which publish no such list:
they are counted, not called safe. Flatpak apps and their runtimes are not looked at. The first check takes some
minutes.

## While you were away

In the developer image, off as shipped:

```bash
ame security while-away on
ame security while-away last
```

When you unlock, a notification says what happened since you locked, and only when there is something: wrong
passwords, devices plugged in, the lid opened or the computer woken, mains power removed, network adapters held back.
At a start it says if Secure Boot, the firmware's measurements or the firmware's own protections are not as they were.
A firmware update changes those too, so it says that something changed, not who changed it.

Nothing runs while the screen is locked. The journal and the battery's history are read once at the unlock, as your own
account: an account that cannot read the system's journal is told less.

See also: [Running code you do not trust](untrusted-code.md), [Checking a download](security-downloads.md),
[Records and erasing](evidence.md).
