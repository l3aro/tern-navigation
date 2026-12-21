# tern-navigation

A small [Tern](https://stencil.so/tern) plugin that counts agent statuses
across every Tern session a window shows and adds a Go to pane navigation
modal.

```
1 idle
```

- **Agents** widget: blocked, working, idle and done counts across omp, Claude
  and Codex agents in the window's sessions, local and remote. Only statuses
  with at least one agent are shown (`1 working · 4 idle`), and the widget
  hides when no agents are present. It updates from Tern's agent events. Click
  it to open **Go to pane**, the same action as `Alt+G`.
- **Go to pane…** (`Alt+G`, or the command palette) opens a modal listing
  every pane in all sessions, local and remote, grouped by session with the
  pane's tab and agent status. `/` searches titles, sessions, tabs and
  directories; `a`/`b`/`w`/`i`/`d` filter by all, blocked, working, idle or
  done; `↑↓`/`j`/`k` move, `←→`/`h`/`l` jump between sessions; `Enter` focuses
  the pane (switching session and unparking it); `Esc` closes.

## Install

Requires a Tern version with plugin widgets and UI bundles (developed on Tern
0.9.61; tested on Tern 1.0.0 on Windows). Works on Linux and Windows.

```sh
tern plugin install github.com/l3aro/tern-navigation
```

For a local checkout:

```sh
tern plugin install /path/to/tern-navigation
```

After installing, place the widget from the palette: **Edit widgets… → Agents**
(also available in Settings › Appearance). A plugin only offers widgets; Tern
keeps the bar's placement. Put **Agents** last to get it at the right end of
the bar.

For plugin development, link the checkout instead so edits reload on save:

```sh
tern plugin link ~/Projects/l3aro/tern-navigation
tern plugin list                  # should show tern-navigation ... window ready
tern plugin reload tern-navigation
```

## Agents widget

The widget reads `cx.agents:list()` across the window's sessions, local and
remote, and follows Tern's `agent_state`, `agent_finished`, focus and pane
events, so the counts cover the whole Tern window and stay current. Statuses
with zero agents are omitted; when no agents are present the widget renders
nothing.

Its click action is `plugin.tern-navigation.goto`: clicking the widget opens
**Go to pane**, the same command as `Alt+G`. There is no hover card; the
widget only acts on click.

## Go to pane

The **Go to pane…** modal (`window.luau`, `goto.luau` and `goto.css`) reads
`cx.sessions:list()`, `cx.session:tabs()`, `cx.session:panes()`,
`cx.hosts:list()` and `cx.agents:list()`, so it lists panes on every attached
host. Agent status uses the same classification as **Agents**; non-agent
panes show their program, `shell` or block kind and are listed under **All**.

While it is open, agent, pane, tab, title and directory events refresh the
list without losing the search query, filter or selection. **Enter** switches
to the pane's session when needed, unparks a parked pane and focuses it.

## Remote hosts

Both the widget and the modal run in the window half (`window.luau`) on the
machine showing the window. They read `cx.agents:list()` and the session,
tab, pane and host lists across the window's sessions, local and remote, so
remote panes appear with their agent status without installing the plugin on
the remote host. Install it on the machine showing the window only.

## Requirements and limitations

- **Window half only**: no host half, no background samplers or processes. The
  plugin is available in every Tern window that loads it, on Linux and
  Windows.
- **Agents** covers omp, Claude and Codex: Tern agent blocks (including ACP
  chats) and shells running them. On Windows, `.exe`, `.cmd`, `.bat`, `.com`
  and `.ps1` suffixes are recognized, along with PowerShell `-Command`/`-c`/
  `pwsh`, `cmd /c`/`/k`, `&` and `call` launchers, and the npm/npx/pnpm/yarn
  wrappers. Other agent programs are ignored.
- **Go to pane** uses the same agent classification for its status column
  and `b`/`w`/`i`/`d` filters; panes without one of those agents appear under
  **All** (`a`). Agents in an `unknown` state are listed with that status
  under **All**.
- Tern's `waiting_input` state is counted as **Blocked**, `working` as
  **Working**, and `idle` as **Idle**. `agent_finished` with result `done`
  counts as **Done** until the pane is focused or the agent starts working
  again. Exited agents are not counted; other states group under `unknown`.

## Tests

The pure snapshot helpers in `lib/` run under stock Lua 5.4:

```sh
lua tests/run.lua
```

## Migration from host-stats

This plugin was previously `host-stats`; host CPU/GPU/RAM/disk sampling was
removed in favour of Tern's built-in widgets. The widget id is now
`tern-navigation/agents` and the click/command action is
`plugin.tern-navigation.goto`; re-add the widget and update any custom keybind
that named `plugin.host-stats.goto`.
