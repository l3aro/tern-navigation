--!strict
-- Window half of tern-navigation: counts omp, Claude and Codex agents across
-- every session this window shows, local and remote, follows their live state,
-- offers the Agents widget, and the Go to pane navigation modal.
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

local function scan_agents(cx: any): ({ any }, { [number]: boolean })
	local list = cx.agents:list()
	local default_kind = default_agent_kind(cx)
	local rows: { any } = {}
	local present: { [number]: boolean } = {}
	for _, agent in list do
		local kind = agents.classify(agent, default_kind)
		if kind ~= nil then
			local pane = agent.pane
			present[pane] = true
			local status = agents.status(agent, done_panes[pane] == true)
			if status ~= nil then
				rows[#rows + 1] = { pane = pane, kind = kind, status = status }
			end
		end
	end
	return rows, present
end

local function build_goto(cx: any, rows: { any }): any
	local agent_info: { [number]: { kind: string, status: string } } = {}
	for _, row in ipairs(rows) do
		agent_info[row.pane] = { kind = row.kind, status = row.status }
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

local function update_goto(cx: any, rows: { any })
	if not goto_open then
		return
	end
	local built = build_goto(cx, rows)
	goto_index = built.index
	tern.ui.update("goto", built.model)
end

local function goto_update(cx: any)
	if not goto_open then
		return
	end
	local rows = scan_agents(cx)
	update_goto(cx, rows)
end

local function refresh(cx: any)
	local rows, present = scan_agents(cx)
	local next_counts = zero_counts()
	for _, row in ipairs(rows) do
		next_counts[row.status] += 1
		next_counts.total += 1
		if row.kind == "omp" then
			next_counts.omp += 1
		elseif row.kind == "claude" then
			next_counts.claude += 1
		elseif row.kind == "codex" then
			next_counts.codex += 1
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
	update_goto(cx, rows)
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
	local parts: { string } = {}
	if c.blocked > 0 then
		table.insert(parts, string.format("%d blocked", c.blocked))
	end
	if c.working > 0 then
		table.insert(parts, string.format("%d working", c.working))
	end
	if c.idle > 0 then
		table.insert(parts, string.format("%d idle", c.idle))
	end
	if c.done > 0 then
		table.insert(parts, string.format("%d done", c.done))
	end
	if c.unknown > 0 then
		table.insert(parts, string.format("%d unknown", c.unknown))
	end
	if #parts == 0 then
		return nil
	end
	local text = table.concat(parts, " · ")
	local tone: string? = nil
	if c.blocked > 0 then
		tone = "warn"
	elseif c.working > 0 then
		tone = "accent"
	elseif c.done > 0 then
		tone = "ok"
	end
	return {
		text = text,
		icon = widget_icon(c),
		tone = tone,
		title = "",
		command = "plugin.tern-navigation.goto",
	}
end

tern.chrome.widget("agents", {
	name = "Agents",
	description = "Blocked, working, idle and done counts of omp, Claude and Codex agents across Tern sessions; click for Go to pane",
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
	local exists = false
	for _, pane in ipairs(cx.session:panes()) do
		if pane.pane == target.pane then
			exists = true
			break
		end
	end
	if not exists then
		return
	end
	if target.session ~= nil then
		local current = cx.sessions:current()
		if current == nil or current.id ~= target.session then
			cx.sessions:switch(target.session)
		end
	end
	-- focus() also takes a parked pane out of its session's deck.
	cx.layout:focus(target.pane)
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
		local rows = scan_agents(cx)
		local built = build_goto(cx, rows)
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
