-- Runs long work in coroutines resumed from Ext.Events.Tick, so analysis does not freeze the game.
-- Work calls MaybeYield(); outside a task it is a no-op, so the same code also runs synchronously.

--- Progress reported by a running task
---@class MUTaskProgress
---@field Stage integer
---@field StageCount integer
---@field Done integer
---@field Total integer

---@class MUTask
---@field Co thread
---@field Progress MUTaskProgress
---@field OnProgress fun(progress: MUTaskProgress)|nil
---@field OnComplete fun(...: any)|nil
---@field OnError fun(err: string)|nil

TaskRunner = {}

-- Work time per tick for each task; leaves frame headroom
local DEFAULT_BUDGET_MS = 16
-- Calls to MaybeYield between clock reads
local CHECK_EVERY = 16

---@type MUTask[]
local tasks = {}
---@type MUTask|nil
local currentTask = nil
local deadline = 0
local callsSinceCheck = 0
---@type integer|nil
local tickSubscription = nil

--- Yields the running task when its tick budget is spent, and records progress
---@param stage integer Current stage, starting at 1
---@param stageCount integer Number of stages
---@param done integer Items processed in this stage
---@param total integer Items in this stage
---@return nil
function MaybeYield(stage, stageCount, done, total)
    local task = currentTask
    if not task then return end

    local progress = task.Progress
    progress.Stage, progress.StageCount, progress.Done, progress.Total = stage, stageCount, done, total

    callsSinceCheck = callsSinceCheck + 1
    if callsSinceCheck < CHECK_EVERY then return end
    callsSinceCheck = 0
    -- currentTask is set only while a task coroutine runs, so yielding here is safe
    ---@diagnostic disable-next-line: await-in-sync
    if Ext.Timer.MonotonicTime() >= deadline then coroutine.yield() end
end

---@param task MUTask
---@return nil
local function removeTask(task)
    for i, t in ipairs(tasks) do
        if t == task then
            table.remove(tasks, i)
            break
        end
    end
    if #tasks == 0 and tickSubscription then
        Ext.Events.Tick:Unsubscribe(tickSubscription)
        tickSubscription = nil
    end
end

---@param task MUTask
---@return nil
local function resumeTask(task)
    currentTask = task
    callsSinceCheck = 0
    deadline = Ext.Timer.MonotonicTime() + DEFAULT_BUDGET_MS
    local results = table.pack(coroutine.resume(task.Co))
    currentTask = nil

    if not results[1] then
        removeTask(task)
        local err = debug.traceback(task.Co, tostring(results[2]))
        if task.OnError then
            task.OnError(err)
        else
            MUWarn(0, "Task failed: " .. err)
        end
    elseif coroutine.status(task.Co) == "dead" then
        removeTask(task)
        if task.OnComplete then task.OnComplete(table.unpack(results, 2, results.n)) end
    elseif task.OnProgress then
        task.OnProgress(task.Progress)
    end
end

---@return nil
local function onTick()
    -- Copy, because callbacks may start or finish tasks
    for _, task in ipairs({ table.unpack(tasks) }) do
        resumeTask(task)
    end
end

--- Starts work on the next tick and spreads it over later ticks
---@param work fun(): ...
---@param callbacks { OnProgress: fun(progress: MUTaskProgress)|nil, OnComplete: fun(...: any)|nil, OnError: fun(err: string)|nil }
---@return nil
function TaskRunner.Run(work, callbacks)
    ---@type MUTask
    local task = {
        Co = coroutine.create(work),
        Progress = { Stage = 0, StageCount = 0, Done = 0, Total = 0 },
        OnProgress = callbacks.OnProgress,
        OnComplete = callbacks.OnComplete,
        OnError = callbacks.OnError,
    }
    table.insert(tasks, task)
    if not tickSubscription then tickSubscription = Ext.Events.Tick:Subscribe(onTick) end
end
