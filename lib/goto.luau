-- Pure snapshot helpers for the Go to pane modal. Plain Lua syntax so this
-- module loads both in Tern's Luau VM and in a stock Lua interpreter for tests.
local M = {}

local function is_private_use(cp)
	return (cp >= 0xE000 and cp <= 0xF8FF)
		or (cp >= 0xF0000 and cp <= 0xFFFFD)
		or (cp >= 0x100000 and cp <= 0x10FFFD)
end

-- Decode one UTF-8 code point at byte offset `i`, returning it with the offset
-- after it. Invalid bytes advance by one and return nil.
local function next_codepoint(s, i)
	local b1 = string.byte(s, i)
	if b1 == nil then
		return nil, i + 1
	end
	if b1 < 0x80 then
		return b1, i + 1
	end
	local n, cp
	if b1 >= 0xC2 and b1 <= 0xDF then
		n, cp = 2, b1 - 0xC0
	elseif b1 >= 0xE0 and b1 <= 0xEF then
		n, cp = 3, b1 - 0xE0
	elseif b1 >= 0xF0 and b1 <= 0xF4 then
		n, cp = 4, b1 - 0xF0
	else
		return nil, i + 1
	end
	for k = 1, n - 1 do
		local b = string.byte(s, i + k)
		if b == nil or b < 0x80 or b > 0xBF then
			return nil, i + 1
		end
		cp = cp * 64 + (b - 0x80)
	end
	return cp, i + n
end

--- Basename of a path, with trailing separators ignored.
function M.basename(path)
	if type(path) ~= "string" or path == "" then
		return ""
	end
	path = string.gsub(path, "[\\/]+$", "")
	local name = string.match(path, "[^/\\]+$")
	return name or ""
end

--- A pane title without leading icon glyphs and surrounding whitespace.
function M.clean_title(title)
	if type(title) ~= "string" or title == "" then
		return ""
	end
	local i, n = 1, #title
	while i <= n do
		local cp, next_i = next_codepoint(title, i)
		if cp ~= nil and (is_private_use(cp) or cp == 32 or cp == 9 or cp == 10 or cp == 13) then
			i = next_i
		else
			break
		end
	end
	local out = string.gsub(string.sub(title, i), "%s+$", "")
	return out
end

--- Build the Go to modal model from Tern's session, tab, pane and agent lists.
--- Returns { model = { entries, selected }, index = { [paneIdString] = { pane, session, parked } } }.
function M.build(opts)
	local sessions = opts.sessions or {}
	local tabs = opts.tabs or {}
	local panes = opts.panes or {}
	local hosts = opts.hosts or {}
	local agent_info = opts.agents or {}
	local current_session = opts.current_session
	local focused = opts.focused

	local session_rank, session_by_id = {}, {}
	for i, session in ipairs(sessions) do
		session_rank[session.id] = i
		session_by_id[session.id] = session
	end
	local tab_by_id = {}
	for _, tab in ipairs(tabs) do
		tab_by_id[tab.id] = tab
	end

	local items = {}
	for _, pane in ipairs(panes) do
		local tab = nil
		if pane.tab ~= nil then
			tab = tab_by_id[pane.tab]
		end
		local sid = current_session
		if tab then
			sid = tab.session
		end
		local session = nil
		if sid ~= nil then
			session = session_by_id[sid]
		end
		local info = agent_info[pane.pane]
		local program = M.basename(pane.program or "")
		local kind = pane.kind or ""
		local title = M.clean_title(pane.title or "")
		local tab_label = "parked"
		local tab_position = 0
		if tab then
			if type(tab.name) == "string" and tab.name ~= "" then
				tab_label = tab.name
			else
				tab_label = "Tab " .. tostring(tab.position or 1)
			end
			tab_position = tab.position or 0
		end
		if title == "" then
			if tab and type(tab.name) == "string" and tab.name ~= "" then
				title = tab.name
			elseif M.basename(pane.cwd or "") ~= "" then
				title = M.basename(pane.cwd)
			elseif program ~= "" then
				title = program
			else
				title = "Pane"
			end
		end
		local kind_label
		if info and info.kind then
			kind_label = info.kind
		elseif program ~= "" then
			kind_label = program
		elseif kind ~= "" then
			kind_label = kind
		else
			kind_label = "pane"
		end
		local status = info and info.status or nil
		local status_label = ""
		if status then
			status_label = status
		elseif kind == "terminal" then
			status_label = "shell"
		end
		local host = nil
		if session and session.host ~= nil then
			host = hosts[session.host]
		end
		local host_label = ""
		if host and host.kind ~= "local" then
			host_label = host.name or host.address or ""
		end
		local rank = 1000000
		if sid ~= nil and session_rank[sid] then
			rank = session_rank[sid]
		end
		local entry = {
			id = tostring(pane.pane),
			title = title,
			cwd = pane.cwd or "",
			program = program,
			kind = kind,
			kind_label = kind_label,
			status = status,
			status_label = status_label,
			agent = info and info.kind or nil,
			session = sid,
			session_name = session and session.name or "Session",
			session_host = host_label,
			session_current = session and session.current == true or false,
			tab = tab and tab.id or nil,
			tab_label = tab_label,
			tab_position = tab_position,
			focused = pane.focused == true or (focused ~= nil and pane.pane == focused),
			parked = pane.parked == true,
			busy = pane.busy == true,
		}
		items[#items + 1] = {
			rank = rank,
			has_tab = tab ~= nil,
			tab_position = tab_position,
			pane = pane.pane,
			entry = entry,
		}
	end

	table.sort(items, function(a, b)
		if a.rank ~= b.rank then
			return a.rank < b.rank
		end
		if a.has_tab ~= b.has_tab then
			return a.has_tab
		end
		if a.tab_position ~= b.tab_position then
			return a.tab_position < b.tab_position
		end
		return a.pane < b.pane
	end)

	local entries, index = {}, {}
	for i, item in ipairs(items) do
		entries[i] = item.entry
		index[item.entry.id] = {
			pane = item.pane,
			session = item.entry.session,
			parked = item.entry.parked,
		}
	end

	local selected = nil
	if focused ~= nil then
		selected = tostring(focused)
	end
	return {
		model = {
			entries = entries,
			selected = selected,
		},
		index = index,
	}
end

return M
