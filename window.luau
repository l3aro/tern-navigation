--!strict
-- Window half of host-stats: counts omp, Claude and Codex agents across every
-- session this window shows, local and remote, follows their live state, and
-- offers the Go to pane modal.
local agents = require("./lib/agents")
local goto_mod = require("./lib/goto")

type Counts = {
	blocked: number,
	working: number,
	idle: number,
	done: number,
	unknown: number,
	total: number,
	omp: number,
	claude: number,
	codex: number,
}

local function zero_counts(): Counts
	return { blocked = 0, working = 0, idle = 0, done = 0, unknown = 0, total = 0, omp = 0, claude = 0, codex = 0 }
end

local counts = zero_counts()
local have_counts = false
local done_panes: { [number]: boolean } = {}
local goto_open = false
local goto_index: { [string]: any }? = nil

local function same_counts(a: Counts, b: Counts): boolean
	return a.blocked == b.blocked
		and a.working == b.working
		and a.idle == b.idle
		and a.done == b.done
		and a.unknown == b.unknown
		and a.total == b.total
		and a.omp == b.omp
		and a.claude == b.claude
		and a.codex == b.codex
end

local function default_agent_kind(cx: any): any
	local ok, command = pcall(function()
		return cx.settings:get("agents.agent_command")
	end)
	if ok and type(command) == "string" and command ~= "" then
		local kind = agents.classify_command(command)
		return kind or false
	end
	return "omp"
end

local function build_goto(cx: any): any
	local default_kind = default_agent_kind(cx)
	local agent_info: { [number]: { kind: string, status: string } } = {}
	for _, agent in cx.agents:list() do
		local kind = agents.classify(agent, default_kind)
		if kind ~= nil then
			local status = agents.status(agent, done_panes[agent.pane] == true)
			if status == "blocked" or status == "working" or status == "idle" or status == "done" then
				agent_info[agent.pane] = { kind = kind, status = status }
			end
		end
	end
	local hosts: { [number]: any } = {}
	for _, host in cx.hosts:list() do
		hosts[host.id] = host
	end
	local current = cx.sessions:current()
	return goto_mod.build({
		sessions = cx.sessions:list(),
		tabs = cx.session:tabs(),
		panes = cx.session:panes(),
		hosts = hosts,
		agents = agent_info,
		current_session = if current then current.id else nil,
		focused = cx.session:focused(),
	})
end

local function goto_update(cx: any)
	if not goto_open then
		return
	end
	local built = build_goto(cx)
	goto_index = built.index
	tern.ui.update("goto", built.model)
end

local function refresh(cx: any)
	local list = cx.agents:list()
	local default_kind = default_agent_kind(cx)
	local next_counts = zero_counts()
	local present: { [number]: boolean } = {}
	for _, agent in list do
		local kind = agents.classify(agent, default_kind)
		if kind ~= nil then
			local pane = agent.pane
			present[pane] = true
			local status = agents.status(agent, done_panes[pane] == true)
			if status ~= nil then
				next_counts[status] += 1
				next_counts.total += 1
				if kind == "omp" then
					next_counts.omp += 1
				elseif kind == "claude" then
					next_counts.claude += 1
				elseif kind == "codex" then
					next_counts.codex += 1
				end
			end
		end
	end
	for pane in pairs(done_panes) do
		if not present[pane] then
			done_panes[pane] = nil
		end
	end
	if not have_counts or not same_counts(counts, next_counts) then
		counts = next_counts
		have_counts = true
		tern.chrome.refresh()
	end
	goto_update(cx)
end

local function plural(n: number): string
	return if n == 1 then "agent" else "agents"
end

local function widget_icon(c: Counts): string
	local kinds = 0
	local icon = "sparkle"
	if c.omp > 0 then
		kinds += 1
		icon = "app-omp"
	end
	if c.claude > 0 then
		kinds += 1
		icon = "app-claude"
	end
	if c.codex > 0 then
		kinds += 1
		icon = "app-codex"
	end
	return if kinds == 1 then icon else "sparkle"
end

