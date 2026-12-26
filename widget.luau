--!nonstrict
-- OpenTracker bar widget: logo + severity-colored percentage per provider.
-- Click toggles the detail panel. Hover shows the full window breakdown.

local NAMES = {
    ["opencode-go"] = "OC Go",
    ["opencode-zen"] = "Zen",
    ["codex"] = "Codex",
    ["claude"] = "Claude",
    ["antigravity"] = "Agy",
}

local ICONS = {
    ["opencode-go"] = "opencode-go",
    ["opencode-zen"] = "opencode-go",
    ["codex"] = "codex",
    ["claude"] = "claude",
    ["antigravity"] = "antigravity",
}

local snapshot = {}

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

local function chosenWindow(e, sel)
    if type(e.windows) ~= "table" then
        return nil
    end
    for _, w in ipairs(e.windows) do
        if w.key == sel then
            return w
        end
    end
    return e.windows[1]
end

local function shownPct(w, mode)
    local pct = w.used
    if mode == "remaining" then
        pct = 100 - pct
    end
    return pct
end

local function pillText(p, e, windowsSel, mode)
    local text = NAMES[p] or p
    local color = nil
    if e ~= nil then
        if e.ok then
            if p == "opencode-zen" and e.balance ~= nil then
                text = "$" .. string.format("%.2f", e.balance)
            else
                local w = chosenWindow(e, windowsSel[p])
                if w ~= nil then
                    text = math.floor(shownPct(w, mode) + 0.5) .. "%"
                    color = severityColor(w.used)
                end
            end
        else
            text = "ERR"
            color = severityColor(100)
        end
    end
    return text, color
end

local function pillTooltip(p, e, mode)
    local name = NAMES[p] or p
    if e == nil then
        return name .. " — loading"
    end
    if not e.ok then
        return name .. " — " .. (e.error or "fetch failed")
    end
    if p == "opencode-zen" then
        if e.balance ~= nil then
            return name .. " — balance $" .. string.format("%.2f", e.balance)
        end
        return name
    end
    -- Order: per group, 5h/Session first, then Weekly, then Monthly
    -- (e.g. Gemini 5h, Gemini Weekly, Claude/GPT 5h, Claude/GPT Weekly).
    local function periodRank(label, key)
        local l = string.lower(label or "")
        local k = key or ""
        if string.find(l, "5h", 1, true) or string.find(l, "5%-hour", 1, false)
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
    local wins = {}
    local groupOrder = {}
    local groupCount = 0
    for i, w in ipairs(e.windows or {}) do
        local g = groupOf(w.label)
        if groupOrder[g] == nil then
            groupCount = groupCount + 1
            groupOrder[g] = groupCount
        end
        table.insert(wins, { w = w, g = groupOrder[g], r = periodRank(w.label, w.key), i = i })
    end
    table.sort(wins, function(a, b)
        if a.g ~= b.g then return a.g < b.g end
        if a.r ~= b.r then return a.r < b.r end
        return a.i < b.i
    end)
    -- Unicode bold glyphs (tooltips are plain strings): serif bold for the
    -- title, sans bold for percentages (reads lighter than the title).
    local function boldText(t, base)
        local out = {}
        for i = 1, #t do
            local c = string.byte(t, i)
            local cp = nil
            if c >= 65 and c <= 90 then cp = base + (c - 65)
            elseif c >= 97 and c <= 122 then cp = base + 26 + (c - 97)
            elseif c >= 48 and c <= 57 then cp = 0x1D7CE + (c - 48) end
            if cp ~= nil then
                table.insert(out, string.char(
                    240 + math.floor(cp / 262144),
                    128 + math.floor(cp / 4096) % 64,
                    128 + math.floor(cp / 64) % 64,
                    128 + cp % 64))
            else
                table.insert(out, string.char(c))
            end
        end
        return table.concat(out)
    end
    -- Usage lines: label left-aligned, percentage on the right side in a
    -- fixed column (every percentage starts at the same x).
    local labelW = 0
    for _, it in ipairs(wins) do
        if #it.w.label > labelW then labelW = #it.w.label end
    end
    local parts = {}
    for _, it in ipairs(wins) do
        local pct = math.floor(shownPct(it.w, mode) + 0.5) .. "%"
        table.insert(parts, it.w.label .. string.rep(" ", labelW - #it.w.label + 2) .. boldText(pct, 0x1D5D4))
    end
    -- Title/service line: centered and boldest. Tooltip width is driven by
    -- the widest usage line: labelW + 2 spaces + up to 4 chars ("100%").
    local totalW = labelW + 6
    local title = string.rep(" ", math.max(0, math.floor((totalW - #name) / 2))) .. boldText(name, 0x1D400)
    table.insert(parts, 1, title)
    return table.concat(parts, "\n")
end

local function render()
    local providers = noctalia.getConfig("providers")
    if type(providers) ~= "table" or #providers == 0 then
        providers = { "opencode-go", "codex", "antigravity" }
    end
    local windowsSel = noctalia.getConfig("windows") or {}
    local mode = noctalia.getConfig("usage_mode") or "used"
    local dark = noctalia.isDarkMode()
    local pills = {}
    for _, p in ipairs(providers) do
        local e = snapshot[p]
        local text, color = pillText(p, e, windowsSel, mode)
        local children = {}
        local iconName = ICONS[p]
        if iconName ~= nil then
            local suffix = (iconName == "opencode-go") and "-dark.svg"
                or (dark and "-light.svg" or "-dark.svg")
            table.insert(children, ui.image({
                path = "icons/" .. iconName .. suffix,
                width = 15,
                height = 15,
            }))
        end
        local labelProps = { text = text, fontWeight = "normal" }
        if color ~= nil then
            labelProps.color = color
        end
        table.insert(children, ui.label(labelProps))
        table.insert(pills, ui.row({
            key = "pill-" .. p,
            gap = 5,
            align = "center",
            tooltip = pillTooltip(p, e, mode),
        }, children))
    end
    barWidget.render(ui.row({ key = "root", gap = 12, align = "center" }, pills))
end

noctalia.state.watch("snapshot", function(v)
    if type(v) == "table" then
        snapshot = v
    end
    render()
end)

local initial = noctalia.state.get("snapshot")
if type(initial) == "table" then
    snapshot = initial
end
render()

function onClick()
    noctalia.togglePanel("rezikham/opentracker:panel")
end

function onIpc(event, _payload)
    if event == "refresh" then
        noctalia.state.set("refresh_request", noctalia.nowMs())
    end
end
