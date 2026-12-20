# host-stats

A small [Tern](https://stencil.so/tern) widget that shows the CPU, GPU, RAM and
disk usage of the machine a session is running on.

```
thinkpad · CPU 4% · GPU 28% · iGPU 9% · RAM 23% · Disk 26%
```

- Hostname prefix (clipped to 20 characters) so local and remote sessions are
  easy to tell apart.
- One line in the widget bar; hover it for a card with per-metric meters and
  details (GPU model, VRAM, temperature, RAM and disk totals).
- Host-half plugin only: it follows Tern's host of the focused pane, so a
  remote session shows the remote machine's numbers instead of the local one.
- Amber at 80% and red at 95% when any metric reaches it.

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

After installing, place the widget from the palette: **Edit widgets… → Host
stats** (also available in Settings › Appearance). A plugin only offers a
widget; Tern keeps the bar's placement.

For plugin development, link the checkout instead so edits reload on save:

```sh
tern plugin link ~/Projects/l3aro/tern-stats
tern plugin list                  # should show host-stats ready
tern plugin reload host-stats
```

## Remote hosts

The plugin is a host-half plugin (`host.luau`). Each machine's Tern session
daemon samples its own `/proc`, `/sys`, `nvidia-smi` and DRM fdinfo, then
offers the widget to every window attached to that host. When a host offers a
widget, a window shows the version from the host of its focused pane, so
switching to a session on another host switches the numbers.

Install the plugin on **every** machine whose sessions you want stats for:

- on the local machine, for local sessions;
- on each remote host, in a Tern pane on that host, so its daemon loads it.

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
