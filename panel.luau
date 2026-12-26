--!nonstrict
-- OpenTracker detail panel: compact instrument layout. One hairline-separated
-- block per provider; each usage window is a single row:
--   label ........................ bar  %  resets

local NAMES = {
    ["opencode-go"] = "OPENCODE GO",
    ["opencode-zen"] = "OPENCODE ZEN",
    ["codex"] = "CODEX",
    ["claude"] = "CLAUDE",
    ["antigravity"] = "ANTIGRAVITY · AGY",
}

local ICONS = {
    ["opencode-go"] = "opencode-go",
    ["opencode-zen"] = "opencode-go",
    ["codex"] = "codex",
    ["claude"] = "claude",
    ["antigravity"] = "antigravity",
}

-- Labels leave typography unset so they inherit whatever font Noctalia is
-- currently configured to use, rather than pinning a hard-coded family.
local function label(props)
    return ui.label(props)
end

local snapshot = {}
local fetchedAt = 0

-- Usage color: primary -> error red on a convex (exponential) curve, so
-- 0-50% shifts little while 50-100% reddens fast (log-like urgency ramp).
local function severityColor(used)
    local x = used / 100
    if x < 0 then x = 0 end
    if x > 1 then x = 1 end
    local t = (math.exp(2 * x) - 1) / (math.exp(2) - 1)
    local function rgb(hex, role)
        hex = noctalia.getColor(role) or hex
        return tonumber(string.sub(hex, 2, 3), 16), tonumber(string.sub(hex, 4, 5), 16), tonumber(string.sub(hex, 6, 7), 16)
    end
    local r1, g1, b1 = rgb("#ffb2b7", "primary")
    local r2, g2, b2 = rgb("#ffb4ab", "error")
    -- Theme error is close to primary; push the endpoint toward true red
    -- so the ramp is actually visible.
    r2 = math.floor(r2 + (255 - r2) * 0.65)
    g2 = math.floor(g2 + (45 - g2) * 0.65)
    b2 = math.floor(b2 + (35 - b2) * 0.65)
    local function mix(a, b) return math.floor(a + (b - a) * t + 0.5) end
    return string.format("#%02x%02x%02x", mix(r1, r2), mix(g1, g2), mix(b1, b2))
end

