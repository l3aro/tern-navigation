--!strict
-- Window half of host-stats: counts omp agents across every session this
-- window shows, local and remote, and follows their live state.

type Counts = {
	blocked: number,
	working: number,
	idle: number,
	done: number,
	unknown: number,
	total: number,
}

local function zero_counts(): Counts
	return { blocked = 0, working = 0, idle = 0, done = 0, unknown = 0, total = 0 }
end

local counts = zero_counts()
local have_counts = false
local done_panes: { [number]: boolean } = {}

local OTHER_AGENTS = {
	claude = true,
	codex = true,
	copilot = true,
	gemini = true,
	["cursor-agent"] = true,
	opencode = true,
	aider = true,
	amp = true,
	goose = true,
	agy = true,
	hermes = true,
}

local function first_name(line: string): string
	local first = string.match(line, "^%s*(%S+)") or ""
	return string.match(first, "([^/\\]+)$") or first
end

local function is_omp(agent: any): boolean
	if type(agent) ~= "table" then
		return false
	end
	for _, field in ipairs({ "program", "command", "agent_command" }) do
		local value = agent[field]
		if type(value) == "string" then
			local name = first_name(value)
			if name == "omp" then
				return true
			end
			if OTHER_AGENTS[name] then
				return false
			end
		end
	end
	if type(agent.running) == "table" and type(agent.running.line) == "string" then
		local name = first_name(agent.running.line)
		if name == "omp" then
			return true
		end
		if OTHER_AGENTS[name] then
			return false
		end
	end
	-- Tern's native omp agent blocks run through the login shell, so their
	-- pane program is `bash`; model/last_message identify them as agents.
	return agent.kind == "agent"
		and (type(agent.model) == "string" or type(agent.last_message) == "string")
end

local function same_counts(a: Counts, b: Counts): boolean
	return a.blocked == b.blocked
		and a.working == b.working
		and a.idle == b.idle
		and a.done == b.done
		and a.unknown == b.unknown
		and a.total == b.total
end

local function refresh(cx: any)
	local agents = cx.agents:list()
	local next_counts = zero_counts()
	local present: { [number]: boolean } = {}
	for _, agent in agents do
		if is_omp(agent) then
			local pane = agent.pane
			present[pane] = true
			local state = agent.state
			local status: string? = nil
			if agent.alive == false or state == "exited" then
				status = nil
			elseif state == "waiting_input" then
				status = "blocked"
			elseif state == "working" then
				status = "working"
			elseif state == "idle" then
				status = if done_panes[pane] then "done" else "idle"
			else
				status = "unknown"
			end
			if status ~= nil then
				next_counts[status] += 1
				next_counts.total += 1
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
	local rows: { any } = {
		{
			id = "summary",
			text = string.format("OMP · %d %s", c.total, if c.total == 1 then "agent" else "agents"),
		},
		{ heading = true, text = "Status" },
		{
			id = "blocked",
			label = "Blocked",
			text = tostring(c.blocked),
			tone = if c.blocked > 0 then "warn" else "muted",
		},
		{
			id = "working",
			label = "Working",
			text = tostring(c.working),
			tone = if c.working > 0 then "accent" else "muted",
		},
		{
			id = "idle",
			label = "Idle",
			text = tostring(c.idle),
			tone = if c.idle > 0 then nil else "muted",
		},
		{
			id = "done",
			label = "Done",
			text = tostring(c.done),
			tone = if c.done > 0 then "ok" else "muted",
		},
	}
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
		icon = "app-omp",
		tone = tone,
		title = "OMP agents · " .. text,
		card = rows,
	}
end

tern.chrome.widget("agents", {
	name = "Agents",
	description = "OMP agent status counts across Tern sessions",
	icon = "app-omp",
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
