-- Pure classification and status helpers for the Agents widget. Plain Lua
-- syntax so this module loads both in Tern's Luau VM and in a stock Lua
-- interpreter for tests.
local M = {}

local OTHER_AGENTS = {
	copilot = true,
	gemini = true,
	["cursor-agent"] = true,
	opencode = true,
	aider = true,
	amp = true,
	goose = true,
	agy = true,
	antigravity = true,
	hermes = true,
}

local SHELLS = {
	bash = true,
	sh = true,
	zsh = true,
	fish = true,
	dash = true,
	ksh = true,
	tcsh = true,
	csh = true,
	nu = true,
	nushell = true,
	pwsh = true,
	powershell = true,
	cmd = true,
}

local WRAPPERS = {
	env = true,
	command = true,
	call = true,
	["&"] = true,
	builtin = true,
	exec = true,
	nohup = true,
	time = true,
	setsid = true,
	sudo = true,
	doas = true,
	nice = true,
	ionice = true,
	stdbuf = true,
	timeout = true,
	npx = true,
	bunx = true,
	pnpm = true,
	yarn = true,
	npm = true,
	node = true,
	bun = true,
	deno = true,
}

local function normalize(name)
	name = string.lower(name)
	name = string.gsub(name, "%.exe$", "")
	name = string.gsub(name, "%.cmd$", "")
	name = string.gsub(name, "%.bat$", "")
	name = string.gsub(name, "%.com$", "")
	name = string.gsub(name, "%.ps1$", "")
	return name
end

local function basename(token)
	token = string.gsub(token, "[\\/]+$", "")
	return normalize(string.match(token, "[^/\\]+$") or token)
end

local function classify_name(name)
	if name == "omp" then
		return "omp"
	end
	if
		name == "claude"
		or name == "claude-code"
		or name == "claude-acp"
		or name == "claude-agent-acp"
		or name == "claude-code-acp"
	then
		return "claude"
	end
	if name == "codex" or name == "codex-acp" then
		return "codex"
	end
	return nil
end

