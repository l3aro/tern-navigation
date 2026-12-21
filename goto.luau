--!strict
-- Go to pane modal: lists every pane of the window's sessions, with agent
-- status, search and a/b/w/i/d filters. Keyed UI bundle driven by window.luau.
local kit: any = tern.kit
local view = kit.view()

local FILTERS = {
	{ id = "a", label = "All", key = "a" },
	{ id = "b", label = "Blocked", key = "b" },
	{ id = "w", label = "Working", key = "w" },
	{ id = "i", label = "Idle", key = "i" },
	{ id = "d", label = "Done", key = "d" },
}
local STATUS_FILTER = { blocked = "b", working = "w", idle = "i", done = "d" }
local FILTER_NAME = { a = "all", b = "blocked", w = "working", i = "idle", d = "done" }

local KEYMAP = {
	up = "up",
	down = "down",
	["k"] = "up",
	["j"] = "down",
	left = "prev-session",
	right = "next-session",
	["h"] = "prev-session",
	["l"] = "next-session",
	["a"] = "all",
	["b"] = "blocked",
	["w"] = "working",
	["i"] = "idle",
	["d"] = "done",
	["/"] = "search",
	enter = "open",
	escape = "escape",
}

local model: any = { entries = {} }
local st = {
	query = "",
	filter = "a",
	sel = nil :: string?,
	reveal = false,
	query_gen = 0,
}
local root_key: string? = nil
local input_key: string? = nil
local selected_row_key: string? = nil

local function plural(n: number, word: string): string
	return if n == 1 then "1 " .. word else tostring(n) .. " " .. word .. "s"
end

local function matches(entry: any, terms: { string }): boolean
	if #terms == 0 then
		return true
	end
	local hay = table.concat({
		entry.title or "",
		entry.session_name or "",
		entry.session_host or "",
		entry.tab_label or "",
		entry.cwd or "",
		entry.program or "",
		entry.kind_label or "",
		entry.agent or "",
		entry.status or "",
		entry.status_label or "",
	}, "\n"):lower()
	for _, term in ipairs(terms) do
		if string.find(hay, term, 1, true) == nil then
			return false
		end
	end
	return true
end

