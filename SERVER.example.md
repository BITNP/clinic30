# Production Server Runbook Template

`SERVER.md` (gitignored, machine-local) is the real runbook. This template is
the committed skeleton: copy it to `SERVER.md` and fill it in from read-only
inspection, so the workspace can be bootstrapped on a new machine without
committing infrastructure details.

Connection values are **not** stored in either file. They live in `.env`
(`SERVER_HOST`, `SERVER_PORT`, `SERVER_USER`, `SERVER_KEY`); load them with
`source ./env.sh && load_env`.

Never record credentials, tokens, `.env` contents, database rows, staff names,
or emails here. Record structure, not secrets.

## Discovery (all read-only)

Rebuild the sections below over `ssh server`. Every command here only reads
state. Replace `<unit>`/`<container>`/`<port>` with the real names once known.

```sh
# Host platform and runtime versions
cat /etc/os-release
podman --version
systemctl --version | head -n 1
id; sudo -n true 2>/dev/null && echo "passwordless sudo" || echo "sudo needs password"

# Pods, containers, images, pull policies
podman pod ps
podman ps --format '{{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
podman image ls --format '{{.Repository}}:{{.Tag}}\t{{.Size}}'

# Quadlets and generated user units
ls -l ~/.config/containers/systemd/
systemctl --user list-units --type=service --state=running --no-pager
systemctl --user cat <unit>.service

# Listening sockets in the host namespace
ss -lntp

# Networks, aliases, and routing
podman network ls
podman network inspect <network> --format '{{range .Containers}}{{.Name}} {{end}}'
podman unshare --rootless-netns ip route
ip route

# Environment variable names only: values are secrets
for c in $(podman ps --format '{{.Names}}'); do
  echo "== $c"
  podman inspect "$c" --format '{{range .Config.Env}}{{println .}}{{end}}' | cut -d= -f1
done

# Health checks and recent logs
podman exec <container> wget -qO- http://127.0.0.1:<port>/healthz
podman logs --tail 20 <container>
```

Prefer `cut -d= -f1` over dumping `Config.Env`, and never `cat` a service's
`.env` or copy its contents into the runbook.

## Sections to record

- **Access**: SSH alias, account, key path, sudo behaviour, host OS and runtime
  versions, and what must not be assumed (for example, no Docker/Compose).
- **Container layout**: where quadlets live, pods and standalone containers,
  the reverse proxy entry point, how routes are declared, and which networks
  and gateways exist, including any cross-network routing that relies on
  default behaviour.
- **Reverse proxy map**: hostname -> serving unit. Record what the proxy
  configuration shows, not guesses; mark unrouted names explicitly.
- **Application stack**: units in the main pod, images and tags, volumes and
  data paths, pull policy, restart policy, and health-check commands.
- **Messaging path**: chat client and gateway units, network aliases, published
  ports, where their configuration lives, and which direction calls flow.
- **Operations**: status/log/restart commands, restart ordering, config-change
  procedure, image-transfer procedure, and anything that requires approval.
- **Known risks and open issues**: exposed ports, missing backups, stale units,
  and dependencies on undocumented behaviour.

## Maintenance

Regenerate the affected sections after any quadlet, network, image, or
deployment change. Re-verify the pod/container/port tables at the start of a
server task instead of trusting a stale `SERVER.md`.
