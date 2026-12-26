# Working on a project

*Developer image.* One command opens a project, runs its dev container or its CI here, gives it a name in your browser, or
shows it on your phone. The programs these need that are not in the system are fetched the first time, after they say what
and how large, and you say yes.

## Open a project

```bash
cd ~/code/shop
ame dev open --suggest          # proposes lines from compose.yaml, Procfile, justfile and devcontainer.json; you say yes to each
ame dev open shop               # services, terminals, the agent's profile and names, as written
ame dev close shop              # closes the terminals and stops the services it started
```

A project is a file of yours, `~/.config/amethystora/dev/open/shop.toml`, never one from the repository, so a repository
you clone can start nothing by itself:

```toml
folder = "/var/home/you/code/shop"
services = ["db"]               # made with: ame dev service add postgres db
profile = "work"                # the AI agent's profile, while the agent is on

[[tab]]
title = "web"
command = "npm run dev"

[[name]]
name = "shop"
port = 5174                     # https://shop.localhost, see below
```

A line that `--suggest` took from a file is asked about again when that file changes. In the search box,
`project:shop` opens it too.

## Its dev container

```bash
ame dev container up            # in the folder with .devcontainer/devcontainer.json
ame dev container shell         # a terminal in it
ame dev container editor        # VSCodium on it, over SSH through podman; no port is opened
```

The `devcontainer` program would ask containers.dev for Microsoft's list of Features reported as harmful. It is not asked, so
no Feature is refused for being on that list: look at what a repository's Features are before you say yes.

Before anything starts, you see what the files would run or reach on this computer, such as `initializeCommand` (it runs
on your computer, not in the container), mounts, `runArgs`, the variables of yours they read and any key that is not known
here, and you say yes or no. The question comes back when a file
changes, and when the image or a feature asks for more than the files did. It runs with rootless Podman, through the
[`devcontainer`](https://containers.dev) command. The folder is labelled so that containers may read it, and SELinux stays
on; `restorecon -RF` on the folder puts the labels back. With a compose file, add `:z` to the folder's volume if the
container cannot read it.

With a compose file you see what docker-compose, which also runs it, makes of it: `include`, `extends`, `.env` and every
profile read. Some things are refused, because the question could not show them: a `devcontainer.json` that builds an image from a
folder outside the project or names two things to start from (an `image` and a compose file), a link in the project that leads
out of it, and compose files that come from the network. A compose file's own build folder is shown, not refused.

The editor needs an SSH server in the container: add the feature
`ghcr.io/devcontainers/features/sshd`. In Files, **Open in its container** is under Scripts.

## Run its CI here

```bash
ame dev ci                      # the GitHub workflows, or the GitLab pipeline
ame dev ci test.yml build       # one workflow, one job
ame dev ci --secret NPM_TOKEN   # a password of your vault named NPM_TOKEN, for this run only
```

GitHub workflows run with [act](https://github.com/nektos/act), GitLab pipelines with gitlab-ci-local, in containers. The
runner program sees the repository and nothing else of your home, and reaches the container engine only through a filter:
no folder of this computer can be mounted into a job, no job can be privileged or use the computer's network. The runner
program has a network of its own too: it reaches the internet and your local network, but no service of this computer. Volumes,
the tool cache among them, belong to one repository and are not shared with another. A secret
goes into memory for that run and never onto a command line, after you said yes; the workflow you run can read it and send it
anywhere. While a job runs, Podman holds what the job was given in its own database, and the job's container is removed when
the run ends. `--secret` is for GitHub workflows only: gitlab-ci-local puts every variable on a command line, where other
programs can read it, so it is refused with a GitLab pipeline. The first GitHub run downloads a runner image of about 600 MB; GitHub's own are about 17 GB, so a
job may miss a tool there. act does not do `concurrency`, `permissions` or OpenID Connect, and says so.

Services and actions that come as a ready image (`docker://`) work. No image is built: an action with a Dockerfile is refused,
because a `RUN --network=host` line in it would put the build on this computer's network. Anything that needs the Docker
socket inside a job does not work either.

## A name instead of a port

```bash
ame dev names on                # once: port 443 of this computer alone, which asks an administrator
ame dev name shop 5174          # https://shop.localhost leads to your server on port 5174
ame vault tls trust browsers on # once: your browser trusts the certificate
ame dev names                   # what is registered
ame dev name remove shop
```

The certificate comes from the [Vault](vault-secrets.md)'s own authority, which asks you once when you register a name and
once a session when the first page is opened; its key stays in memory. Nothing outside this computer can reach it.
WebSockets work. One account holds the names at a time. Some programs, Go's among them, do not resolve `shop.localhost`:
use `localhost:5174` there.

## Open your website on your phone

```bash
ame dev share 5174              # until you press Enter
```

While you build a website, open it on your phone: the port your server listens on is forwarded to your network for as long as
the command runs. With one paired phone connected
([Phone](phone.md)), only that phone is let in, and the link is sent to it; `--network` lets any device of the network in.
A QR code shows the link. The firewall asks an administrator, and closes when the command ends, however it ends, or when
the network changes. It is plain HTTP: your phone does not trust this computer's certificates. Django needs the address in
`ALLOWED_HOSTS`, Next.js in `allowedDevOrigins`; the command says so when it sees them.

See also: [Developer mode](developer.md), [Databases and ports](dev-services.md).
