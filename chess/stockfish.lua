-- Runs Stockfish, on the machine the block runs on.

local Stockfish = {}

local PATH = (rex.settings or {}).engine

-- Stop waiting for an answer after this many tries of this many seconds.
local MAX_WAITS, WAIT_SECONDS = 100, 0.1

-- `go` is what Stockfish is told about how long to think.
Stockfish.LEVELS = {
  { name = "easy", skill = 0, go = "depth 1" },
  { name = "medium", skill = 4, go = "depth 6" },
  { name = "hard", skill = 12, go = "movetime 700" },
  { name = "max", skill = 20, go = "movetime 2000" },
}

function Stockfish.is_installed() return PATH ~= nil end

function Stockfish.find_level(name)
  for _, level in ipairs(Stockfish.LEVELS) do
    if level.name == name then return level end
  end
end

local function commands(moves, level)
  local position = "position startpos"
  if #moves > 0 then position = position .. " moves " .. table.concat(moves, " ") end
  return "setoption name Skill Level value " .. level.skill .. "\n" .. position .. "\ngo " .. level.go .. "\n"
end

-- Have Stockfish pick the next move after a list of UCI moves. Returns a job
-- at once, which later gets either `move`, in UCI, or `failed`, the reason why
-- not. Set its `cancelled` to stop early.
--
-- This runs in a timer of the plugin's, not the block's, because a block
-- handles no keys or clicks while its own functions wait.
function Stockfish.start(moves, level)
  local job = {}
  rex.after(0, function()
    local output = ""
    local process, err = rex.exec.start({ PATH }, {
      stdin = true,
      stderr = false,
      stdout = function(text) output = output .. text end,
    })
    if not process then
      job.failed = tostring(err)
      return
    end

    process:write(commands(moves, level))
    for _ = 1, MAX_WAITS do
      local exited = process:wait(WAIT_SECONDS)
      job.move = output:match("bestmove (%w+)")
      if job.move or job.cancelled or exited then break end
    end
    process:kill()
    if not job.move then job.failed = "Stockfish didn't answer" end
  end)
  return job
end

return Stockfish