local function classify_path(token)
	local parts = {}
	for part in string.gmatch(token, "[^/\\]+") do
		parts[#parts + 1] = normalize(part)
	end
	if #parts == 0 then
		return nil
	end
	local last = string.gsub(parts[#parts], "%.(js|mjs|cjs)$", "")
	local kind = classify_name(last)
	if kind then
		return kind
	end
	-- Installed agent packages and their binaries: only trust path parts
	-- under node_modules (including node_modules/.bin), so a project
	-- directory named like an agent is not mistaken for one.
	for i, part in ipairs(parts) do
		if part == "node_modules" then
			local j = i + 1
			if parts[j] == ".bin" then
				j = j + 1
			elseif parts[j] and string.sub(parts[j], 1, 1) == "@" then
				j = j + 1
			end
			local pkg = parts[j]
			if pkg then
				local stripped = string.gsub(pkg, "%.(js|mjs|cjs)$", "")
				local pkg_kind = classify_name(stripped)
				if pkg_kind then
					return pkg_kind
				end
			end
		end
	end
	return nil
end

local function tokenize(line)
	local tokens = {}
	local i, n = 1, #line
	while i <= n do
		while i <= n and string.match(string.sub(line, i, i), "%s") do
			i = i + 1
		end
		if i > n then
			break
		end
		local buf = {}
		local quote = nil
		while i <= n do
			local ch = string.sub(line, i, i)
			if quote then
				if ch == quote then
					quote = nil
				else
					buf[#buf + 1] = ch
				end
			elseif ch == '"' or ch == "'" then
				quote = ch
			elseif string.match(ch, "%s") then
				break
			else
				buf[#buf + 1] = ch
			end
			i = i + 1
		end
		tokens[#tokens + 1] = table.concat(buf)
		if i <= n then
			i = i + 1
		end
	end
	return tokens
end

local function is_env_assignment(token)
	return string.match(token, "^[A-Za-z_][A-Za-z0-9_]*=") ~= nil
end

local classify_tokens
local classify_line

local function classify_tern_acp(tokens, start)
	if tokens[start] == "plain" then
		local kind, other = classify_tokens(tokens, start + 1)
		if kind == nil and tokens[start + 1] and tokens[start + 2] == nil then
			local nested_kind, nested_other = classify_line(tokens[start + 1])
			if nested_kind ~= nil then
				return nested_kind, nested_other
			end
		end
		return kind, other
	end
	local acp = nil
	for i = start, #tokens do
		local token = tokens[i]
		if token == "acp" then
			acp = i
			break
		end
		if string.sub(token, 1, 1) ~= "-" then
			return nil, false
		end
	end
	if acp == nil then
		return nil, false
	end
	for i = start, #tokens do
		local token = tokens[i]
		local typed = string.match(token, "^%-%-typed=(.*)$")
		if typed then
			local kind = classify_line(typed)
			if kind == nil then
				kind = classify_name(basename(typed))
			end
			return kind, true
		end
		local agent = string.match(token, "^%-%-agent=(.*)$")
		if agent then
			return classify_name(basename(agent)) or classify_line(agent), true
		end
		if (token == "--typed" or token == "--agent") and tokens[i + 1] then
			local value = tokens[i + 1]
			if token == "--typed" then
				return classify_line(value) or classify_name(basename(value)), true
			end
			return classify_name(basename(value)) or classify_line(value), true
		end
	end
	local value_flags = {
		["--resume"] = true,
		["--fork"] = true,
		["--model"] = true,
		["--effort"] = true,
		["--mode"] = true,
		["--prompt"] = true,
		["--add-dir"] = true,
		["--handoff"] = true,
	}
	local i = acp + 1
	while tokens[i] do
		local token = tokens[i]
		if token == "--" then
			i = i + 1
		elseif string.sub(token, 1, 1) == "-" then
			if value_flags[token] and not string.find(token, "=", 1, true) then
				i = i + 2
			else
				i = i + 1
			end
		else
			return classify_name(basename(token)) or classify_path(token), true
		end
	end
	return nil, true
end

local function skip_flags(tokens, i, value_flags)
	while tokens[i] and string.sub(tokens[i], 1, 1) == "-" do
		local token = tokens[i]
		i = i + 1
		if value_flags and value_flags[token] and tokens[i] then
			i = i + 1
		end
	end
	return i
end

classify_tokens = function(tokens, start)
	local i = start
	while i <= #tokens do
		local token = tokens[i]
		if is_env_assignment(token) then
			i = i + 1
		else
			local name = basename(token)
			if WRAPPERS[name] then
				i = i + 1
				if name == "env" then
					while tokens[i] and (string.sub(tokens[i], 1, 1) == "-" or is_env_assignment(tokens[i])) do
						local flag = tokens[i]
						i = i + 1
						if flag == "-S" or flag == "--split-string" then
							if tokens[i] then
								local kind = classify_line(tokens[i])
								if kind then
									return kind, false
								end
								i = i + 1
							end
						elseif flag == "-u" or flag == "-C" or flag == "--unset" or flag == "--chdir" then
							i = i + 1
						end
					end
				elseif name == "command" or name == "builtin" then
					i = skip_flags(tokens, i)
				elseif name == "npx" or name == "bunx" or name == "pnpm" or name == "yarn" or name == "npm" then
					i = skip_flags(tokens, i, { ["-p"] = true, ["--package"] = true, ["--prefix"] = true, ["-c"] = true, ["--call"] = true })
					if tokens[i] == "dlx" or tokens[i] == "exec" then
						i = skip_flags(tokens, i + 1, { ["-p"] = true, ["--package"] = true, ["--prefix"] = true, ["-c"] = true, ["--call"] = true })
					end
					if tokens[i] then
						local kind = classify_name(basename(tokens[i])) or classify_path(tokens[i])
						if kind then
							return kind, false
						end
						return nil, true
					end
				elseif name == "node" or name == "bun" or name == "deno" then
					i = skip_flags(tokens, i)
					if tokens[i] then
						local kind = classify_path(tokens[i]) or classify_name(basename(tokens[i]))
						if kind then
							return kind, false
						end
						return nil, true
					end
				else
					i = skip_flags(tokens, i, {
						["-u"] = true,
						["-g"] = true,
						["-n"] = true,
						["-c"] = true,
						["-o"] = true,
						["-e"] = true,
						["-i"] = true,
						["-s"] = true,
						["--signal"] = true,
						["-k"] = true,
						["--kill-after"] = true,
					})
					if name == "timeout" and tokens[i] and string.match(tokens[i], "^%d") then
						i = i + 1
					end
				end
			elseif SHELLS[name] then
				local is_cmd = name == "cmd"
				local is_pwsh = name == "powershell" or name == "pwsh"
				for j = i + 1, #tokens do
					local raw = tokens[j]
					local flag = string.lower(raw)
					local is_command = false
					if is_cmd then
						is_command = flag == "/c" or flag == "/k"
					elseif is_pwsh then
						is_command = flag == "-c" or flag == "-command"
					else
						is_command = #raw >= 2
							and string.sub(raw, 1, 1) == "-"
							and string.sub(raw, 2, 2) ~= "-"
							and string.find(raw, "c", 2, true) ~= nil
					end
					if is_command then
						if tokens[j + 1] then
							local kind, other
							if is_cmd or is_pwsh then
								kind, other = classify_tokens(tokens, j + 1)
								if kind == nil then
									-- The quoted command was one token whose inner
									-- quoting was removed by the outer tokenizer.
									local nested_kind, nested_other = classify_line(tokens[j + 1])
									if nested_kind ~= nil then
										kind, other = nested_kind, nested_other
									end
								end
							else
								kind, other = classify_line(tokens[j + 1])
							end
							if kind then
								return kind, false
							end
							return nil, other
						end
						return nil, false
					end
				end
				return nil, false
			else
				local kind = classify_name(name)
				if kind then
					return kind, false
				end
				if name == "tern" then
					return classify_tern_acp(tokens, i + 1)
				end
				return nil, true
			end
		end
	end
	return nil, false
end

local function split_commands(line)
	local segments = {}
	local buf = {}
	local quote = nil
	local function push()
		local segment = table.concat(buf)
		buf = {}
		if string.match(segment, "%S") then
			segments[#segments + 1] = segment
		end
	end
	local i, n = 1, #line
	while i <= n do
		local ch = string.sub(line, i, i)
		if quote then
			buf[#buf + 1] = ch
			if ch == "\\" and quote == '"' and i < n then
				i = i + 1
				buf[#buf + 1] = string.sub(line, i, i)
			elseif ch == quote then
				quote = nil
			end
		elseif ch == '"' or ch == "'" then
			quote = ch
			buf[#buf + 1] = ch
		elseif ch == "\\" and i < n then
			buf[#buf + 1] = ch
			i = i + 1
			buf[#buf + 1] = string.sub(line, i, i)
		elseif ch == ";" or ch == "\n" then
			push()
		elseif ch == "&" or ch == "|" then
			push()
			if string.sub(line, i + 1, i + 1) == ch then
				i = i + 1
			end
		else
			buf[#buf + 1] = ch
		end
		i = i + 1
	end
	push()
	return segments
end

classify_line = function(line)
	local saw_other = false
	for _, segment in ipairs(split_commands(line)) do
		local kind, other = classify_tokens(tokenize(segment), 1)
		if kind then
			return kind, false
		end
		if other then
			saw_other = true
		end
	end
	return nil, saw_other
end

--- Classify a command line as "omp", "claude" or "codex", or nil.
function M.classify_command(line)
	if type(line) ~= "string" or line == "" then
		return nil
	end
	local kind = classify_line(line)
	return kind
end

--- Return "omp", "claude" or "codex" for a Tern agent record, else nil.
--- `default_kind` names the agent a default block runs ("omp" when omitted;
--- false means the configured default is unsupported and must not fall back).
--- `program`, `kind`, `alive`, `running` and `agent_command` are runtime
--- agent-record fields beyond Tern's published AgentBlock type; every read
--- is guarded so the documented `{pane, command, model, cwd, state}` works.
function M.classify(agent, default_kind)
	if type(agent) ~= "table" then
		return nil
	end
	if default_kind == nil then
		default_kind = "omp"
	end
	local explicit_other = false
	if type(agent.program) == "string" and agent.program ~= "" then
		local name = basename(agent.program)
		local kind = classify_name(name)
		if kind then
			return kind
		end
		if OTHER_AGENTS[name] or name == "agent" or not SHELLS[name] then
			explicit_other = true
		end
	end
	for _, field in ipairs({ "command", "agent_command" }) do
		local value = agent[field]
		if type(value) == "string" and value ~= "" then
			local kind, other = classify_line(value)
			if kind then
				return kind
			end
			if other then
				explicit_other = true
			end
		end
	end
	if type(agent.running) == "table" and type(agent.running.line) == "string" and agent.running.line ~= "" then
		local kind, other = classify_line(agent.running.line)
		if kind then
			return kind
		end
		if other then
			explicit_other = true
		end
	end
	-- omp reports its session file itself, so it identifies an omp agent even
	-- when a shell prompt hook makes program/running read as another token
	-- (for example Omarchy's PS0 _omarchy_set_title). Other agents have none.
	if type(agent.omp_session_file) == "string" and agent.omp_session_file ~= "" then
		return "omp"
	end
	if explicit_other then
		return nil
	end
	-- Default agent blocks run through the login shell, so their program is
	-- the shell and they carry model/last_message instead of an explicit
	-- command line. Use the configured default agent when none is known.
	if agent.kind == "agent" and (type(agent.model) == "string" or type(agent.last_message) == "string") then
		if default_kind == false then
			return nil
		end
		return default_kind
	end
	return nil
end

--- Map an agent's state to the widget's status bucket, or nil when exited.
function M.status(agent, done)
	if type(agent) ~= "table" then
		return nil
	end
	if agent.alive == false or agent.state == "exited" then
		return nil
	end
	local state = agent.state
	if state == "waiting_input" then
		return "blocked"
	elseif state == "working" then
		return "working"
	elseif state == "idle" then
		return done and "done" or "idle"
	else
		return "unknown"
	end
end

return M
