--!strict
-- Window half of host-stats: counts omp, Claude and Codex agents across every
-- session this window shows, local and remote, and follows their live state.
local agents = require("./lib/agents")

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
		refresh(cx)
	end
end)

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
