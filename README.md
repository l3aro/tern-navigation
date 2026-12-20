# host-stats

A small [Tern](https://stencil.so/tern) plugin that shows the CPU, GPU, RAM
and disk usage of the machine a session is running on, counts agent statuses
across every Tern session the window shows, and adds a Go to pane modal.

```
thinkpad · CPU 4% · GPU 28% · iGPU 9% · RAM 23% · Disk 26%
                                        0 blocked · 0 working · 1 idle · 0 done
```

- Hostname prefix (clipped to 20 characters) so local and remote sessions are
  easy to tell apart.
- One line in the widget bar; hover it for a card with per-metric meters and
  details (GPU model, VRAM, temperature, RAM and disk totals).
- Host stats follows Tern's host of the focused pane, so a remote session
  shows the remote machine's numbers instead of the local one.
- Amber at 80% and red at 95% when any metric reaches it.
- **Agents** is a second widget: blocked, working, idle and done counts across
  omp, Claude and Codex agents in the window's sessions, local and remote,
  kept at the right edge of the widget bar. It updates from Tern's agent
  events. Hover it for totals of the agent kinds present and the full status
  breakdown.
- **Go to pane…** (`Alt+G`, or the command palette) opens a modal listing
  every pane in all sessions, local and remote, grouped by session with the
  pane's tab and agent status. `/` searches titles, sessions, tabs and
  directories; `a`/`b`/`w`/`i`/`d` filter by all, blocked, working, idle or
  done; `↑↓`/`j`/`k` move, `←→`/`h`/`l` jump between sessions; `Enter` focuses
  the pane (switching session and unparking it); `Esc` closes.

## Install

Requires a Tern version with host-half widget plugins (developed and tested on
Tern 0.9.61) on Linux.

```sh
tern plugin install github.com/l3aro/tern-stats
```

For a local checkout:

```sh
tern plugin install /path/to/tern-stats
```

After installing, place the widgets from the palette: **Edit widgets… → Host
stats** and **Agents** (also available in Settings › Appearance). A plugin
only offers widgets; Tern keeps the bar's placement. Put **Host stats** first
and **Agents** last to get them at the left and right ends of the bar.

The widget has two halves: `host.luau` measures the machine the panes run on,
and `window.luau` counts agents across the window's sessions. A remote window
loads its window half from the machine showing the window; install or link
the plugin there too for **Agents** to appear.

For plugin development, link the checkout instead so edits reload on save:

```sh
tern plugin link ~/Projects/l3aro/tern-stats
tern plugin list                  # should show host-stats ... window ready
tern plugin reload host-stats
```

## Go to pane

The **Go to pane…** modal (`window.luau`, `goto.luau` and `goto.css`) reads
`cx.sessions:list()`, `cx.session:tabs()`, `cx.session:panes()`,
`cx.hosts:list()` and `cx.agents:list()`, so it lists panes on every attached
host. Agent status uses the same classification as **Agents**; non-agent
panes show their program, `shell` or block kind and are listed under **All**.

While it is open, agent, pane, tab, title and directory events refresh the
list without losing the search query, filter or selection. **Enter** switches
to the pane's session when needed, unparks a parked pane and focuses it. Like
**Agents**, the modal runs in the window half, so it is available in every
window that loads the plugin.

## Remote hosts

**Host stats** runs as a host half (`host.luau`). Each machine's Tern session
daemon samples its own `/proc`, `/sys`, `nvidia-smi` and DRM fdinfo, then
offers the widget to every window attached to that host. When a host offers a
widget, a window shows the version from the host of its focused pane, so
switching to a session on another host switches the numbers.

**Agents** runs as a window half (`window.luau`) on the machine showing the
window. It reads `cx.agents:list()` across the window's sessions, local and
remote, and follows `agent_state`, `agent_finished` and focus events, so the
counts cover the whole Tern window and stay current.

Install the plugin:

- on the machine showing the window, so its window half provides **Agents**;
- on every machine whose sessions you want **Host stats** for: the local
  machine, and each remote host (in a Tern pane there, so its daemon loads it).

The remote daemon loads plugins from that machine's plugins folder, not the
local window's. If a host you switch to does not have the plugin, Tern falls
back to the first attached host that offers the widget, which can show the
wrong machine's numbers — install it on both sides.

Note that stats follow the **Tern host of the pane**, not the target of an
`ssh` command typed inside a local pane. For per-host stats, use Tern Remote
Hosts so the remote machine has its own session host.

## What it shows

| Metric | Widget | Hover card | Source | Refresh |
| --- | --- | --- | --- | --- |
| CPU | `CPU 4%` | percent + meter | `/proc/stat` delta, all cores | 2 s |
| GPU | `GPU 28%` | model, utilization, VRAM, temperature | `nvidia-smi` (NVIDIA), else `gpu_busy_percent` + VRAM sysfs (AMD amdgpu) | 5 s |
| iGPU | `iGPU 9%` | utilization + model | Intel `i915`/`xe` DRM client counters in `/proc/*/fdinfo` | 5 s |
| RAM | `RAM 23%` | used / total + meter | `/proc/meminfo` (`MemTotal`, `MemAvailable`) | 2 s |
| Disk | `Disk 26%` | used / total + meter | `df -Pk /` (root filesystem) | 30 s |
| Agents | `0 blocked · 0 working · 1 idle · 0 done` | per-agent totals and per-status counts | Tern `cx.agents:list()`, omp/Claude/Codex agent blocks and shells running them | live events |

GPU behavior:

- `GPU` is the discrete GPU (NVIDIA, or AMD amdgpu). If several NVIDIA or
  several AMD GPUs are present, the card lists each one and the widget shows
  the highest utilization.
- If there is no discrete GPU but an Intel GPU is detected, Intel is shown as
  `GPU` instead of `iGPU`.
- With both an Intel iGPU and a discrete GPU, the widget shows both
  (`GPU 28% · iGPU 9%`).
- With no supported GPU, the widget shows `GPU —` and the card says `n/a`.

## Requirements and limitations

- **Linux** is required: CPU and RAM come from `/proc`, disk runs `df`, and GPU
  detection reads `/sys/class/drm`.
- **NVIDIA**: `nvidia-smi` in `PATH`, `/usr/bin/nvidia-smi` or
  `/usr/local/bin/nvidia-smi`.
- **AMD**: amdgpu sysfs (`gpu_busy_percent` and VRAM nodes).
- **Intel iGPU**: `i915` or `xe` driver with a DRM render node. Sampling runs a
  small `/bin/sh` + `find`/`sed`/`xargs`/`awk` snapshot of DRM clients every
  5 s. It does not need `intel_gpu_top` or `CAP_PERFMON` (unlike PMU-based
  tools).
- The Intel iGPU reports utilization only — no VRAM, temperature or power.
  The first iGPU reading appears after one 5 s sampling interval.
- Disk usage is for `/` only.
- Refresh intervals and the disk path are currently fixed in `host.luau`.
- **Agents** covers omp, Claude and Codex: Tern agent blocks (including ACP
  chats) and shells running them. Other agent programs are ignored.
- **Go to pane** uses the same agent classification for its status column
  and `b`/`w`/`i`/`d` filters; panes without one of those agents appear under
  **All** (`a`). It also requires the window half (install or link the plugin
  on the machine showing the window).
- Tern's `waiting_input` state is counted as **Blocked**, `working` as
  **Working**, and `idle` as **Idle**. `agent_finished` with result `done`
  counts as **Done** until the pane is focused or the agent starts working
  again. Exited agents are not counted; other states group under `unknown`.