local function utcEpoch(iso)
    if type(iso) ~= "string" then
        return nil
    end
    local y, mo, d, h, mi, s = string.match(iso, "(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
    if y == nil then
        return nil
    end
    local t = {
        year = tonumber(y), month = tonumber(mo), day = tonumber(d),
        hour = tonumber(h), min = tonumber(mi), sec = tonumber(s), isdst = false,
    }
    local asLocal = os.time(t)
    local nowLocal = os.time()
    local offset = os.time(os.date("!*t", nowLocal)) - nowLocal
    return asLocal - offset
end

local function resetInText(iso)
    local target = utcEpoch(iso)
    if target == nil then
        return "—"
    end
    local diff = target - os.time()
    if diff <= 0 then
        return "now"
    end
    local days = math.floor(diff / 86400)
    local hours = math.floor((diff % 86400) / 3600)
    local mins = math.floor((diff % 3600) / 60)
    if days > 0 then
        return string.format("%dd %dh", days, hours)
    elseif hours > 0 then
        return string.format("%dh %dm", hours, mins)
    else
        return string.format("%dm", mins)
    end
end

local function meter(used)
    local frac = used / 100
    if frac < 0 then frac = 0 end
    if frac > 1 then frac = 1 end
    return ui.progress({
        progress = frac,
        fill = severityColor(used),
        track = "on_surface/0.18",
        width = 120,
        height = 5,
        radius = 3,
    })
end

local function shownPct(w, mode)
    if mode == "remaining" then
        return 100 - w.used
    end
    return w.used
end

-- Headline window: monthly beats weekly beats the rest; never just "worst".
local HEADLINE_PRIORITY = { "monthly", "weekly", "sevenDay", "secondary" }
local function headlineWindow(e)
    local windows = e.windows or {}
    for _, key in ipairs(HEADLINE_PRIORITY) do
        for _, w in ipairs(windows) do
            if w.key == key then
                return w
            end
        end
    end
    for _, w in ipairs(windows) do
        if string.match(w.key, ":weekly$") then
            return w
        end
    end
    local worst = nil
    for _, w in ipairs(windows) do
        if worst == nil or w.used > worst.used then
            worst = w
        end
    end
    return worst
end

local function providerBlock(p, mode)
    local e = snapshot[p]
    local dark = noctalia.isDarkMode()
    local iconName = ICONS[p]

    local headerChildren = {}
    if iconName ~= nil then
        -- The opencode-go mark's dark variant is the light-bodied one.
        local suffix = (iconName == "opencode-go") and "-dark.svg"
            or (dark and "-light.svg" or "-dark.svg")
        table.insert(headerChildren, ui.image({
            path = "icons/" .. iconName .. suffix,
            width = 16,
            height = 16,
        }))
    end
    table.insert(headerChildren, label({
        text = NAMES[p] or p,
        fontSize = 12,
        fontWeight = "bold",
        flexGrow = 1,
    }))

    local rows = {}

    if e == nil then
        table.insert(headerChildren, label({
            text = "loading",
            color = "on_surface_variant",
            fontSize = 11,
        }))
        return ui.column({ key = "prov-" .. p, gap = 4 }, {
            ui.row({ gap = 6, align = "center" }, headerChildren),
        })
    end

    if not e.ok then
        table.insert(rows, ui.row({ gap = 6, align = "center" }, headerChildren))
        table.insert(rows, label({
            text = e.error or "Fetch failed",
            color = severityColor(100),
            fontSize = 11,
            maxLines = 2,
        }))
        local cmd = "opentracker fetch " .. p .. " --force"
        table.insert(rows, ui.button({
            text = "Copy: " .. cmd,
            variant = "outline",
            controlSize = "sm",
            onClick = function()
                noctalia.copyToClipboard(cmd, "text/plain")
            end,
        }))
        return ui.column({ key = "prov-" .. p, gap = 4, align = "stretch" }, rows)
    end

    if p == "opencode-zen" then
        if e.balance ~= nil then
            table.insert(headerChildren, label({
                text = "$" .. string.format("%.2f", e.balance),
                fontWeight = "bold",
                color = "primary",
                fontSize = 13,
            }))
        end
        table.insert(rows, ui.row({ gap = 6, align = "center" }, headerChildren))
        if e.available ~= nil then
            table.insert(rows, ui.row({ gap = 6, align = "center" }, {
                label({ text = "Available", color = "on_surface_variant", fontSize = 11, flexGrow = 1 }),
                label({
                    text = "$" .. string.format("%.2f", e.available),
                    fontWeight = "bold",
                    fontSize = 11,
                    width = 48,
                    textAlign = "end",
                }),
            }))
        end
        if e.balance == nil and e.available == nil then
            table.insert(rows, label({ text = "No balance data", color = "on_surface_variant", fontSize = 11 }))
        end
        return ui.column({ key = "prov-" .. p, gap = 4, align = "stretch" }, rows)
    end

    local head = headlineWindow(e)
    if head ~= nil then
        table.insert(headerChildren, label({
            text = math.floor(shownPct(head, mode) + 0.5) .. "%",
            fontSize = 13,
            fontWeight = "bold",
            color = severityColor(head.used),
        }))
        table.insert(headerChildren, label({
            text = head.label,
            fontSize = 10,
            color = "on_surface_variant",
        }))
    end
    table.insert(rows, ui.row({ gap = 6, align = "center" }, headerChildren))

    -- Row order matches the bar tooltip: per group, 5h/Session first, then
    -- Weekly, then Monthly (e.g. Gemini 5h, Gemini Weekly, Claude/GPT 5h,
    -- Claude/GPT Weekly).
    local function periodRank(label, key)
        local l = string.lower(label or "")
        local k = key or ""
        if string.find(l, "5h", 1, true) or string.find(l, "5%-hour")
            or k == "rolling" or k == "primary" or k == "fiveHour" then
            return 0
        elseif string.find(l, "weekly", 1, true) or k == "weekly" or k == "secondary" or k == "sevenDay" then
            return 1
        elseif string.find(l, "monthly", 1, true) or k == "monthly" then
            return 2
        end
        return 3
    end
    local function groupOf(label)
        label = label or ""
        for _, suf in ipairs({ " 5h", " 5-hour", " Weekly", " Monthly" }) do
            if string.sub(label, -#suf) == suf then
                return string.sub(label, 1, #label - #suf)
            end
        end
        return label
    end
    local ordered = {}
    local groupOrder = {}
    local groupCount = 0
    for i, w in ipairs(e.windows or {}) do
        local g = groupOf(w.label)
        if groupOrder[g] == nil then
            groupCount = groupCount + 1
            groupOrder[g] = groupCount
        end
        table.insert(ordered, { w = w, g = groupOrder[g], r = periodRank(w.label, w.key), i = i })
    end
    table.sort(ordered, function(a, b)
        if a.g ~= b.g then return a.g < b.g end
        if a.r ~= b.r then return a.r < b.r end
        return a.i < b.i
    end)
    local windows = {}
    for _, it in ipairs(ordered) do
        table.insert(windows, it.w)
    end
    if #windows == 0 then
        table.insert(rows, label({ text = "No usage windows", color = "on_surface_variant", fontSize = 11 }))
    end
    for wi, w in ipairs(windows) do
        -- Fixed-width cells: every bar and percentage starts on the same
        -- vertical line across all rows, regardless of label length.
        table.insert(rows, ui.row({
            key = "win-" .. p .. "-" .. wi,
            gap = 8,
            align = "center",
            width = 396,
        }, {
            ui.row({ width = 150, align = "start" }, {
                label({ text = w.label, fontSize = 12, maxLines = 1 }),
            }),
            ui.row({ width = 120, align = "start" }, { meter(w.used) }),
            ui.row({ width = 34, align = "start" }, {
                label({
                    text = math.floor(shownPct(w, mode) + 0.5) .. "%",
                    fontSize = 11,
                    fontWeight = "bold",
                    color = severityColor(w.used),
                    textAlign = "start",
                }),
            }),
            ui.row({ width = 52, align = "start" }, {
                label({
                    text = resetInText(w.resetsAt),
                    color = "on_surface_variant",
                    fontSize = 10,
                    textAlign = "start",
                }),
            }),
        }))
    end

    return ui.column({ key = "prov-" .. p, gap = 4, align = "stretch" }, rows)
end

local function render()
    local providers = noctalia.getConfig("providers")
    if type(providers) ~= "table" or #providers == 0 then
        providers = { "opencode-go", "codex", "antigravity" }
    end
    local mode = noctalia.getConfig("usage_mode") or "used"

    local children = {
        ui.row({ gap = 6, align = "center" }, {
            label({ text = "AI Usage", fontSize = 14, fontWeight = "bold", flexGrow = 1 }),
            ui.button({
                glyph = "refresh",
                variant = "ghost",
                tooltip = "Refresh now",
                onClick = function()
                    noctalia.state.set("refresh_request", noctalia.nowMs())
                end,
            }),
        }),
    }
    for i, p in ipairs(providers) do
        if i > 1 then
            table.insert(children, ui.separator({ thickness = 1, spacing = 1 }))
        end
        table.insert(children, providerBlock(p, mode))
    end
    if fetchedAt > 0 then
        local ago = math.floor((noctalia.nowMs() - fetchedAt) / 1000)
        local agoText = ago < 60 and (ago .. "s ago") or (math.floor(ago / 60) .. "m ago")
        table.insert(children, label({
            text = "Updated " .. agoText,
            color = "on_surface_variant",
            fontSize = 10,
            textAlign = "end",
        }))
    end

    panel.render(ui.column({ gap = 8, padding = 12, align = "stretch" }, children))
end

noctalia.setUpdateInterval(30000)

noctalia.state.watch("snapshot", function(v)
    if type(v) == "table" then
        snapshot = v
    end
    render()
end)

noctalia.state.watch("fetchedAt", function(v)
    if type(v) == "number" then
        fetchedAt = v
    end
    render()
end)

function onOpen(_context)
    local s = noctalia.state.get("snapshot")
    if type(s) == "table" then
        snapshot = s
    end
    local f = noctalia.state.get("fetchedAt")
    if type(f) == "number" then
        fetchedAt = f
    end
    render()
end

function update()
    render()
end
