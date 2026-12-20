-- Pure parsers and formatters for host-stats. Plain Lua syntax so this module
-- loads both in Tern's Luau VM and in a stock Lua interpreter for tests.

local M = {}

function M.trim(s)
	return (string.gsub(s or "", "^%s*(.-)%s*$", "%1"))
end

function M.clamp(n, lo, hi)
	if n < lo then
		return lo
	end
	if n > hi then
		return hi
	end
	return n
end

function M.round(n)
	return math.floor(n + 0.5)
end

function M.clip(s, max)
	if #s <= max then
		return s
	end
	if max <= 1 then
		return string.sub(s, 1, max)
	end
	return string.sub(s, 1, max - 1) .. "…"
end

--- Aggregate jiffies of /proc/stat's first `cpu` line: busy and total, else nil.
function M.parse_cpu(text)
	local line = string.match(text or "", "^cpu%s+([^\n]+)")
	if not line then
		return nil
	end
	local f = {}
	for n in string.gmatch(line, "%d+") do
		f[#f + 1] = tonumber(n)
	end
	if #f < 4 then
		return nil
	end
	local total = 0
	for i = 1, math.min(#f, 8) do -- user..steal; guest time is already inside user
		total = total + f[i]
	end
	local idle = f[4] + (f[5] or 0)
	return { busy = total - idle, total = total }
end

--- CPU percentage between two `parse_cpu` samples, nil when there is no interval.
function M.cpu_percent(prev, cur)
	if not prev or not cur then
		return nil
	end
	local dt = cur.total - prev.total
	if dt <= 0 then
		return nil
	end
	return M.clamp(100 * (cur.busy - prev.busy) / dt, 0, 100)
end

--- Memory in bytes from /proc/meminfo: total, used (total - available), swap.
function M.parse_meminfo(text)
	local kb = {}
	for key, value in string.gmatch(text or "", "(%w+):%s+(%d+)") do
		kb[key] = tonumber(value)
	end
	local total = (kb.MemTotal or 0) * 1024
	if total <= 0 then
		return nil
	end
	local available = kb.MemAvailable
	if available == nil then
		available = (kb.MemFree or 0) + (kb.Buffers or 0) + (kb.Cached or 0) + (kb.SReclaimable or 0)
	end
	available = available * 1024
	local swap_total = (kb.SwapTotal or 0) * 1024
	local swap_free = (kb.SwapFree or 0) * 1024
	return {
		total = total,
		used = math.max(0, total - available),
		swap_total = swap_total,
		swap_used = math.max(0, swap_total - swap_free),
	}
end

--- `df -Pk PATH` output -> used and total bytes from its first data row, else nil.
function M.parse_df(text)
	local first = true
	for line in string.gmatch(text or "", "[^\n]+") do
		if first then
			first = false
		else
			local blocks, used, avail = string.match(line, "^%S+%s+(%d+)%s+(%d+)%s+(%d+)")
			if blocks then
				blocks, used, avail = tonumber(blocks), tonumber(used), tonumber(avail)
				if blocks and blocks > 0 and used and used >= 0 then
					return {
						total = blocks * 1024,
						used = used * 1024,
						avail = (avail or 0) * 1024,
					}
				end
			end
		end
	end
	return nil
end

--- nvidia-smi CSV rows (`name,util,mem.used MiB,mem.total MiB,temp`) -> GPU tables.
--- Missing or `[N/A]` readings become nil instead of dropping the row.
function M.parse_nvidia(text)
	local out = {}
	for line in string.gmatch(text or "", "[^\n]+") do
		local name, util, mem_used, mem_total, temp = string.match(line, "^%s*(.-)%s*,%s*([^,]-)%s*,%s*([^,]-)%s*,%s*([^,]-)%s*,%s*([^,]-)%s*$")
		if name and name ~= "" then
			local used_mib, total_mib = tonumber(mem_used), tonumber(mem_total)
			out[#out + 1] = {
				name = name,
				util = tonumber(util),
				mem_used = used_mib and used_mib * 1048576 or nil,
				mem_total = total_mib and total_mib * 1048576 or nil,
				temp = tonumber(temp),
			}
		end
	end
	return out
end

--- Parse `<client> <busy-ns>` lines emitted by the Intel DRM fdinfo snapshot.
function M.parse_intel_clients(text)
	local clients = {}
	for id, ns in string.gmatch(text or "", "(%S+)%s+(%d+)") do
		local value = tonumber(ns)
		if value ~= nil then
			clients[id] = value
		end
	end
	return clients
end

--- Intel iGPU busy percentage between two client-busy snapshots. New clients
--- have no baseline and are skipped; clients that exited are ignored.
function M.intel_percent(prev, cur, elapsed_ms)
	if prev == nil or cur == nil or elapsed_ms <= 0 then
		return nil
	end
	local busy = 0
	for id, ns in pairs(cur) do
		local before = prev[id]
		if before ~= nil and ns > before then
			busy = busy + (ns - before)
		end
	end
	return M.clamp(100 * busy / (elapsed_ms * 1000000), 0, 100)
end

--- Percent text with no decimal: `51%`, or a dash when there is no sample.
function M.percent(value)
	if value == nil then
		return "—"
	end
	return string.format("%d%%", M.round(M.clamp(value, 0, 100)))
end

--- Human-readable bytes: GiB with one decimal once it reaches 1 GiB, else MiB or KiB.
function M.bytes(n)
	if n == nil then
		return "—"
	end
	local gib = n / 1073741824
	if gib >= 1 then
		return string.format("%.1f GiB", gib)
	end
	local mib = n / 1048576
	if mib >= 1 then
		return string.format("%.0f MiB", mib)
	end
	return string.format("%.0f KiB", n / 1024)
end

return M