local function build_agents_view(): any?
	if not have_counts then
		return nil
	end
	local c = counts
	local text = string.format(
		"%d blocked · %d working · %d idle · %d done",
		c.blocked,
		c.working,
		c.idle,
		c.done
	)
	if c.unknown > 0 then
		text ..= " · " .. tostring(c.unknown) .. " unknown"
	end
	local tone: string? = nil
	if c.blocked > 0 then
		tone = "warn"
	elseif c.working > 0 then
		tone = "accent"
	elseif c.done > 0 then
		tone = "ok"
	end
	local rows: { any } = {}
	if c.omp > 0 then
		table.insert(rows, {
			id = "summary-omp",
			text = string.format("OMP · %d %s", c.omp, plural(c.omp)),
		})
	end
	if c.claude > 0 then
		table.insert(rows, {
			id = "summary-claude",
			text = string.format("Claude · %d %s", c.claude, plural(c.claude)),
		})
	end
	if c.codex > 0 then
		table.insert(rows, {
			id = "summary-codex",
			text = string.format("Codex · %d %s", c.codex, plural(c.codex)),
		})
	end
	table.insert(rows, { heading = true, text = "Status" })
	table.insert(rows, {
		id = "blocked",
		label = "Blocked",
		text = tostring(c.blocked),
		tone = if c.blocked > 0 then "warn" else "muted",
	})
	table.insert(rows, {
		id = "working",
		label = "Working",
		text = tostring(c.working),
		tone = if c.working > 0 then "accent" else "muted",
	})
	table.insert(rows, {
		id = "idle",
		label = "Idle",
		text = tostring(c.idle),
		tone = if c.idle > 0 then nil else "muted",
	})
	table.insert(rows, {
		id = "done",
		label = "Done",
		text = tostring(c.done),
		tone = if c.done > 0 then "ok" else "muted",
	})
	if c.unknown > 0 then
		table.insert(rows, {
			id = "unknown",
			label = "Unknown",
			text = tostring(c.unknown),
			tone = "warn",
		})
	end
	return {
		text = text,
		icon = widget_icon(c),
		tone = tone,
		title = "Agents · " .. text,
		card = rows,
	}
end

tern.chrome.widget("agents", {
	name = "Agents",
	description = "Blocked, working, idle and done counts of omp, Claude and Codex agents across Tern sessions",
	icon = "sparkle",
	styles = { "text" },
	render = function()
		return build_agents_view()
	end,
})

tern.on("window_start", function(cx)
	refresh(cx)
end)

tern.on("agent_state", function(ev, cx)
	if ev.new == "working" or ev.new == "waiting_input" or ev.new == "exited" then
		done_panes[ev.pane] = nil
	end
	refresh(cx)
end)

tern.on("agent_finished", function(ev, cx)
	done_panes[ev.pane] = ev.result == "done" or nil
	refresh(cx)
end)

tern.on("focus", function(ev, cx)
	if done_panes[ev.pane] then
		done_panes[ev.pane] = nil
	end
	refresh(cx)
end)

for _, name in ipairs({ "pane_created", "tab_created", "tab_closed", "cwd", "title" }) do
	tern.on(name, function(_ev, cx)
		goto_update(cx)
	end)
end

tern.on("pane_closed", function(ev, cx)
	done_panes[ev.pane] = nil
	refresh(cx)
end)

tern.on("session_ended", function(_, cx)
	refresh(cx)
end)

tern.timer(0, function(cx)
	refresh(cx)
end)

local function activate_target(cx: any, target: any)
	if target.session ~= nil then
		local current = cx.sessions:current()
		if current == nil or current.id ~= target.session then
			cx.sessions:switch(target.session)
		end
	end
	if target.parked then
		local ok = cx.layout:unpark(target.pane)
		if ok then
			cx.layout:focus(target.pane)
		end
	else
		cx.layout:focus(target.pane)
	end
	done_panes[target.pane] = nil
end

local function close_goto()
	if not goto_open then
		return
	end
	goto_open = false
	goto_index = nil
	tern.ui.unmount("goto")
end

tern.command({
	id = "goto",
	title = "Go to pane…",
	icon = "list",
	keys = { "alt+g" },
	run = function(cx: any)
		if goto_open then
			close_goto()
			return
		end
		local built = build_goto(cx)
		goto_index = built.index
		tern.ui.mount("goto", {
			ui = "goto",
			slot = "overlay.modal",
			model = built.model,
			event = function(ev: any, ecx: any)
				if ev.ev == "open" then
					local target = goto_index and goto_index[ev.value] or nil
					goto_open = false
					goto_index = nil
					tern.ui.unmount("goto")
					if target then
						activate_target(ecx, target)
					end
				elseif ev.ev == "close" then
					close_goto()
				end
			end,
			closed = function(reason: any, error: any)
				goto_open = false
				goto_index = nil
				if reason == "failed" then
					tern.log.warn("goto modal failed", error or "")
				end
			end,
		})
		goto_open = true
	end,
})
