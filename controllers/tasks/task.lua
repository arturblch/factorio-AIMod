Task = {}

function Task:new (o)
  o = o or {}
  setmetatable(o, self)
  self.__index = self
  return o
end

function Task:achieved (arg)
  return false
end

function Task:tick (arg)
end

-- Items this task still wants in the main inventory, as {name = total} (a
-- total like GatherResourceTask's qty, not an amount to add), or nil. Used
-- to tell what may be put away when the inventory is full, and what can be
-- fetched early while waiting. Most tasks need nothing.
function Task:needs (args)
  return nil
end

-- The task is on top and something urgent is put above it (Preempt): it will
-- be ticked again once that is done, from wherever the character is then.
-- What the game keeps of the task meanwhile has to stop: a walking_state or
-- mining_state set by script sticks until it is changed. A task that keeps
-- more (a route to follow) forgets it here.
function Task:interrupt (args)
  args.player.walking_state = {walking = false, direction = defines.direction.north}
  args.player.mining_state = {mining = false}
end

-- The task is taken off the stack without being done (JamTimeout): as an
-- interruption, and a task that gives up on something says so here.
function Task:abort (args)
  self:interrupt(args)
end
