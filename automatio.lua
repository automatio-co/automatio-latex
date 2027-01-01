#!/usr/bin/env texlua
-- automatio.lua: asks the questions of a LaTeX document that uses the package automatio
-- Copyright 2027 Automatio. LaTeX Project Public License 1.3c or later.
local VERSION = "1.0.0"
local HELP = [[
Usage: texlua automatio.lua [options] <document>

Reads the questions that LaTeX wrote to <document>.amq, asks those that have no answer yet at automatio.ai and writes
the answers to <document>.ama. Run LaTeX again afterwards. Needs curl.

  --again     ask all questions of the document once more
  --max <n>   ask at most n questions (20)
  --help      show this text
  --version   show the version

The API key comes from the environment variable AUTOMATIO_API_KEY or from the file automatio-key.txt in your home
folder. Each new question uses credits of your Automatio account.
]]

local socket = require("socket")
local server = os.getenv("AUTOMATIO_URL") or "https://automatio.ai" -- another address only for tests
local POLL, WAIT = 4, 300

local function say(text) io.stderr:write("automatio: ", text, "\n") end
local function stop(text) say(text) os.exit(1) end

local function read(name)
  local file = io.open(name, "rb")
  if not file then return nil end
  local text = file:read("*a")
  file:close()
  return (text:gsub("\r\n", "\n"))
end

local function write(name, text)
  local file, problem = io.open(name, "wb")
  if not file then stop("cannot write " .. problem) end
  file:write(text)
  file:close()
end

-- JSON ------------------------------------------------------------------------------------------------------------

local null = {}