local function collect(data: any, state: any): ({ any }, { [string]: number }, number)
	local entries = data.entries or {}
	local terms: { string } = {}
	for term in string.gmatch(string.lower(state.query), "%S+") do
		terms[#terms + 1] = term
	end
	local counts: { [string]: number } = { a = 0, b = 0, w = 0, i = 0, d = 0 }
	local visible: { any } = {}
	for _, entry in ipairs(entries) do
		if matches(entry, terms) then
			counts.a += 1
			local f = entry.status and STATUS_FILTER[entry.status] or nil
			if f then
				counts[f] += 1
			end
			if state.filter == "a" or f == state.filter then
				visible[#visible + 1] = entry
			end
		end
	end
	return visible, counts, #entries
end

local function find_entry(entries: { any }, id: string?): any?
	if id == nil then
		return nil
	end
	for _, entry in ipairs(entries) do
		if entry.id == id then
			return entry
		end
	end
	return nil
end

local function ensure_selection(visible: { any })
	if st.sel ~= nil then
		for _, entry in ipairs(visible) do
			if entry.id == st.sel then
				return
			end
		end
	end
	if #visible > 0 then
		st.sel = visible[1].id
		st.reveal = true
	else
		st.sel = nil
	end
end

local function meta_text(visible: { any }, counts: { [string]: number }, total: number): string
	local shown = #visible
	if shown == total and st.filter == "a" then
		return plural(shown, "pane")
	end
	if st.filter ~= "a" then
		return string.format("%d of %d · %s", shown, total, FILTER_NAME[st.filter])
	end
	return string.format("%d of %d panes", shown, total)
end

local render_now: (any) -> () = nil :: any

local function focus_input(ui: any)
	if input_key then
		ui.focus(input_key)
	end
end

local function close_modal(ui: any)
	ui.send(root_key or "root", "close", "")
end

local function activate(ui: any)
	if st.sel then
		ui.send(root_key or "root", "open", st.sel)
	end
end

local function select_entry(ui: any, id: string)
	if st.sel ~= id then
		st.sel = id
		st.reveal = true
		render_now(ui)
	end
end

local function activate_entry(ui: any, id: string)
	st.sel = id
	ui.send(root_key or "root", "open", id)
end

local function move(ui: any, delta: number)
	local visible = collect(model, st)
	if #visible == 0 then
		return
	end
	local idx = nil
	for i, entry in ipairs(visible) do
		if entry.id == st.sel then
			idx = i
			break
		end
	end
	if idx == nil then
		idx = if delta > 0 then 1 else #visible
	else
		idx = math.clamp(idx + delta, 1, #visible)
	end
	local target = visible[idx]
	if target.id ~= st.sel then
		st.sel = target.id
		st.reveal = true
		render_now(ui)
	end
end

local function jump_session(ui: any, delta: number)
	local visible = collect(model, st)
	if #visible == 0 then
		return
	end
	local order: { any } = {}
	local first_index: { [any]: number } = {}
	local current_session_index = nil
	for i, entry in ipairs(visible) do
		if first_index[entry.session] == nil then
			first_index[entry.session] = i
			order[#order + 1] = entry.session
		end
		if entry.id == st.sel then
			current_session_index = #order
		end
	end
	if current_session_index == nil then
		return
	end
	local target_session_index = math.clamp(current_session_index + delta, 1, #order)
	if target_session_index == current_session_index then
		return
	end
	local start = first_index[order[target_session_index]]
	local target = visible[start]
	if target and target.id ~= st.sel then
		st.sel = target.id
		st.reveal = true
		render_now(ui)
	end
end

local function set_filter(ui: any, id: string)
	if st.filter == id then
		return
	end
	st.filter = id
	render_now(ui)
end

local function handle_action(ui: any, action: string)
	if action == "up" then
		move(ui, -1)
	elseif action == "down" then
		move(ui, 1)
	elseif action == "prev-session" then
		jump_session(ui, -1)
	elseif action == "next-session" then
		jump_session(ui, 1)
	elseif action == "search" then
		focus_input(ui)
	elseif action == "open" then
		activate(ui)
	elseif action == "escape" then
		if st.query ~= "" then
			st.query = ""
			st.query_gen += 1
			render_now(ui)
			if root_key then
				ui.focus(root_key)
			end
		else
			close_modal(ui)
		end
	elseif action == "all" then
		set_filter(ui, "a")
	elseif action == "blocked" then
		set_filter(ui, "b")
	elseif action == "working" then
		set_filter(ui, "w")
	elseif action == "idle" then
		set_filter(ui, "i")
	elseif action == "done" then
		set_filter(ui, "d")
	end
end

local function draw(root: any, data: any)
	local visible, counts, total = collect(data, st)
	ensure_selection(visible)
	local selected_entry = find_entry(visible, st.sel) or find_entry(data.entries or {}, st.sel)

	local top = kit.el(root, "root", "div", {
		class = "goto-root",
		tabindex = "0",
		layer = { tier = "modal", trap = "modal", focus = "root" },
		keys = KEYMAP,
		on = {
			shortcut = function(ui: any, ev: any)
				handle_action(ui, ev.value)
			end,
		},
	})
	root_key = top.key

	kit.el(top, "backdrop", "div", {
		class = "goto-backdrop",
		on = {
			click = function(ui: any)
				close_modal(ui)
			end,
		},
	})

	local card = kit.el(top, "card", "div", {
		class = "goto-card",
		role = "dialog",
		["aria-modal"] = "true",
		["aria-label"] = "Go to pane",
	})

	local head = kit.el(card, "head", "div", { class = "goto-head" })
	local row = kit.el(head, "row", "div", { class = "goto-searchrow" })
	local well = kit.el(row, "search", "div", {
		class = "goto-search",
		on = {
			click = function(ui: any)
				focus_input(ui)
			end,
		},
	})
	kit.el(well, "slash", "span", { class = "goto-slash", text = "/" })
	local field = kit.field(well, "q" .. tostring(st.query_gen), {
		class = "goto-input",
		type = "text",
		value = st.query,
		placeholder = "search sessions, tabs and panes",
		spellcheck = "false",
		autocomplete = "off",
		["aria-label"] = "Search panes",
		debounce = 30,
		on = {
			input = function(ui: any, ev: any)
				if st.query ~= ev.value then
					st.query = ev.value
					render_now(ui)
				end
			end,
			submit = function(ui: any)
				activate(ui)
			end,
		},
	}, false)
	input_key = field.key
	kit.el(row, "count", "span", { class = "goto-count", text = meta_text(visible, counts, total) })

	local filters = kit.el(head, "filters", "div", {
		class = "goto-filters",
		role = "radiogroup",
		["aria-label"] = "Filter by agent status",
	})
	for _, f in ipairs(FILTERS) do
		local active = st.filter == f.id
		local button = kit.el(filters, f.id, "button", {
			type = "button",
			class = if active then "goto-filter on" else "goto-filter",
			role = "radio",
			["aria-checked"] = if active then "true" else "false",
			title = string.format("%s (%s)", f.label, f.key),
			on = {
				click = function(ui: any)
					set_filter(ui, f.id)
				end,
			},
		})
		kit.el(button, "k", "span", { class = "goto-filter-key", text = f.key })
		kit.el(button, "l", "span", { class = "goto-filter-label", text = f.label })
		kit.el(button, "n", "span", { class = "goto-filter-count", text = tostring(counts[f.id] or 0) })
	end

	local body = kit.el(card, "body", "div", {
		class = "goto-body",
		role = "listbox",
		["aria-label"] = "Panes",
	})
	selected_row_key = nil
	if #visible == 0 then
		local empty = kit.el(body, "empty", "div", { class = "goto-empty" })
		kit.el(empty, "t", "div", { class = "goto-empty-title", text = "No panes match" })
		kit.el(empty, "b", "div", {
			class = "goto-empty-body",
			text = if st.query ~= "" then "Try a different search or filter." else "No panes have this agent status.",
		})
	else
		local i = 1
		while i <= #visible do
			local first = visible[i]
			local group_entries = { first }
			local j = i + 1
			while j <= #visible and visible[j].session == first.session do
				group_entries[#group_entries + 1] = visible[j]
				j += 1
			end
			local group = kit.el(body, "s" .. tostring(first.session or "none"), "div", {
				class = "goto-group-wrap",
			})
			local gh = kit.el(group, "head", "div", { class = "goto-group" })
			kit.el(gh, "name", "span", { class = "goto-group-name", text = first.session_name })
			kit.el(gh, "sp", "span", { class = "goto-group-sp" })
			local metas: { string } = {}
			if first.session_current then
				metas[#metas + 1] = "current"
			end
			if first.session_host and first.session_host ~= "" then
				metas[#metas + 1] = first.session_host
			end
			if #metas > 0 then
				kit.el(gh, "meta", "span", {
					class = if first.session_current then "goto-group-meta current" else "goto-group-meta",
					text = table.concat(metas, " · "),
				})
			end
			for _, entry in ipairs(group_entries) do
				local id = entry.id
				local is_sel = id == st.sel
				local row_class = "goto-row"
				if is_sel then
					row_class ..= " sel"
				end
				if entry.focused then
					row_class ..= " foc"
				end
				local row_node = kit.el(group, "p" .. id, "div", {
					class = row_class,
					role = "option",
					["aria-selected"] = if is_sel then "true" else "false",
					["aria-current"] = if entry.focused then "true" else nil,
					["data-status"] = entry.status or "none",
					tabindex = "-1",
					on = {
						click = function(ui: any)
							select_entry(ui, id)
						end,
						dblclick = function(ui: any)
							activate_entry(ui, id)
						end,
					},
				})
				if is_sel then
					selected_row_key = row_node.key
				end
				kit.el(row_node, "dot", "span", { class = "goto-dot", ["aria-hidden"] = "true" })
				kit.el(row_node, "label", "span", { class = "goto-label", text = entry.title, title = entry.title })
				kit.el(row_node, "kind", "span", { class = "goto-kind", text = entry.kind_label })
				kit.el(row_node, "status", "span", { class = "goto-status", text = entry.status_label })
				kit.el(row_node, "tab", "span", { class = "goto-tab", text = entry.tab_label, title = entry.tab_label })
			end
			i = j
		end
	end

	local foot = kit.el(card, "foot", "div", { class = "goto-foot" })
	if selected_entry then
		local detail = kit.el(foot, "detail", "div", { class = "goto-detail" })
		local where = string.format(
			"%s / %s / %s",
			selected_entry.session_name,
			selected_entry.tab_label,
			selected_entry.kind_label
		)
		if selected_entry.focused then
			where ..= " · focused"
		end
		if selected_entry.busy then
			where ..= " · busy"
		end
		kit.el(detail, "where", "span", { class = "goto-where", text = where, title = where })
		if selected_entry.status_label and selected_entry.status_label ~= "" then
			kit.el(detail, "state", "span", { class = "goto-foot-status", text = selected_entry.status_label })
		end
		local cwd = selected_entry.cwd
		if cwd == "" then
			cwd = selected_entry.program
		end
		kit.el(foot, "cwd", "div", { class = "goto-cwd", text = cwd, title = selected_entry.cwd })
	else
		kit.el(foot, "detail", "div", { class = "goto-detail" })
		kit.el(foot, "cwd", "div", { class = "goto-cwd", text = "No pane selected" })
	end
	kit.el(foot, "keys", "div", {
		class = "goto-keys",
		text = "↑↓/j/k rows · ←→/h/l session · / search · enter open · esc close",
	})
end

render_now = function(ui: any)
	selected_row_key = nil
	view.render(ui, "", nil, draw, model)
	if st.reveal and selected_row_key then
		ui.scroll_into_view(selected_row_key, "nearest")
	end
	st.reveal = false
end

return {
	mount = function(ui: any, data: any)
		model = data or { entries = {} }
		st.query = ""
		st.query_gen = 0
		st.filter = "a"
		st.sel = model.selected
		st.reveal = true
		render_now(ui)
		if root_key then
			ui.focus(root_key)
		end
	end,
	update = function(ui: any, data: any)
		model = data or { entries = {} }
		render_now(ui)
	end,
	event = function(ui: any, ev: any)
		view.event(ui, ev)
	end,
	unmount = function()
		view.reset()
		model = { entries = {} }
		st.sel = nil
		root_key = nil
		input_key = nil
		selected_row_key = nil
	end,
}
