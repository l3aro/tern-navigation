-- Plain Lua 5.4 tests for the pure helpers in lib/.
-- Run from the plugin root: lua tests/run.lua
local function find_root()
	local script_dir = (arg[0] or ""):match("^(.*)[/\\][^/\\]+$")
	local candidates = {}
	if script_dir then
		candidates[#candidates + 1] = script_dir .. "/.."
	end
	candidates[#candidates + 1] = "."
	for _, candidate in ipairs(candidates) do
		local probe = io.open(candidate .. "/lib/agents.luau", "r")
		if probe then
			probe:close()
			return candidate
		end
	end
	error("run tests from the plugin root: lua tests/run.lua")
end

local root = find_root()
local agents = dofile(root .. "/lib/agents.luau")
local goto_mod = dofile(root .. "/lib/goto.luau")

local passed, failed = 0, 0

local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
	else
		failed = failed + 1
		print("FAIL " .. name)
		print("  " .. tostring(err))
	end
end

local function eq(actual, expected, label)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label or "value", tostring(expected), tostring(actual)), 2)
	end
end

test("classify_command direct agents", function()
	eq(agents.classify_command("omp"), "omp", "omp")
	eq(agents.classify_command("/usr/local/bin/claude --flag"), "claude", "claude path")
	eq(agents.classify_command("codex.exe"), "codex", "codex.exe")
end)

test("classify_command tern acp and plain", function()
	eq(agents.classify_command("tern acp claude"), "claude", "positional")
	eq(agents.classify_command("tern acp --effort high claude --resume abc"), "claude", "with value flag")
	eq(agents.classify_command("tern acp codex --model gpt"), "codex", "positional before flags")
	eq(agents.classify_command("tern acp --typed=claude --resume x"), "claude", "typed=")
	eq(agents.classify_command("tern acp --agent codex"), "codex", "--agent space")
	eq(agents.classify_command("tern acp --agent=codex"), "codex", "--agent=")
	eq(agents.classify_command("tern acp copilot"), nil, "other acp agent")
	eq(agents.classify_command("tern plain claude"), "claude", "plain")
	eq(agents.classify_command("tern plain 'claude --flag'"), "claude", "plain quoted")
end)

test("classify_command wrappers", function()
	eq(agents.classify_command("env FOO=1 npx claude"), "claude", "env npx")
	eq(agents.classify_command("env -S 'FOO=1 claude'"), "claude", "env -S")
	eq(agents.classify_command("npm exec codex"), "codex", "npm exec")
	eq(agents.classify_command("npx -p @anthropic-ai/claude-code claude"), "claude", "npx -p")
	eq(agents.classify_command("pnpm dlx @openai/codex"), "codex", "pnpm dlx")
	eq(agents.classify_command("timeout -s KILL 5 claude"), "claude", "timeout -s")
	eq(agents.classify_command("timeout 5s codex"), "codex", "timeout duration")
end)

test("classify_command shells", function()
	eq(agents.classify_command("bash -lc claude"), "claude", "bash -lc")
	eq(agents.classify_command("bash -ec claude"), "claude", "bash -ec")
	eq(agents.classify_command("bash -lc 'cd /x && codex'"), "codex", "bash nested compound")
	eq(agents.classify_command("pwsh -Command claude"), "claude", "pwsh -Command")
	eq(agents.classify_command("cmd /c claude"), "claude", "cmd /c")
	eq(agents.classify_command("bash -C claude"), nil, "bash -C is not -c")
end)

test("classify_command compound lines", function()
	eq(agents.classify_command("cd /x && claude"), "claude", "&&")
	eq(agents.classify_command("echo hi; codex"), "codex", "semicolon")
	eq(agents.classify_command("false || claude"), "claude", "||")
	eq(agents.classify_command("echo hi | claude"), "claude", "pipe")
	eq(agents.classify_command("claude & echo done"), "claude", "background")
end)

test("classify_command installed package paths", function()
	eq(agents.classify_command("node /x/node_modules/@anthropic-ai/claude-code/cli.js"), "claude", "scoped claude package")
	eq(agents.classify_command("node /x/node_modules/@openai/codex/bin/codex.js"), "codex", "scoped codex package")
	eq(agents.classify_command("node /x/node_modules/.bin/claude.cmd"), "claude", ".bin")
end)

test("classify_command false positives", function()
	eq(agents.classify_command("node /home/me/omp/server.js"), nil, "project dir named omp")
	eq(agents.classify_command("node /home/me/codex-tools/run.js"), nil, "codex-tools dir")
	eq(agents.classify_command("echo claude"), nil, "echo claude")
	eq(agents.classify_command("tern other"), nil, "other tern command")
end)

