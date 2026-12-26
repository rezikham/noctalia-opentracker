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

local function severityColor(used)
    if used >= 90 then
        return "error"
    elseif used >= 70 then
        return "secondary"
    end
    return "primary"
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
            color = "error"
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
    local parts = { name }
    for _, w in ipairs(e.windows or {}) do
        table.insert(parts, w.label .. " " .. math.floor(shownPct(w, mode) + 0.5) .. "%")
    end
    -- Title/service line only: centered and bold (unicode bold glyphs, since
    -- tooltips are plain strings). Usage lines stay left-aligned.
    local width = 0
    for _, line in ipairs(parts) do
        if #line > width then width = #line end
    end
    local function boldText(t)
        local out = {}
        for i = 1, #t do
            local c = string.byte(t, i)
            local cp = nil
            if c >= 65 and c <= 90 then cp = 0x1D400 + (c - 65)
            elseif c >= 97 and c <= 122 then cp = 0x1D41A + (c - 97)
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
    parts[1] = string.rep(" ", math.floor((width - #name) / 2)) .. boldText(name)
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
