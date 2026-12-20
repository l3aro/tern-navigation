--!strict
-- Host half of host-stats: offers one widget with this machine's CPU, GPU,
-- RAM and disk usage. Host halves run in each session daemon, so a window
-- attached to a remote host gets that host's numbers, following the focused
-- pane's host.

local parse = require("./lib/parse")

local FAST_MS = 2000
local GPU_MS = 5000
local DISK_MS = 30000
local DISK_PATH = "/"

local NVIDIA_QUERY = "--query-gpu=name,utilization.gpu,memory.used,memory.total,temperature.gpu"
local NVIDIA_FORMAT = "--format=csv,noheader,nounits"
local NVIDIA_BINS = { "nvidia-smi", "/usr/bin/nvidia-smi", "/usr/local/bin/nvidia-smi" }

type CpuSample = { busy: number, total: number }
type Gpu = {
	name: string,
	util: number?,
	mem_used: number?,
	mem_total: number?,
	temp: number?,
}

local host = ""
local cpu: number? = nil
local prev_cpu: CpuSample? = nil
local ram_pct: number? = nil
local ram_used: number? = nil
local ram_total: number? = nil
local disk_pct: number? = nil
local disk_used: number? = nil
local disk_total: number? = nil
local gpus: { Gpu } = {}

-- "detect": no kind yet; "nvidia"/"amdgpu": sampling it; "none": no supported GPU.
local gpu_kind = "detect"
local gpu_busy = false
local disk_busy = false
local last_gpu = 0
local last_disk = 0

local function read_text(path: string, max_bytes: number?): string?
	local ok, value = pcall(tern.fs.read, path, max_bytes)
	if ok and type(value) == "string" then
		return value
	end
	return nil
end

local function read_int(path: string): number?
	local text = read_text(path, 4096)
	if text == nil then
		return nil
	end
	return tonumber(parse.trim(text))
end

local function read_cpu(): CpuSample?
	local text = read_text("/proc/stat", 65536)
	if text == nil then
		return nil
	end
	return parse.parse_cpu(text)
end

local function sample_host()
	local name = read_text("/proc/sys/kernel/hostname", 256)
	name = if name ~= nil then parse.trim(name) else nil
	if name == nil or name == "" then
		name = tern.getenv("HOSTNAME")
	end
	if name == nil or name == "" then
		name = "host"
	end
	host = name
end

local function sample_cpu()
	local cur = read_cpu()
	local pct = parse.cpu_percent(prev_cpu, cur)
	if pct ~= nil then
		cpu = pct
	end
	if cur ~= nil then
		prev_cpu = cur
	end
end

local function sample_ram()
	local text = read_text("/proc/meminfo", 131072)
	if text == nil then
		return
	end
	local mem = parse.parse_meminfo(text)
	if mem == nil then
		return
	end
	ram_total = mem.total
	ram_used = mem.used
	ram_pct = if mem.total > 0 then 100 * mem.used / mem.total else nil
end

local function sample_disk()
	if disk_busy then
		return
	end
	disk_busy = true
	local started = pcall(tern.process.run, { "df", "-Pk", DISK_PATH }, { timeout_ms = 3000 }, function(res)
		disk_busy = false
		if res.status ~= 0 then
			return
		end
		local disk = parse.parse_df(res.stdout)
		if disk == nil then
			return
		end
		disk_total = disk.total
		disk_used = disk.used
		disk_pct = if disk.total > 0 then 100 * disk.used / disk.total else nil
		tern.chrome.refresh()
	end)
	if not started then
		disk_busy = false
	end
end

local function sample_amdgpu(): { Gpu }
	local found: { Gpu } = {}
	local ok, entries = pcall(tern.fs.list, "/sys/class/drm")
	if not ok then
		return found
	end
	for _, entry in entries do
		if string.match(entry, "^card%d+$") ~= nil then
			local dev = "/sys/class/drm/" .. entry .. "/device"
			local busy = read_int(dev .. "/gpu_busy_percent")
			if busy ~= nil then
				local name = read_text(dev .. "/product_name", 512)
				name = if name ~= nil then parse.trim(name) else nil
				if name == nil or name == "" then
					name = "AMD GPU (" .. entry .. ")"
				end
				local total = read_int(dev .. "/mem_info_vram_total")
				local used = read_int(dev .. "/mem_info_vram_used")
				table.insert(found, {
					name = name,
					util = parse.clamp(busy, 0, 100),
					mem_used = used,
					mem_total = total,
					temp = nil,
				})
			end
		end
	end
	return found
end

local function try_nvidia(index: number, done: (boolean) -> ())
	local bin = NVIDIA_BINS[index]
	if bin == nil then
		done(false)
		return
	end
	local started = pcall(tern.process.run, { bin, NVIDIA_QUERY, NVIDIA_FORMAT }, { timeout_ms = 3000 }, function(res)
		local ok = false
		if res.status == 0 then
			local parsed = parse.parse_nvidia(res.stdout)
			if #parsed > 0 then
				gpus = parsed
				ok = true
			end
		end
		done(ok)
	end)
	if not started then
		try_nvidia(index + 1, done)
	end
end