local function decode(text)
  local at = 1
  local value
  local function wrong() error("not JSON at character " .. at, 0) end
  local function skip() at = text:find("[^ \t\r\n]", at) or #text + 1 end
  local short = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }
  local function str()
    local out = {}
    at = at + 1
    while true do
      local from, to = text:find('^[^"\\]+', at)
      if from then out[#out + 1] = text:sub(from, to) at = to + 1 end
      local c = text:sub(at, at)
      if c == '"' then at = at + 1 return table.concat(out) end
      if c ~= "\\" then wrong() end
      c = text:sub(at + 1, at + 1)
      if c == "u" then
        local code = tonumber(text:match("^%x%x%x%x", at + 2) or wrong(), 16)
        at = at + 6
        if code >= 0xD800 and code < 0xDC00 then
          local low = tonumber(text:match("^\\u(%x%x%x%x)", at) or wrong(), 16)
          code = 0x10000 + (code - 0xD800) * 0x400 + low - 0xDC00
          at = at + 6
        end
        out[#out + 1] = utf8.char(code)
      else
        out[#out + 1] = short[c] or c
        at = at + 2
      end
    end
  end
  function value(depth)
    if depth > 100 then wrong() end
    skip()
    local c = text:sub(at, at)
    if c == '"' then return str() end
    if c == "{" or c == "[" then
      local out, close = {}, c == "{" and "}" or "]"
      at = at + 1
      skip()
      if text:sub(at, at) == close then at = at + 1 return out end
      while true do
        if close == "}" then
          skip()
          if text:sub(at, at) ~= '"' then wrong() end
          local name = str()
          skip()
          if text:sub(at, at) ~= ":" then wrong() end
          at = at + 1
          out[name] = value(depth + 1)
        else
          out[#out + 1] = value(depth + 1)
        end
        skip()
        c = text:sub(at, at)
        at = at + 1
        if c == close then return out end
        if c ~= "," then wrong() end
      end
    end
    for word, meaning in pairs({ ["true"] = true, ["false"] = false, ["null"] = null }) do
      if text:sub(at, at + #word - 1) == word then at = at + #word return meaning end
    end
    local number = text:match("^-?[%d.eE+-]+", at)
    if not number or not tonumber(number) then wrong() end
    at = at + #number
    return { number = number } -- kept as written, so that 2850 does not become 2850.0
  end
  local result = value(0)
  skip()
  if at <= #text then wrong() end
  return result
end

local function encode(text)
  return '"' .. text:gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"'
end

-- automatio.ai ------------------------------------------------------------------------------------------------------

local folder = os.getenv("TMPDIR") or os.getenv("TEMP") or "/tmp"
local stamp = ("%s/automatio-%d-%d"):format(folder:gsub("\\", "/"), os.time(), math.floor(socket.gettime() * 1e6) % 1e6)

-- The key goes to curl through a pipe, never into a file or a command line, where others could read it.
local function call(key, path, body)
  local head, answer, data = stamp .. ".head", stamp .. ".answer", stamp .. ".data"
  local lines = {
    'url = "' .. server .. "/api/v1" .. path .. '"', 'header = "Authorization: Bearer ' .. key .. '"', "silent",
    'user-agent = "automatio-latex/' .. VERSION .. '"', "connect-timeout = 15", "max-time = 60",
    'dump-header = "' .. head .. '"', 'output = "' .. answer .. '"',
  }
  if body then
    write(data, body)
    lines[#lines + 1] = 'header = "Content-Type: application/json"'
    lines[#lines + 1] = 'data-binary = "@' .. data .. '"'
  end
  local curl = io.popen("curl --config -", "w")
  if not curl then stop("curl is missing") end
  curl:write(table.concat(lines, "\n"), "\n")
  curl:close()
  local status
  for code in (read(head) or ""):gmatch("HTTP/[%d.]+ (%d%d%d)") do status = tonumber(code) end
  local text = read(answer) or ""
  os.remove(head) os.remove(answer) os.remove(data)
  if not status then return nil, "no connection to automatio.ai" end
  if status == 401 or status == 403 then stop("the API key was refused") end
  if status == 402 then stop("the Automatio account has no credits left") end
  if status == 429 then return nil, "too many requests, try again later" end
  if status >= 300 then return nil, "automatio.ai answered with " .. status end
  local good, reply = pcall(decode, text)
  if not good then return nil, "an answer of automatio.ai that cannot be read" end
  return reply
end

local function ask(key, goal, number)
  local id = ("latex-%s-%d"):format(number, math.floor(socket.gettime() * 1e6))
  local job, problem = call(key, "/agent", '{"goal":' .. encode(goal) .. ',"idempotencyKey":' .. encode(id) .. "}")
  if not job then return nil, problem end
  local since, misses = os.time(), 0
  while os.time() - since < WAIT do
    socket.sleep(POLL)
    local reply
    reply, problem = call(key, "/agent/" .. tostring(job.jobId))
    if not reply then
      misses = misses + 1
      if misses == 5 then return nil, problem end
    else
      misses = 0
      if reply.status == "completed" and type(reply.result) == "string" and reply.result ~= "" then
        return reply.result, type(reply.creditsSpent) == "table" and reply.creditsSpent.number or "0"
      elseif reply.status ~= "running" then
        return nil, "no answer, the run ended as " .. tostring(reply.status)
      end
    end
  end
  return nil, "no answer after five minutes"
end

-- TeX -------------------------------------------------------------------------------------------------------------

local special = {
  ["\\"] = "\\textbackslash{}", ["{"] = "\\{", ["}"] = "\\}", ["$"] = "\\$", ["&"] = "\\&", ["#"] = "\\#", ["%"] = "\\%",
  ["_"] = "\\_", ["^"] = "\\textasciicircum{}", ["~"] = "\\textasciitilde{}", ["<"] = "\\textless{}", [">"] = "\\textgreater{}",
  ["|"] = "\\textbar{}", ["["] = "{[}", ["]"] = "{]}",
}
-- Characters that models like and that pdfLaTeX or many fonts do not know.
local plain = {
  ["\u{A0}"] = "~", ["\u{202F}"] = "\\,", ["\u{2009}"] = "\\,", ["\u{2011}"] = "-", ["\u{2212}"] = "\\ensuremath{-}",
  ["\u{2192}"] = "\\ensuremath{\\rightarrow}", ["\u{2248}"] = "\\ensuremath{\\approx}", ["\u{2264}"] = "\\ensuremath{\\leq}",
  ["\u{2265}"] = "\\ensuremath{\\geq}", ["\u{200B}"] = "", ["\u{FEFF}"] = "",
}

local function tex(text)
  text = text:gsub("[\\{}$&#%%_%^~<>|%[%]]", special)
  text = text:gsub("[\xC2\xE2\xEF][\x80-\xBF]+", plain)
  -- Straight quotes become pairs, those at the start of a word open.
  text = (" " .. text):gsub('([%s(%[])"', "%1``"):gsub('"', "''"):gsub("([%s(%[])'(%w)", "%1`%2"):sub(2)
  return (text:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s*\n%s*\n%s*", "\\par "):gsub("%s*\n%s*", "\\newline "))
end

local function address(text)
  if type(text) ~= "string" or not text:find("^https?://[^%s\\{}\"<>]+$") then return nil end
  return (text:gsub("[^%w%p\x80-\xFF]", ""):gsub("[\x80-\xFF]", function(c) return ("%%%02X"):format(c:byte()) end)
    :gsub(",", "%%2C"):gsub("[%%#]", "\\%0"))
end

-- What the author typed, without the backslashes LaTeX needs.
local function untex(text) return (text:gsub("\\([%%&$#_{}])", "%1"):gsub("~", " ")) end

local function entry(question, answer, credits)
  local sources = {}
  for _, one in ipairs(type(answer.sources) == "table" and answer.sources or {}) do
    if #sources < 3 then sources[#sources + 1] = address(one) end
  end
  local out = { "%% " .. question.number, "% " .. question.text, ("%% %s credits"):format(credits) }
  local start = ("{%s}{%s}{%s}"):format(question.number, os.date("%Y-%m-%d"), table.concat(sources, ","))
  if not question.columns then
    if type(answer.answer) ~= "string" or answer.answer == "" then return nil end
    out[#out + 1] = "\\AutomatioText" .. start .. "{%"
    out[#out + 1] = tex(answer.answer) .. "}"
    return table.concat(out, "\n")
  end
  if type(answer.rows) ~= "table" or #answer.rows == 0 then return nil end
  local numbers, rows = {}, {}
  for column = 1, question.width do numbers[column] = true end
  for _, row in ipairs(answer.rows) do
    if type(row) ~= "table" or #row ~= question.width then return nil end
    local cells = {}
    for column, cell in ipairs(row) do
      if cell == null then
        cells[column] = ""
      elseif type(cell) == "table" then
        if not cell.number then return nil end
        cells[column] = cell.number
      else
        cells[column] = tex((tostring(cell):gsub("%s+", " ")))
        numbers[column] = false
      end
    end
    rows[#rows + 1] = "  {{" .. table.concat(cells, "}{") .. "}}"
  end
  local spec = {}
  for column = 1, question.width do spec[column] = numbers[column] and "r" or "l" end
  out[1] = "%% " .. question.number
  table.insert(out, 2, "% " .. question.columns)
  out[#out + 1] = "\\AutomatioRows" .. start .. "{" .. table.concat(spec) .. "}{%"
  out[#out + 1] = table.concat(rows, "%\n") .. "}"
  return table.concat(out, "\n")
end

-- The document ------------------------------------------------------------------------------------------------------

local again, most, name = false, 20, nil
local i = 1
while arg[i] do
  local word = arg[i]
  if word == "--help" or word == "-h" then io.write(HELP) os.exit(0)
  elseif word == "--version" then print("automatio.lua " .. VERSION) os.exit(0)
  elseif word == "--again" then again = true
  elseif word == "--max" then i = i + 1 most = tonumber(arg[i]) or stop("--max needs a number")
  elseif word:sub(1, 1) == "-" or name then stop("unknown argument " .. word .. ", see --help")
  else name = word:gsub("%.tex$", "") end
  i = i + 1
end
if not name then io.write(HELP) os.exit(1) end

local text = read(name .. ".amq")
if not text then stop("there is no " .. name .. ".amq. Load the package automatio in the document and run LaTeX first") end
local questions = {}
for line in text:gmatch("[^\n]+") do
  local word, rest = line:match("^(%a+) (.*)$")
  if word == "number" then questions[#questions + 1] = { number = rest }
  elseif word == "columns" then
    questions[#questions].columns = rest
    questions[#questions].width = select(2, rest:gsub(";", "")) + 1
  elseif word == "question" then questions[#questions].text = rest end
end

-- Answers stay as they are, also those somebody corrected by hand.
local order, known = {}, {}
for block in ((read(name .. ".ama") or "") .. "\n\n"):gmatch("(%%%% %x+\n.-)\n\n+") do
  local number = block:match("^%%%% (%x+)")
  order[#order + 1] = number
  known[number] = block
end
local function save()
  local out = { "% Answers for the package automatio. You may correct them here, they are not asked again." }
  for _, number in ipairs(order) do out[#out + 1] = known[number] end
  write(name .. ".ama", table.concat(out, "\n\n") .. "\n")
end

local open = {}
for _, question in ipairs(questions) do
  if again or not known[question.number] then open[#open + 1] = question end
end
if #open == 0 then say("all questions have an answer") os.exit(0) end
if #open > most then stop(("%d questions are open and --max is %d. Nothing was asked"):format(#open, most)) end

local key = os.getenv("AUTOMATIO_API_KEY")
local home = os.getenv("HOME") or os.getenv("USERPROFILE") or "."
if not key or key == "" then key = read(home .. "/automatio-key.txt") end
key = (key or ""):gsub("%s", "")
if key == "" then stop("no API key. Make one at automatio.ai and put it in the file " .. home .. "/automatio-key.txt") end
if key:find('[^%w_.-]') then stop("the API key was refused") end

local failed, spent = 0, 0
for count, question in ipairs(open) do
  say(("question %d of %d: %s"):format(count, #open, question.text))
  local goal = untex(question.text) .. "\n\nAnswer with one JSON object and nothing else: no Markdown, no text around it. "
  if question.columns then
    goal = goal .. '{"rows": [...], "sources": [...]}. Each row is an array of ' .. question.width
      .. " values in the order of these columns: " .. untex(question.columns)
      .. ". Write numbers as JSON numbers without units or separators for thousands. Write null for a value you did not find,"
      .. " never a guess. At most 100 rows."
  else
    goal = goal .. '{"answer": "...", "sources": [...]}. The answer is in the language of the question, plain text of at most'
      .. " 600 characters, without addresses in it."
  end
  goal = goal .. " sources: the addresses of the pages with these facts, at most three."
  local result, credits = ask(key, goal, question.number)
  local block
  if result then
    spent = spent + tonumber(credits)
    local good, answer = pcall(decode, result:match("{.*}") or "")
    block = good and type(answer) == "table" and entry(question, answer, credits)
    if not block then credits = "the answer has not the form that was asked for" end
  end
  if block then
    if not known[question.number] then order[#order + 1] = question.number end
    known[question.number] = block
    save() -- after each answer, so that nothing is lost when the next one fails
  else
    failed = failed + 1
    say("  " .. credits)
  end
end
say(("%d answered, %d failed, %d credits. Now run LaTeX again."):format(#open - failed, failed, spent))
os.exit(failed == 0 and 0 or 1)
