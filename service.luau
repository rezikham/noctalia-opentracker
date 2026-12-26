--!nonstrict
-- OpenTracker poller: runs `opentracker fetch <provider>` for each selected
-- provider and publishes a plain-data snapshot for the widget/panel entries.

local inflight = {}
local snapshot = {}
local fetchedAt = 0

local function selectedProviders()
    local list = noctalia.getConfig("providers")
    if type(list) ~= "table" or #list == 0 then
        return { "opencode-go", "codex", "antigravity" }
    end
    return list
end

local function makeWindow(key, label, u)
    if type(u) ~= "table" then
        return nil
    end
    local used = tonumber(u.usedPercent)
    if used == nil then
        return nil
    end
    return { key = key, label = label, used = used, resetsAt = u.resetsAt }
end

local function addWindow(list, key, label, u)
    local w = makeWindow(key, label, u)
    if w then
        table.insert(list, w)
    end
end

local function normalize(p, usage)
    local e = { provider = p, ok = true, windows = {}, fetchedAt = noctalia.nowMs() }
    if p == "opencode-go" then
        addWindow(e.windows, "rolling", "Session", usage.rolling or usage.primary)
        addWindow(e.windows, "weekly", "Weekly", usage.weekly or usage.secondary)
        addWindow(e.windows, "monthly", "Monthly", usage.monthly)
    elseif p == "opencode-zen" then
        local bal = tonumber(usage.balanceDollars)
        if bal == nil and usage.balanceMicroCents ~= nil then
            bal = usage.balanceMicroCents / 100000000
        end
        e.balance = bal
        e.available = tonumber(usage.availableDollars)
    elseif p == "codex" then
        addWindow(e.windows, "primary", "Session", usage.primary)
        addWindow(e.windows, "secondary", "Weekly", usage.secondary)
    elseif p == "claude" then
        addWindow(e.windows, "fiveHour", "5-hour", usage.fiveHour)
        addWindow(e.windows, "sevenDay", "Weekly", usage.sevenDay)
        addWindow(e.windows, "sonnet", "Sonnet", usage.sonnet)
        addWindow(e.windows, "opus", "Opus", usage.opus)
    elseif p == "antigravity" then
        local groups = usage.groups
        if type(groups) == "table" then
            for gi, g in ipairs(groups) do
                if type(g) == "table" and type(g.windows) == "table" then
                    for _, win in ipairs(g.windows) do
                        local period = (win.id == "5h") and "5h" or "Weekly"
                        local gname = g.label or ("Group " .. gi)
                        if gname == "Gemini Models" then gname = "Gemini" end
                        if gname == "Claude and GPT models" then gname = "Claude/GPT" end
                        local label = gname .. " " .. period
                        addWindow(e.windows, (gi - 1) .. ":" .. tostring(win.id), label, win)
                    end
                end
            end
        end
    end
    return e
end

local function publish()
    noctalia.state.set("snapshot", snapshot)
    noctalia.state.set("fetchedAt", fetchedAt)
end

local function fetchOne(p, force)
    if inflight[p] then
        return
    end
    inflight[p] = true
    local argv = { "opentracker", "fetch", p }
    if force then
        table.insert(argv, "--force")
    end
    local timeout = (p == "antigravity") and 180000 or 60000
    noctalia.runAsync(argv, function(result)
        inflight[p] = nil
        local entry
        if result.exitCode == 0 and result.stdout and result.stdout ~= "" then
            local data = noctalia.json.decode(result.stdout)
            if type(data) == "table" then
                local item = nil
                if data.provider ~= nil then
                    item = data
                elseif type(data[1]) == "table" then
                    item = data[1]
                    for _, it in ipairs(data) do
                        if type(it) == "table" and it.provider == p then
                            item = it
                            break
                        end
                    end
                end
                if item ~= nil and type(item.usage) == "table" then
                    entry = normalize(p, item.usage)
                end
            end
        end
        if entry == nil then
            local prev = snapshot[p]
            if prev ~= nil and prev.ok ~= false and type(prev.windows) == "table" and #prev.windows > 0 then
                -- Transient fetch failure (agy is slow/flaky): keep showing
                -- the last good data instead of flipping the bar to ERR.
                entry = prev
            else
                local err = nil
                if result.stderr and result.stderr ~= "" then
                    -- The antigravity CLI always prints an "experimental"
                    -- warning to stderr; never surface that as the error.
                    for line in string.gmatch(result.stderr, "[^\n]+") do
                        if not string.find(line, "Antigravity usage is experimental", 1, true)
                            and not string.find(line, "^warning:", 1, false) then
                            err = line
                            break
                        end
                    end
                end
                entry = {
                    provider = p,
                    ok = false,
                    error = err or ("opentracker fetch failed (exit " .. tostring(result.exitCode) .. ")"),
                    windows = {},
                    fetchedAt = noctalia.nowMs(),
                }
            end
        end
        snapshot[p] = entry
        fetchedAt = noctalia.nowMs()
        publish()
    end, timeout)
end

local function fetchAll(force)
    for _, p in ipairs(selectedProviders()) do
        fetchOne(p, force)
    end
end

noctalia.state.watch("refresh_request", function(_)
    fetchAll(true)
end)

local interval = tonumber(noctalia.getConfig("refresh_seconds")) or 300
noctalia.setUpdateInterval(math.max(30, interval) * 1000)

function update()
    fetchAll(false)
end

function onResume()
    fetchAll(false)
end

function onIpc(event, _payload)
    if event == "refresh" then
        fetchAll(true)
    end
end

fetchAll(false)