local function sample_gpu()
	if gpu_busy or gpu_kind == "none" then
		return
	end
	if gpu_kind == "amdgpu" then
		local found = sample_amdgpu()
		if #found > 0 then
			gpus = found
			tern.chrome.refresh()
		end
		return
	end
	local had_nvidia = gpu_kind == "nvidia"
	gpu_busy = true
	try_nvidia(1, function(ok: boolean)
		gpu_busy = false
		if ok then
			gpu_kind = "nvidia"
			tern.chrome.refresh()
			return
		end
		if had_nvidia then
			-- Keep the last NVIDIA reading and try again next interval.
			return
		end
		local amd = sample_amdgpu()
		if #amd > 0 then
			gpu_kind = "amdgpu"
			gpus = amd
		else
			gpu_kind = "none"
			gpus = {}
		end
		tern.chrome.refresh()
	end)
end

local function primary_gpu(): Gpu?
	local best: Gpu? = nil
	for _, gpu in gpus do
		if best == nil then
			best = gpu
		else
			local a = gpu.util or -1
			local b = best.util or -1
			if a > b then
				best = gpu
			end
		end
	end
	return best
end

local function level(value: number?): string?
	if value == nil then
		return nil
	end
	if value >= 95 then
		return "error"
	end
	if value >= 80 then
		return "warn"
	end
	return nil
end

local function fraction(value: number?): number?
	if value == nil then
		return nil
	end
	return parse.clamp(value / 100, 0, 1)
end

local function gpu_text(gpu: Gpu): string
	local parts: { string } = {}
	if gpu.util ~= nil then
		table.insert(parts, parse.percent(gpu.util))
	else
		table.insert(parts, "usage n/a")
	end
	if gpu.mem_total ~= nil and gpu.mem_total > 0 then
		local used = gpu.mem_used or 0
		table.insert(parts, parse.bytes(used) .. " / " .. parse.bytes(gpu.mem_total) .. " VRAM")
	end
	if gpu.temp ~= nil then
		table.insert(parts, string.format("%.0f°C", gpu.temp))
	end
	if gpu.name ~= "" then
		table.insert(parts, parse.clip(gpu.name, 48))
	end
	return table.concat(parts, " · ")
end

local function build_rows(): { any }
	local rows: { any } = {}
	if host ~= "" and host ~= "host" then
		table.insert(rows, { heading = true, text = host })
	end
	table.insert(rows, {
		id = "cpu",
		label = "CPU",
		text = if cpu ~= nil then parse.percent(cpu) else "n/a",
		meter = fraction(cpu),
		tone = level(cpu),
	})
	if #gpus == 0 then
		table.insert(rows, {
			id = "gpu",
			label = "GPU",
			text = "n/a",
			tone = "muted",
		})
	else
		for i, gpu in gpus do
			table.insert(rows, {
				id = "gpu" .. tostring(i),
				label = if #gpus == 1 then "GPU" else "GPU " .. tostring(i),
				text = gpu_text(gpu),
				meter = fraction(gpu.util),
				tone = level(gpu.util),
			})
		end
	end
	table.insert(rows, {
		id = "ram",
		label = "RAM",
		text = if ram_total ~= nil then parse.bytes(ram_used or 0) .. " / " .. parse.bytes(ram_total) else "n/a",
		meter = fraction(ram_pct),
		tone = level(ram_pct),
	})
	table.insert(rows, {
		id = "disk",
		label = "Disk " .. DISK_PATH,
		text = if disk_total ~= nil then parse.bytes(disk_used or 0) .. " / " .. parse.bytes(disk_total) .. " used" else "n/a",
		meter = fraction(disk_pct),
		tone = level(disk_pct),
	})
	return rows
end

local function build_view(): any?
	local gpu = primary_gpu()
	local gpu_util: number? = nil
	if gpu ~= nil then
		gpu_util = gpu.util
	end
	if cpu == nil and gpu_util == nil and ram_pct == nil and disk_pct == nil then
		return nil
	end
	local metrics = "CPU " .. parse.percent(cpu)
		.. " · GPU " .. parse.percent(gpu_util)
		.. " · RAM " .. parse.percent(ram_pct)
		.. " · DISK " .. parse.percent(disk_pct)
	local text = metrics
	if host ~= "" and host ~= "host" then
		text = parse.clip(host, 20) .. " · " .. metrics
	end
	local worst: number? = nil
	local function consider(value: number?)
		if value ~= nil and (worst == nil or value > worst) then
			worst = value
		end
	end
	consider(cpu)
	consider(gpu_util)
	consider(ram_pct)
	consider(disk_pct)
	return {
		text = text,
		icon = "gauge",
		tone = level(worst),
		title = text,
		card = build_rows(),
	}
end

tern.chrome.widget("stats", {
	name = "Host stats",
	description = "CPU, GPU, RAM and disk usage of this host",
	icon = "gauge",
	styles = { "text" },
	render = function()
		return build_view()
	end,
})

local function tick()
	sample_cpu()
	sample_ram()
	local now = tern.now()
	if now - last_gpu >= GPU_MS and not gpu_busy then
		last_gpu = now
		sample_gpu()
	end
	if now - last_disk >= DISK_MS and not disk_busy then
		last_disk = now
		sample_disk()
	end
	tern.chrome.refresh()
	tern.timer(FAST_MS, tick)
end

sample_host()
sample_ram()
prev_cpu = read_cpu()
sample_gpu()
sample_disk()
local started = tern.now()
last_gpu = started
last_disk = started
tern.timer(1000, tick)
