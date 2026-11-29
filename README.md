# claude-terminal

An always-on [Claude Code](https://docs.claude.com/en/docs/claude-code) host for the
midgard cluster. `claude remote-control` runs as a server, so the **Claude app's Code
tab** can start sessions here with no PC running; they show up as `meerkat-...`.
[ttyd](https://github.com/tsl0922/ttyd) serves **one shared tmux session** over HTTP
for logins and as a fallback terminal: every browser that connects attaches to the
same terminal, and closing the tab leaves whatever runs there running.

Deployed by midgard's `claude-terminal` Terraform module behind a Tailscale ingress,
with the home directory on a persistent volume so the Claude login and history survive
restarts.

## Image

`ghcr.io/mano1233/claude-terminal:<VERSION>` (arm64 only)

| | |
|---|---|
| Base | `node:22-bookworm-slim` |
| Claude Code | pinned by `CLAUDE_CODE_VERSION` in the Dockerfile, auto-updater off |
| Tools | gh, kubectl (cluster version), helm, terraform, yq, uv/uvx, ttyd; git, ssh, tmux, jq, ripgrep, fd, python3, vim, nano, dig, make. Release binaries are pinned by version and arm64 checksum in the Dockerfile. |
| User | `claude`, uid/gid 1000, home `/home/claude` (mount a volume here) |
| Port | 7681 |

## Configuration

| Env | Required | |
|---|---|---|
| `TTYD_CREDENTIAL` | yes | `user:password` for HTTP basic auth. The container refuses to start without it. |

## Run it locally

```bash
docker run --rm --platform linux/arm64 -p 7681:7681 -e TTYD_CREDENTIAL=me:secret -v claude-home:/home/claude ghcr.io/mano1233/claude-terminal:latest
```

Open http://localhost:7681 and run `claude auth login` once. Within a minute the
`rc` tmux session starts `claude remote-control` and the host appears in the Claude app.

## One-time setup in the pod

Everything below lands on the home volume and survives restarts.

1. **Claude:** `claude auth login`. Remote Control needs this full login; a
   `claude setup-token` token lacks the `user:sessions:claude_code` scope, and the
   loop refuses to start while `CLAUDE_CODE_OAUTH_TOKEN` is set. Expect to log in
   again now and then: Remote Control logins on unattended hosts expire.
2. **Folder trust:** `tmux attach -t rc` once after logging in, and accept the trust
   prompt for `~/work` if it is waiting there. `Ctrl-b d` detaches.
3. **GitHub:** `gh auth login --web`, then `gh auth setup-git` so `git push` uses it.
4. **MCP servers** (`claude mcp add -s user ...`), for example Home Assistant through
   ha-mcp: `claude mcp add -s user ha-mcp -e HOMEASSISTANT_URL=<url> -e HOMEASSISTANT_TOKEN=<token> -- uvx ha-mcp@latest`.

`tmux attach -t rc` shows the Remote Control server's output; `tmux switch -t main`
goes back to the shell.
