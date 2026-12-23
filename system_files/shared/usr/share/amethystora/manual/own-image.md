# An image of your own

For what has to be in the system itself, such as a driver, a system service or a tool every account on the
machine needs, build an image of your own on top of Amethystora rather than
[layering](software.md#layering-the-last-resort) packages.

### The image template

The [image template](https://github.com/arsslensoft/amethystora-image-template) is a repository to start from: a
`Containerfile` that builds `FROM` Amethystora, a script where your packages and files go, and a GitHub workflow that
builds, signs and publishes the image.

![Push, and your image is built and signed](media/own-image-build.webm)

- **It builds** whenever you push and once a day, signs with a key of your own and publishes to your account's registry.
  Renovate moves it onto each new Amethystora release.
- **It is checked:** the build ends with `/usr/libexec/amethystora-image-check`, which fails it if a step of yours undid
  something Amethystora relies on: the checking of updates, the `ame` commands, or the absence of Fedora's logo and
  release packages.

### Your apps, look and policy, without a script

| In the repository | Gives your image |
| --- | --- |
| A [setup file](setup.md) (`ame setup save setup.json` writes this machine's) | Its defaults |
| A `branding/` folder | Your name, wallpaper, logo, login screen, desktop style, icons and fonts (About says "*your name*, built on Amethystora") |
| A `policy/` folder | How far the AI agent may go, Security's switches, the stricter hardening, when machines update, GNOME's settings by default or locked for everyone (the screen lock, a notice on the login screen, the camera, printing, keyboard layouts and more), and the company's proxy, DNS servers, VPN connections, certificate authorities and Flatpak remotes |
| A `packages` file | Fedora's packages the system itself needs |

**Never put a password or a key in `policy/`:** each person gives those as they connect.

The [image editor](https://amethystora.org/build) on Amethystora's website writes these files for you. A **Build ISO**
workflow in the repository makes your image's two ISOs, with Amethystora's own installer files: the one that starts from
a USB stick to try it, and the installer.

## Switching to it

Your image is signed with your key, not Amethystora's, so tell this machine to take it only with your signature before
you switch. `cosign.pub`, from your repository, is the public half of the key:

```bash
ame system trust-image ghcr.io/<you>/<your-image> cosign.pub
sudo bootc switch --enforce-container-sigpolicy ghcr.io/<you>/<your-image>:stable
```

![Your key first, then the switch](media/own-image-trust.webm)

[Control](control.md)'s **System** page does the first line for you: type the repository (in lower case, with its
registry, without a tag; Amethystora's own are refused) and choose the `cosign.pub`. It opens in a terminal, where it
asks for your password, and then shows the `bootc switch` line to run next.

### Test an image before rebasing

Developer image.

```bash
ame system try-image ghcr.io/<you>/<your-image>:stable
ame system try-image next      # the next stream of the image you run
ame system try-image clean     # take the disks back
```

`try-image` tests an image before you rebase to it: it starts it in a virtual machine in a window, and this computer is
not switched. It takes what `rebase` takes, a signed image, so trust your own first (above). It says the size and asks before it downloads; then it makes a disk with
[bootc-image-builder](https://github.com/osbuild/bootc-image-builder), which runs as root, and runs programs from the
image as it does, as switching to it would, so your password is asked for. It needs some 30 GB free. The machine has four
gigabytes of memory, two processors, no folder of yours, and what you do in it is thrown away when you close the window;
the disk is kept until `clean`, so the next try starts at once. It shows that an image starts, not that it is safe.

### Why trust comes first

Without the first line, this machine would take your image whether it is signed or not. Your image carries the same
rule, so its updates are checked against your key once the machine runs it.

Then hand the signature policy back to the image, so that later changes to it arrive with updates rather than staying as
they were on the day you switched:

```bash
sudo cp /usr/etc/containers/policy.json /etc/containers/policy.json
```

`ame system rebase` offers only Amethystora's own images, and takes signed ones only. A [sealed
machine](streams.md#sealed-images) cannot switch to an image of your own.
