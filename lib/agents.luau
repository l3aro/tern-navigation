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
	for part in string.gmatch(token, "[^/\\]+") do
		local kind = classify_name(normalize(part))
		if kind then
			return kind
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

local function classify_tern_acp(tokens, start)
	local has_acp = false
	for i = start, #tokens do
		if tokens[i] == "acp" then
			has_acp = true
			break
		end
		if string.sub(tokens[i], 1, 1) ~= "-" then
			break
		end
	end
	if not has_acp then
		return nil, false
	end
	for i = start, #tokens do
		local token = tokens[i]
		local value = string.match(token, "^%-%-typed=(.+)$") or string.match(token, "^%-%-agent=(.+)$")
		if value then
			return classify_name(basename(value)), true
		end
		if (token == "--typed" or token == "--agent") and tokens[i + 1] then
			return classify_name(basename(tokens[i + 1])), true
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

local classify_line

local function classify_tokens(tokens, start)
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
						if flag == "-u" or flag == "-C" or flag == "-S" or flag == "--unset" or flag == "--chdir" then
							i = i + 1
						end
					end
				elseif name == "command" or name == "builtin" then
					i = skip_flags(tokens, i)
				elseif name == "npx" or name == "bunx" or name == "pnpm" or name == "yarn" or name == "npm" then
					i = skip_flags(tokens, i)
					if tokens[i] == "dlx" or tokens[i] == "exec" then
						i = skip_flags(tokens, i + 1)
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
					i = skip_flags(tokens, i, { ["-u"] = true, ["-g"] = true, ["-n"] = true, ["-c"] = true, ["-o"] = true, ["-e"] = true, ["-i"] = true })
					if name == "timeout" and tokens[i] and string.match(tokens[i], "^%d") then
						i = i + 1
					end
				end
			elseif SHELLS[name] then
				local is_cmd = name == "cmd"
				local is_pwsh = name == "powershell" or name == "pwsh"
				for j = i + 1, #tokens do
					local flag = string.lower(tokens[j])
					local is_command = flag == "-c" or flag == "-lc" or flag == "-ic" or flag == "-command"
					if is_cmd and (flag == "/c" or flag == "/k") then
						is_command = true
					end
					if is_command then
						if tokens[j + 1] then
							local kind, other
							if is_cmd or is_pwsh then
								kind, other = classify_tokens(tokens, j + 1)
								if kind == nil and j + 1 == #tokens then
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

classify_line = function(line)
	return classify_tokens(tokenize(line), 1)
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
function M.classify(agent, default_kind)
	if type(agent) ~= "table" then
		return nil
	end
	if default_kind == nil then
		default_kind = "omp"
	end
	local explicit_other = false
	if type(agent.program) == "string" then
		local name = basename(agent.program)
		local kind = classify_name(name)
		if kind then
			return kind
		end
		if OTHER_AGENTS[name] or name == "agent" then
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
