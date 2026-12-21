# tern-navigation

A small [Tern](https://stencil.so/tern) plugin that counts agent statuses across every Tern session a window shows and adds a **Go to pane** navigation modal.

![Demo of the Agents widget and Go to pane modal](assets/0.gif)

## Features

- **Agents widget** — live counts of blocked, working, idle and done agents across omp, Claude and Codex agents in every open session, local and remote. Clicking it opens **Go to pane**.
- **Go to pane…** (`Alt+G`) — a searchable, filterable modal that lists every pane in every session, local and remote, with its tab and agent status. Press `Enter` to focus the pane, switching session or unparking it when needed.
- **Window half only** — no host-side component, background samplers or processes. Remote panes work because the plugin runs where the window is shown.

## Agents widget

<img src="assets/1.png" alt="Agents widget showing 2 idle · 1 done" width="221">

The widget reads `cx.agents:list()` across the window's sessions (local and remote) and follows Tern's `agent_state`, `agent_finished`, focus and pane events, so counts stay current for the whole window.

- Only statuses with at least one agent are shown, e.g. `2 idle · 1 done`.
- The widget renders nothing when no agents are present.
- Clicking the widget opens **Go to pane** — the same action as `Alt+G` (`plugin.tern-navigation.goto`).
- There is no hover card; the widget acts only on click.

## Go to pane

Press `Alt+G` (or run **Go to pane…** from the command palette) to open the modal. It reads `cx.sessions:list()`, `cx.session:tabs()`, `cx.session:panes()`, `cx.hosts:list()` and `cx.agents:list()`, and lists panes from every attached host, grouped by session.

<img src="assets/2.png" alt="Go to pane modal listing all panes grouped by session">

Panes without an omp, Claude or Codex agent show their program, `shell` or block kind and appear under **All**. While the modal is open, agent, pane, tab, title and directory events refresh the list without losing the search query, filter or selection.

<img src="assets/3.png" alt="Go to pane modal filtered to Done agents">

### Keys

| Key | Action |
| --- | --- |
| `/` | Search titles, sessions, tabs, directories, programs and statuses |
| `a` / `b` / `w` / `i` / `d` | Filter: All, Blocked, Working, Idle, Done |
| `↑` `↓` / `j` `k` | Move between panes |
| `←` `→` / `h` `l` | Jump between sessions |
| `Enter` | Focus the pane (switches session and unparks it if needed) |
| `Esc` | Close the modal |

## Install

Requires a Tern version with plugin widgets and UI bundles (developed on Tern 0.9.61; tested on Tern 1.0.0 on Windows). Works on Linux and Windows.

```sh
tern plugin install github.com/l3aro/tern-navigation
```

For a local checkout:

```sh
tern plugin install /path/to/tern-navigation
```

After installing, add the widget from the palette: **Edit widgets… → Agents** (also available in **Settings › Appearance**). A plugin only offers widgets; Tern keeps the bar's placement. Put **Agents** last to show it at the right end of the bar.

## Development

Link the checkout so edits reload on save:

```sh
tern plugin link ~/Projects/l3aro/tern-navigation
tern plugin list                  # should show tern-navigation ... window ready
tern plugin reload tern-navigation
```

The pure snapshot helpers in `lib/` run under stock Lua 5.4:

```sh
lua tests/run.lua
```

## Remote hosts

Both the widget and the modal run in the window half (`window.luau`) on the machine showing the window. They read `cx.agents:list()` and the session, tab, pane and host lists across the window's sessions, local and remote, so remote panes appear with their agent status without installing the plugin on the remote host. Install it on the machine showing the window only.

## Requirements and limitations

- **Window half only**: no host half, no background samplers or processes. The plugin is available in every Tern window that loads it, on Linux and Windows.
- **Agent coverage**: **Agents** covers omp, Claude and Codex: Tern agent blocks (including ACP chats) and shells running them. On Windows, `.exe`, `.cmd`, `.bat`, `.com` and `.ps1` suffixes are recognized, along with PowerShell `-Command`/`-c`/`pwsh`, `cmd /c`/`/k`, `&` and `call` launchers, and the npm/npx/pnpm/yarn wrappers. Other agent programs are ignored.
- **Status mapping**:
  - Tern's `waiting_input` counts as **Blocked**.
  - `working` counts as **Working**; `idle` as **Idle**.
  - `agent_finished` with result `done` counts as **Done** until the pane is focused or the agent starts working again.
  - Exited agents are not counted; other states group as **unknown** and appear under **All** only.
- **Go to pane** uses the same agent classification for its status column and `b`/`w`/`i`/`d` filters; panes without one of those agents appear under **All** (`a`).

## Migration from host-stats

This plugin was previously `host-stats`; host CPU/GPU/RAM/disk sampling was removed in favour of Tern's built-in widgets. The widget id is now `tern-navigation/agents` and the click/command action is `plugin.tern-navigation.goto`; re-add the widget and update any custom keybind that named `plugin.host-stats.goto`.
