# host-stats

A Tern widget showing CPU, GPU, RAM and disk usage of the machine the focused
session runs on.

```
thinkpad · CPU 4% · GPU 28% · iGPU 9% · RAM 23% · DISK 26%
```

It is a host-half plugin only (`host.luau`): each machine's Tern session daemon
measures its own `/proc`, sysfs and `nvidia-smi`, and offers the widget to every
window attached to that host. A window attached to a remote host shows that
host's widget when a pane there is focused, and your local host's when a local
pane is focused.

Hover the widget for a card with hostname, per-metric meters and details (GPU
model, VRAM, temperature, RAM and disk totals). On a machine with both an
integrated Intel GPU and a discrete GPU, the widget shows both: `GPU` for the
discrete one and `iGPU` for Intel.

## Install

Install it on **every** machine whose sessions you want stats for:

```sh
tern plugin install github.com/l3aro/tern-stats
# or from a local checkout:
tern plugin install /path/to/tern-stats
```

For development, link the checkout so edits reload on save:

```sh
tern plugin link ~/Projects/l3aro/tern-stats
```

On a remote host, run `tern plugin install` in a Tern pane on that host (or
copy the checkout there and install it the same way). The remote daemon loads
its own plugins folder. If a host you switch to does not have the plugin, the
widget bar falls back to the first attached host that offers it, so install it
on both sides before relying on it for remote sessions.

Place the widget from the palette: **Edit widgets… → Host stats** (or the same
editor in Settings › Appearance). A plugin can only offer a widget; Tern keeps
the bar's placement.

## What it reads

| Metric | Source | Refresh |
| --- | --- | --- |
| CPU | `/proc/stat` delta, all cores | 2 s |
| GPU | `nvidia-smi` (NVIDIA), else `gpu_busy_percent` + VRAM sysfs (AMD amdgpu) | 5 s |
| iGPU | Intel `i915`/`xe` DRM client counters from `/proc/*/fdinfo` | 5 s |
| RAM | `/proc/meminfo` (`MemTotal`, `MemAvailable`) | 2 s |
| Disk | `df -Pk /` (uses the root filesystem) | 30 s |

Linux is required for CPU and RAM (`/proc`). On a machine with no supported
GPU the widget shows `GPU —` and the card says `n/a`. The Intel iGPU reports
utilization only (no VRAM, temperature or power), and works without
`CAP_PERFMON` because it reads DRM fdinfo instead of the i915 PMU.

The widget tints amber at 80% and red at 95% when any metric reaches it.