test("classify agent records", function()
	eq(agents.classify({ pane = 1, program = "/usr/bin/claude" }, "omp"), "claude", "program")
	eq(agents.classify({ pane = 1, command = "tern acp codex" }, "omp"), "codex", "command")
	eq(agents.classify({ pane = 1, kind = "agent", program = "/bin/bash", model = "gpt" }, "omp"), "omp", "default block")
	eq(agents.classify({ pane = 1, kind = "agent", program = "/bin/bash", model = "gpt" }, false), nil, "unsupported default")
	eq(agents.classify({ pane = 1, kind = "agent", program = "myagent", model = "x" }, "omp"), nil, "unknown program")
	eq(agents.classify({ pane = 1, program = "/bin/bash", running = { line = "cd /x && claude" } }, "omp"), "claude", "running line")
	eq(agents.classify({ pane = 1, program = "copilot" }, "omp"), nil, "known other agent")
	eq(
		agents.classify({
			pane = 1,
			kind = "agent",
			program = "_omarchy_set_title",
			running = { line = "_omarchy_set_title" },
			omp_session_file = "/home/me/.omp/agent/sessions/x.jsonl",
			model = "gpt",
		}, "omp"),
		"omp",
		"omp session file beats shell hook noise"
	)
	eq(
		agents.classify({
			pane = 1,
			kind = "agent",
			program = "/bin/bash",
			running = { line = "_omarchy_set_title" },
			omp_session_file = "/home/me/.omp/agent/sessions/x.jsonl",
		}, false),
		"omp",
		"omp session file keeps omp with unsupported default"
	)
end)

test("agent status buckets", function()
	eq(agents.status({ state = "waiting_input" }, false), "blocked", "blocked")
	eq(agents.status({ state = "working" }, false), "working", "working")
	eq(agents.status({ state = "idle" }, false), "idle", "idle")
	eq(agents.status({ state = "idle" }, true), "done", "done")
	eq(agents.status({ state = "exited" }, false), nil, "exited")
	eq(agents.status({ state = "idle", alive = false }, false), nil, "not alive")
	eq(agents.status({ state = "other" }, false), "unknown", "unknown")
end)

test("goto build orders panes and keeps metadata", function()
	local built = goto_mod.build({
		sessions = {
			{ id = 1, name = "main", host = 0, current = true },
			{ id = 2, name = "work", host = 5, current = false },
		},
		tabs = {
			{ id = 10, session = 1, name = "", position = 1 },
			{ id = 20, session = 2, name = "Build", position = 1 },
		},
		panes = {
			{ pane = 103, title = "deploy", cwd = "/srv/deploy", program = "bash", kind = "terminal", parked = true },
			{ pane = 101, tab = 10, title = "  edit", cwd = "/a/b", program = "nvim", kind = "file" },
			{ pane = 102, tab = 20, title = "", cwd = "/work/app", program = "bash", kind = "terminal" },
			{ pane = 104, tab = 10, title = "edit2", cwd = "/a", program = "claude", kind = "agent" },
		},
		hosts = {
			[0] = { id = 0, name = "local", kind = "local" },
			[5] = { id = 5, name = "build-box", kind = "remote", address = "10.0.0.5" },
		},
		agents = {
			[104] = { kind = "claude", status = "unknown" },
			[103] = { kind = "omp", status = "working" },
		},
		current_session = 1,
		focused = 101,
	})

	local ids = {}
	for _, entry in ipairs(built.model.entries) do
		ids[#ids + 1] = entry.id
	end
	eq(table.concat(ids, ","), "101,104,103,102", "order")
	eq(built.model.selected, "101", "selected")

	local by_id = {}
	for _, entry in ipairs(built.model.entries) do
		by_id[entry.id] = entry
	end
	eq(by_id["101"].title, "edit", "clean title")
	eq(by_id["101"].focused, true, "focused flag")
	eq(by_id["102"].title, "Build", "title falls back to tab name")
	eq(by_id["102"].status_label, "shell", "shell status")
	eq(by_id["102"].session_host, "build-box", "remote host label")
	eq(by_id["102"].session_current, false, "not current session")
	eq(by_id["103"].tab_label, "parked", "parked tab label")
	eq(by_id["103"].parked, true, "parked flag")
	eq(by_id["103"].status_label, "working", "parked agent status")
	eq(by_id["103"].session_current, true, "current session")
	eq(by_id["104"].kind_label, "claude", "agent kind label")
	eq(by_id["104"].status, "unknown", "unknown status kept")
	eq(by_id["104"].status_label, "unknown", "unknown status label")

	eq(built.index["103"].pane, 103, "index pane")
	eq(built.index["103"].session, 1, "index session")
	eq(built.index["103"].parked, true, "index parked")
end)

test("goto build title and host fallbacks", function()
	local built = goto_mod.build({
		sessions = { { id = 1, name = "main", host = 1 } },
		tabs = { { id = 10, session = 1, name = "", position = 2 } },
		panes = {
			{ pane = 1, tab = 10, title = "", cwd = "/x/project", program = "", kind = "terminal" },
			{ pane = 2, cwd = "", program = "", kind = "" },
		},
		hosts = { [1] = { id = 1, name = "remote", kind = "remote" } },
		agents = {},
		current_session = 1,
	})
	local first = built.model.entries[1]
	local second = built.model.entries[2]
	eq(first.title, "project", "cwd title fallback")
	eq(first.tab_label, "Tab 2", "tab label fallback")
	eq(first.kind_label, "terminal", "kind fallback")
	eq(second.title, "Pane", "last title fallback")
	eq(second.kind_label, "pane", "last kind fallback")
	eq(first.session_host, "remote", "host from host map")
end)

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then
	os.exit(1)
end
