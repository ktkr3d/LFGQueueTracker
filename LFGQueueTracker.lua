local ADDON_NAME = ...

local CAT_RF = LE_LFG_CATEGORY_RF or 3
local CAT_LFD = LE_LFG_CATEGORY_LFD or 1
local CAT_SCENARIO = LE_LFG_CATEGORY_SCENARIO or 2

local DEFAULTS = {
    point = "CENTER",
    relativePoint = "CENTER",
    xOfs = 0,
    yOfs = 200,
    fontSize = 12,
    width = 310,
    bgAlpha = 0.75,
    showBorder = true,
    showElapsed = true,
    showWaitTime = true,
    showQueuedTime = true,
    locked = false,
    trackRF = true,
    trackLFD = true,
    trackScenario = true,
    minimap = {
        hide = false,
    },
}

local frame = CreateFrame("Frame", "LFGQueueTrackerFrame", UIParent, "BackdropTemplate")
frame:SetSize(DEFAULTS.width, 40)
frame:SetPoint(DEFAULTS.point, UIParent, DEFAULTS.relativePoint, DEFAULTS.xOfs, DEFAULTS.yOfs)
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", function(self)
    if not (LFGQueueTrackerDB and LFGQueueTrackerDB.locked) or isPreviewMode then
        self:StartMoving()
    end
end)
frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relativePoint, xOfs, yOfs = self:GetPoint()
    LFGQueueTrackerDB.point = point
    LFGQueueTrackerDB.relativePoint = relativePoint
    LFGQueueTrackerDB.xOfs = xOfs
    LFGQueueTrackerDB.yOfs = yOfs
end)
frame:Hide()

local statsCache = {}
local categoryFallbackCache = {}
local isPreviewMode = false
local queueRows = {}
local QUEUE_ROW_HEIGHT = 40
local QUEUE_ROW_SPACING = 2
local UpdateQueueDisplay

local HIDDEN_INSTANCE_TYPES = {
    raid = true,
    party = true,
    arena = true,
    pvp = true,
    scenario = true,
}

local function ApplyLockState()
    local db = LFGQueueTrackerDB or DEFAULTS
    local isLocked = db.locked and not isPreviewMode
    frame:EnableMouse(not isLocked)
end

local function ApplyQueueRowFontSettings(row)
    local db = LFGQueueTrackerDB or DEFAULTS
    local fontPath, _, fontFlags = GameFontNormal:GetFont()
    row.nameText:SetFont(fontPath, db.fontSize or DEFAULTS.fontSize, fontFlags)
    local detailFontPath, _, detailFontFlags = GameFontHighlightSmall:GetFont()
    row.detailText:SetFont(detailFontPath, math.max(8, (db.fontSize or DEFAULTS.fontSize) - 2), detailFontFlags)
    row.waitText:SetFont(detailFontPath, math.max(8, (db.fontSize or DEFAULTS.fontSize) - 2), detailFontFlags)
end

local function ApplyVisualSettings()
    local db = LFGQueueTrackerDB or DEFAULTS
    local width = db.width or DEFAULTS.width
    local bgAlpha = (db.bgAlpha == nil) and DEFAULTS.bgAlpha or db.bgAlpha
    local showBorder = (db.showBorder == nil) and DEFAULTS.showBorder or db.showBorder

    frame:SetWidth(width)
    for _, row in ipairs(queueRows) do
        row:SetWidth(width - 10)
        ApplyQueueRowFontSettings(row)
    end

    if showBorder then
        frame:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 }
        })
        frame:SetBackdropBorderColor(1, 1, 1, 1)
    else
        frame:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            tile = true, tileSize = 16,
            insets = { left = 0, right = 0, top = 0, bottom = 0 }
        })
    end
    frame:SetBackdropColor(0, 0, 0, bgAlpha)
end

local function RestorePosition()
    local db = LFGQueueTrackerDB or DEFAULTS
    frame:ClearAllPoints()
    frame:SetPoint(
        db.point or DEFAULTS.point,
        UIParent,
        db.relativePoint or DEFAULTS.relativePoint,
        db.xOfs or DEFAULTS.xOfs,
        db.yOfs or DEFAULTS.yOfs
    )
end

local function FormatElapsed(seconds)
    if seconds < 60 then
        return string.format("%ds ago", seconds)
    else
        return string.format("%dm ago", math.floor(seconds / 60))
    end
end

local function FormatWaitTime(seconds)
    if not seconds or seconds <= 0 then
        return "?"
    end
    seconds = math.floor(seconds)
    if seconds < 60 then
        return string.format("%ds", seconds)
    elseif seconds < 3600 then
        return string.format("%dm %ds", math.floor(seconds / 60), seconds % 60)
    else
        return string.format("%dh %dm", math.floor(seconds / 3600), math.floor((seconds % 3600) / 60))
    end
end

local function FormatRole(label, cur, total, need)
    if need > 0 then
        return string.format("|cffffffff%s: %d/%d|r |cffff4040(-%d)|r", label, cur, total, need)
    else
        return string.format("|cff40ff40%s: %d/%d|r", label, cur, total)
    end
end

local function SaveFramePosition()
    local point, _, relativePoint, xOfs, yOfs = frame:GetPoint()
    LFGQueueTrackerDB.point = point
    LFGQueueTrackerDB.relativePoint = relativePoint
    LFGQueueTrackerDB.xOfs = xOfs
    LFGQueueTrackerDB.yOfs = yOfs
end

local function OpenInstanceGuide(mapID, difficultyID)
    if not mapID then
        print("|cffff4040LFG Queue Tracker:|r Instance guide is unavailable for this queue.")
        return
    end

    local loadAddon = C_AddOns and C_AddOns.LoadAddOn or LoadAddOn
    if not loadAddon then
        print("|cffff4040LFG Queue Tracker:|r Add-on loading is unavailable.")
        return
    end

    local loaded, reason = loadAddon("Blizzard_EncounterJournal")
    if not loaded then
        print("|cffff4040LFG Queue Tracker:|r Could not load the Adventure Guide (" .. (reason or "unknown error") .. ").")
        return
    end
    local getInstanceForMap = C_EncounterJournal and C_EncounterJournal.GetInstanceForGameMap or EJ_GetInstanceForMap
    if not getInstanceForMap then
        print("|cffff4040LFG Queue Tracker:|r Instance guide lookup is unavailable.")
        return
    end

    local journalInstanceID = getInstanceForMap(mapID)
    if not journalInstanceID then
        print("|cffff4040LFG Queue Tracker:|r Could not find this instance in the Adventure Guide.")
        return
    end

    if not EncounterJournal_OpenJournal then
        print("|cffff4040LFG Queue Tracker:|r Adventure Guide navigation is unavailable.")
        return
    end

    EncounterJournal_OpenJournal(difficultyID or 0, journalInstanceID)
end

local function ShowQueueMenu(row)
    if not MenuUtil or not MenuUtil.CreateContextMenu then
        print("|cffff4040LFG Queue Tracker:|r Context menus are unavailable in this client.")
        return
    end

    local category = row.category
    local dungeonID = row.dungeonID
    local instanceName = row.instanceName
    local mapID = row.mapID
    local difficultyID = row.difficultyID

    MenuUtil.CreateContextMenu(row, function(_, rootDescription)
        rootDescription:CreateTitle(instanceName)
        rootDescription:CreateButton("View Instance Guide", function()
            OpenInstanceGuide(mapID, difficultyID)
        end)
        rootDescription:CreateButton("Leave Queue", function()
            LeaveSingleLFG(category, dungeonID)
            UpdateQueueDisplay()
        end)
    end)
end

local function CreateQueueRow(index)
    local row = CreateFrame("Button", nil, frame)
    row:SetHeight(QUEUE_ROW_HEIGHT)
    row:EnableMouse(true)
    row:RegisterForDrag("LeftButton")
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    row.nameText = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.nameText:SetPoint("TOPLEFT", 5, -3)
    row.nameText:SetPoint("TOPRIGHT", -5, 0)
    row.nameText:SetJustifyH("LEFT")
    row.nameText:SetJustifyV("TOP")
    row.nameText:SetWordWrap(true)

    row.detailText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.detailText:SetPoint("TOPLEFT", row.nameText, "BOTTOMLEFT", 0, -2)
    row.detailText:SetPoint("TOPRIGHT", row.nameText, "BOTTOMRIGHT", 0, -2)
    row.detailText:SetJustifyH("LEFT")
    row.detailText:SetJustifyV("TOP")
    row.detailText:SetWordWrap(true)

    row.waitText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.waitText:SetPoint("TOPLEFT", row.detailText, "BOTTOMLEFT", 0, -2)
    row.waitText:SetPoint("TOPRIGHT", row.detailText, "BOTTOMRIGHT", 0, -2)
    row.waitText:SetJustifyH("LEFT")
    row.waitText:SetJustifyV("TOP")
    row.waitText:SetWordWrap(true)
    ApplyQueueRowFontSettings(row)

    row:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" and self.dungeonID then
            ShowQueueMenu(self)
        end
    end)
    row:SetScript("OnDragStart", function()
        local db = LFGQueueTrackerDB or DEFAULTS
        if not db.locked or isPreviewMode then
            frame:StartMoving()
        end
    end)
    row:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        SaveFramePosition()
    end)

    queueRows[index] = row
    return row
end

local function RenderQueueEntries(entries, showElapsed)
    local db = LFGQueueTrackerDB or DEFAULTS
    local showWaitTime = (db.showWaitTime == nil) and DEFAULTS.showWaitTime or db.showWaitTime
    local showQueuedTime = (db.showQueuedTime == nil) and DEFAULTS.showQueuedTime or db.showQueuedTime
    local now = GetTime()
    local yOffset = -10
    local contentHeight = 0

    for index, entry in ipairs(entries) do
        local row = queueRows[index] or CreateQueueRow(index)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", frame, "TOPLEFT", 5, yOffset)
        row:SetWidth((LFGQueueTrackerDB.width or DEFAULTS.width) - 10)
        row.category = entry.category
        row.dungeonID = entry.dungeonID
        row.instanceName = entry.name
        row.mapID = entry.mapID
        row.difficultyID = entry.difficultyID
        row.nameText:SetText("|cffffd100" .. entry.name .. "|r")

        local data = entry.data
        if data then
            local elapsedPart = ""
            if showElapsed then
                local ago = entry.previewElapsed or FormatElapsed(math.floor(now - data.updatedAt))
                elapsedPart = string.format(" |cff888888(%s)|r", ago)
            end
            row.detailText:SetText(string.format("%s  %s  %s%s",
                FormatRole("T", data.curT, data.totalT, data.needT),
                FormatRole("H", data.curH, data.totalH, data.needH),
                FormatRole("D", data.curD, data.totalD, data.needD),
                elapsedPart))

            local waitParts = {}
            if showWaitTime then
                local est = data.myWait
                if not est or est <= 0 then
                    est = data.avgWait
                end
                table.insert(waitParts, "|cff66ccffEst: " .. FormatWaitTime(est) .. "|r")
            end
            if showQueuedTime and data.queuedTime and data.queuedTime >= 0 then
                local inQueue = math.floor(data.queuedTime + (now - data.updatedAt))
                table.insert(waitParts, "|cff66ccffIn Queue: " .. FormatWaitTime(inQueue) .. "|r")
            end
            row.waitText:SetText(table.concat(waitParts, "  "))
        else
            row.detailText:SetText("|cffaaaaaaWaiting for data...|r")
            row.waitText:SetText("")
        end

        local textHeight = row.nameText:GetStringHeight() + row.detailText:GetStringHeight() + 12
        if row.waitText:GetText() ~= "" then
            textHeight = textHeight + row.waitText:GetStringHeight() + 2
        end
        local rowHeight = math.max(QUEUE_ROW_HEIGHT, textHeight)
        row:SetHeight(rowHeight)
        row:Show()
        yOffset = yOffset - rowHeight - QUEUE_ROW_SPACING
        contentHeight = contentHeight + rowHeight
    end

    for index = #entries + 1, #queueRows do
        queueRows[index]:Hide()
    end

    frame:SetHeight(20 + contentHeight + (math.max(0, #entries - 1) * QUEUE_ROW_SPACING))
    frame:Show()
end

local function ShowSamplePreview(showElapsed)
    local sampleData = {
        {
            curT = 2, totalT = 2, needT = 0,
            curH = 4, totalH = 5, needH = 1,
            curD = 15, totalD = 18, needD = 3,
            avgWait = 487, myWait = 312, queuedTime = 154, updatedAt = GetTime(),
        },
        {
            curT = 1, totalT = 1, needT = 0,
            curH = 0, totalH = 1, needH = 1,
            curD = 3, totalD = 3, needD = 0,
            avgWait = 245, myWait = 180, queuedTime = 67, updatedAt = GetTime(),
        },
    }

    local entries = {
        { name = "Sample Raid Wing (Preview)", data = sampleData[1], previewElapsed = "12s ago" },
        { name = "Sample Dungeon (Preview)", data = sampleData[2], previewElapsed = "12s ago" },
    }
    RenderQueueEntries(entries, showElapsed)
end

local function GetEnabledCategories()
    local db = LFGQueueTrackerDB or DEFAULTS
    local cats = {}
    if db.trackRF ~= false then table.insert(cats, CAT_RF) end
    if db.trackLFD ~= false then table.insert(cats, CAT_LFD) end
    if db.trackScenario ~= false then table.insert(cats, CAT_SCENARIO) end
    return cats
end

UpdateQueueDisplay = function()
    local db = LFGQueueTrackerDB or DEFAULTS
    local showElapsed = (db.showElapsed == nil) and DEFAULTS.showElapsed or db.showElapsed
    local trackedCategories = GetEnabledCategories()

    -- Collect all queued entries across enabled categories
    local allQueued = {}
    local activeCategories = {}
    for _, category in ipairs(trackedCategories) do
        local queuedList = GetLFGQueuedList(category)
        if queuedList then
            for dungeonID, isQueued in pairs(queuedList) do
                if isQueued then
                    local name, typeID, _, _, _, _, _, _, _, _, _, difficultyID, _, _, _, _, _, _, _, _, _, mapID = GetLFGDungeonInfo(dungeonID)
                    table.insert(allQueued, {
                        category = category,
                        dungeonID = dungeonID,
                        name = name or ("ID:" .. dungeonID),
                        typeID = typeID,
                        difficultyID = difficultyID,
                        mapID = mapID,
                    })
                    activeCategories[category] = true
                end
            end
        end
    end

    table.sort(allQueued, function(a, b)
        local aName, bName = a.name:lower(), b.name:lower()
        if aName == bName then
            if a.category == b.category then
                return a.dungeonID < b.dungeonID
            end
            return a.category < b.category
        end
        return aName < bName
    end)

    if #allQueued == 0 then
        wipe(statsCache)
        wipe(categoryFallbackCache)
        if isPreviewMode then
            ShowSamplePreview(showElapsed)
        else
            frame:Hide()
        end
        return
    end

    -- Clear category fallback if no longer queued in that category
    for cat in pairs(categoryFallbackCache) do
        if not activeCategories[cat] then
            categoryFallbackCache[cat] = nil
        end
    end

    -- Cache stats by exact instance name AND as a category fallback (for Random queues)
    local function TryCacheStats(category, idArg)
        local hasData, _, tankNeeds, healerNeeds, dpsNeeds, totalTanks, totalHealers, totalDPS, _, _, instanceName, averageWait, _, _, _, myWait, queuedTime = GetLFGQueueStats(category, idArg)
        if hasData and (totalTanks + totalHealers + totalDPS) > 0 then
            local entryData = {
                curT = totalTanks - tankNeeds,
                totalT = totalTanks,
                needT = tankNeeds,
                curH = totalHealers - healerNeeds,
                totalH = totalHealers,
                needH = healerNeeds,
                curD = totalDPS - dpsNeeds,
                totalD = totalDPS,
                needD = dpsNeeds,
                avgWait = averageWait,
                myWait = myWait,
                queuedTime = queuedTime,
                updatedAt = GetTime()
            }
            if instanceName and instanceName ~= "" then
                statsCache[instanceName] = entryData
            end
            categoryFallbackCache[category] = entryData
        end
    end

    for _, category in ipairs(trackedCategories) do
        if activeCategories[category] then
            TryCacheStats(category, nil)
        end
    end
    for _, entry in ipairs(allQueued) do
        TryCacheStats(entry.category, entry.dungeonID)
    end

    -- Hide in combat or instances unless preview/options window is open
    if not isPreviewMode then
        if InCombatLockdown() then
            frame:Hide()
            return
        end

        local inInstance, instanceType = IsInInstance()
        if inInstance and HIDDEN_INSTANCE_TYPES[instanceType] then
            frame:Hide()
            return
        end
    end

    for _, entry in ipairs(allQueued) do
        -- Look up exact match first; fall back to category cache for Random queues
        local data = statsCache[entry.name]
        if not data and (entry.typeID == 6 or entry.category ~= CAT_RF) then
            data = categoryFallbackCache[entry.category]
        end
        entry.data = data
    end

    RenderQueueEntries(allQueued, showElapsed)
end

-- Standalone Options Window Setup
local optionsFrame

local function CreateOptionsWindow()
    if optionsFrame then return optionsFrame end

    optionsFrame = CreateFrame("Frame", "LFGQueueTrackerOptionsFrame", UIParent, "BasicFrameTemplateWithInset")
    optionsFrame:SetSize(300, 570)
    optionsFrame:SetPoint("CENTER")
    optionsFrame:SetMovable(true)
    optionsFrame:EnableMouse(true)
    optionsFrame:RegisterForDrag("LeftButton")
    optionsFrame:SetScript("OnDragStart", optionsFrame.StartMoving)
    optionsFrame:SetScript("OnDragStop", optionsFrame.StopMovingOrSizing)
    optionsFrame:SetFrameStrata("DIALOG")
    optionsFrame:Hide()

    -- Allow closing with Escape key
    tinsert(UISpecialFrames, "LFGQueueTrackerOptionsFrame")

    optionsFrame.TitleText:SetText("LFG Queue Tracker Options")

    -- 1. Lock Tracker Position Checkbox
    local lockCheck = CreateFrame("CheckButton", "LFGQT_LockCheck", optionsFrame, "InterfaceOptionsCheckButtonTemplate")
    lockCheck:SetPoint("TOPLEFT", 18, -36)
    lockCheck.Text:SetText("Lock tracker position")
    lockCheck:SetScript("OnClick", function(self)
        LFGQueueTrackerDB.locked = self:GetChecked()
        ApplyLockState()
    end)

    -- 2. Show Minimap Button Checkbox
    local minimapCheck = CreateFrame("CheckButton", "LFGQT_MinimapCheck", optionsFrame, "InterfaceOptionsCheckButtonTemplate")
    minimapCheck:SetPoint("TOPLEFT", lockCheck, "BOTTOMLEFT", 0, -4)
    minimapCheck.Text:SetText("Show minimap button")
    minimapCheck:SetScript("OnClick", function(self)
        local show = self:GetChecked()
        LFGQueueTrackerDB.minimap.hide = not show
        local LDBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
        if LDBIcon then
            if show then
                LDBIcon:Show("LFGQueueTracker")
            else
                LDBIcon:Hide("LFGQueueTracker")
            end
        end
    end)

    -- 3. Show Border Checkbox
    local borderCheck = CreateFrame("CheckButton", "LFGQT_BorderCheck", optionsFrame, "InterfaceOptionsCheckButtonTemplate")
    borderCheck:SetPoint("TOPLEFT", minimapCheck, "BOTTOMLEFT", 0, -4)
    borderCheck.Text:SetText("Show border")
    borderCheck:SetScript("OnClick", function(self)
        LFGQueueTrackerDB.showBorder = self:GetChecked()
        ApplyVisualSettings()
    end)

    -- 4. Show Elapsed Time Checkbox
    local elapsedCheck = CreateFrame("CheckButton", "LFGQT_ElapsedCheck", optionsFrame, "InterfaceOptionsCheckButtonTemplate")
    elapsedCheck:SetPoint("TOPLEFT", borderCheck, "BOTTOMLEFT", 0, -4)
    elapsedCheck.Text:SetText("Show elapsed time (e.g. 12s ago)")
    elapsedCheck:SetScript("OnClick", function(self)
        LFGQueueTrackerDB.showElapsed = self:GetChecked()
        UpdateQueueDisplay()
    end)

    -- 5. Show Estimated Wait Time Checkbox
    local waitCheck = CreateFrame("CheckButton", "LFGQT_WaitCheck", optionsFrame, "InterfaceOptionsCheckButtonTemplate")
    waitCheck:SetPoint("TOPLEFT", elapsedCheck, "BOTTOMLEFT", 0, -4)
    waitCheck.Text:SetText("Show estimated wait time")
    waitCheck:SetScript("OnClick", function(self)
        LFGQueueTrackerDB.showWaitTime = self:GetChecked()
        UpdateQueueDisplay()
    end)

    -- 6. Show Time In Queue Checkbox
    local queuedCheck = CreateFrame("CheckButton", "LFGQT_QueuedCheck", optionsFrame, "InterfaceOptionsCheckButtonTemplate")
    queuedCheck:SetPoint("TOPLEFT", waitCheck, "BOTTOMLEFT", 0, -4)
    queuedCheck.Text:SetText("Show time in queue")
    queuedCheck:SetScript("OnClick", function(self)
        LFGQueueTrackerDB.showQueuedTime = self:GetChecked()
        UpdateQueueDisplay()
    end)

    -- 7. Track LFR Checkbox
    local rfCheck = CreateFrame("CheckButton", "LFGQT_RFCheck", optionsFrame, "InterfaceOptionsCheckButtonTemplate")
    rfCheck:SetPoint("TOPLEFT", queuedCheck, "BOTTOMLEFT", 0, -10)
    rfCheck.Text:SetText("Track Raid Finder (LFR)")
    rfCheck:SetScript("OnClick", function(self)
        LFGQueueTrackerDB.trackRF = self:GetChecked()
        UpdateQueueDisplay()
    end)

    -- 8. Track Dungeon Finder Checkbox
    local lfdCheck = CreateFrame("CheckButton", "LFGQT_LFDCheck", optionsFrame, "InterfaceOptionsCheckButtonTemplate")
    lfdCheck:SetPoint("TOPLEFT", rfCheck, "BOTTOMLEFT", 0, -4)
    lfdCheck.Text:SetText("Track Dungeon Finder (LFD)")
    lfdCheck:SetScript("OnClick", function(self)
        LFGQueueTrackerDB.trackLFD = self:GetChecked()
        UpdateQueueDisplay()
    end)

    -- 9. Track Scenario / Event Checkbox
    local scenarioCheck = CreateFrame("CheckButton", "LFGQT_ScenarioCheck", optionsFrame, "InterfaceOptionsCheckButtonTemplate")
    scenarioCheck:SetPoint("TOPLEFT", lfdCheck, "BOTTOMLEFT", 0, -4)
    scenarioCheck.Text:SetText("Track Event / Scenario")
    scenarioCheck:SetScript("OnClick", function(self)
        LFGQueueTrackerDB.trackScenario = self:GetChecked()
        UpdateQueueDisplay()
    end)

    -- 10. Font Size Slider
    local fontSlider = CreateFrame("Slider", "LFGQT_FontSlider", optionsFrame, "OptionsSliderTemplate")
    fontSlider:SetPoint("TOPLEFT", scenarioCheck, "BOTTOMLEFT", 6, -24)
    fontSlider:SetWidth(248)
    fontSlider:SetMinMaxValues(8, 24)
    fontSlider:SetValueStep(1)
    fontSlider:SetObeyStepOnDrag(true)
    fontSlider.Low:SetText("8")
    fontSlider.High:SetText("24")
    fontSlider:SetScript("OnValueChanged", function(self, value)
        value = math.floor(value + 0.5)
        LFGQueueTrackerDB.fontSize = value
        self.Text:SetText("Font Size: " .. value)
        ApplyVisualSettings()
        UpdateQueueDisplay()
    end)

    -- 11. Window Width Slider
    local widthSlider = CreateFrame("Slider", "LFGQT_WidthSlider", optionsFrame, "OptionsSliderTemplate")
    widthSlider:SetPoint("TOPLEFT", fontSlider, "BOTTOMLEFT", 0, -34)
    widthSlider:SetWidth(248)
    widthSlider:SetMinMaxValues(200, 500)
    widthSlider:SetValueStep(10)
    widthSlider:SetObeyStepOnDrag(true)
    widthSlider.Low:SetText("200")
    widthSlider.High:SetText("500")
    widthSlider:SetScript("OnValueChanged", function(self, value)
        value = math.floor((value + 5) / 10) * 10
        LFGQueueTrackerDB.width = value
        self.Text:SetText("Window Width: " .. value)
        ApplyVisualSettings()
        UpdateQueueDisplay()
    end)

    -- 12. Background Opacity Slider
    local opacitySlider = CreateFrame("Slider", "LFGQT_OpacitySlider", optionsFrame, "OptionsSliderTemplate")
    opacitySlider:SetPoint("TOPLEFT", widthSlider, "BOTTOMLEFT", 0, -34)
    opacitySlider:SetWidth(248)
    opacitySlider:SetMinMaxValues(0, 100)
    opacitySlider:SetValueStep(5)
    opacitySlider:SetObeyStepOnDrag(true)
    opacitySlider.Low:SetText("0%")
    opacitySlider.High:SetText("100%")
    opacitySlider:SetScript("OnValueChanged", function(self, value)
        local pct = math.floor((value + 2.5) / 5) * 5
        LFGQueueTrackerDB.bgAlpha = pct / 100
        self.Text:SetText("Background Opacity: " .. pct .. "%")
        ApplyVisualSettings()
    end)

    -- 13. Reset Position Button
    local resetBtn = CreateFrame("Button", nil, optionsFrame, "UIPanelButtonTemplate")
    resetBtn:SetPoint("BOTTOM", 0, 16)
    resetBtn:SetSize(150, 24)
    resetBtn:SetText("Reset Tracker Position")
    resetBtn:SetScript("OnClick", function()
        LFGQueueTrackerDB.point = DEFAULTS.point
        LFGQueueTrackerDB.relativePoint = DEFAULTS.relativePoint
        LFGQueueTrackerDB.xOfs = DEFAULTS.xOfs
        LFGQueueTrackerDB.yOfs = DEFAULTS.yOfs
        RestorePosition()
    end)

    optionsFrame:SetScript("OnShow", function()
        isPreviewMode = true
        ApplyLockState()
        lockCheck:SetChecked(LFGQueueTrackerDB.locked)
        minimapCheck:SetChecked(not LFGQueueTrackerDB.minimap.hide)
        borderCheck:SetChecked(LFGQueueTrackerDB.showBorder)
        elapsedCheck:SetChecked(LFGQueueTrackerDB.showElapsed)
        waitCheck:SetChecked(LFGQueueTrackerDB.showWaitTime)
        queuedCheck:SetChecked(LFGQueueTrackerDB.showQueuedTime)
        rfCheck:SetChecked(LFGQueueTrackerDB.trackRF)
        lfdCheck:SetChecked(LFGQueueTrackerDB.trackLFD)
        scenarioCheck:SetChecked(LFGQueueTrackerDB.trackScenario)
        fontSlider:SetValue(LFGQueueTrackerDB.fontSize)
        fontSlider.Text:SetText("Font Size: " .. LFGQueueTrackerDB.fontSize)
        widthSlider:SetValue(LFGQueueTrackerDB.width)
        widthSlider.Text:SetText("Window Width: " .. LFGQueueTrackerDB.width)
        local pct = math.floor((LFGQueueTrackerDB.bgAlpha * 100) + 0.5)
        opacitySlider:SetValue(pct)
        opacitySlider.Text:SetText("Background Opacity: " .. pct .. "%")
        UpdateQueueDisplay()
    end)

    optionsFrame:SetScript("OnHide", function()
        isPreviewMode = false
        ApplyLockState()
        UpdateQueueDisplay()
    end)

    return optionsFrame
end

local function ToggleOptionsWindow()
    local win = CreateOptionsWindow()
    if win:IsShown() then
        win:Hide()
    else
        win:Show()
    end
end

-- LibDataBroker & LibDBIcon Setup
local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
local LDBIcon = LibStub and LibStub("LibDBIcon-1.0", true)

local function SetupMinimapButton()
    if not (LDB and LDBIcon) then return end

    local dataObj = LDB:NewDataObject("LFGQueueTracker", {
        type = "launcher",
        text = "LFG Queue Tracker",
        icon = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES",
        OnClick = function(_, button)
            if button == "LeftButton" then
                ToggleOptionsWindow()
            elseif button == "RightButton" then
                isPreviewMode = not isPreviewMode
                ApplyLockState()
                UpdateQueueDisplay()
            end
        end,
        OnTooltipShow = function(tooltip)
            tooltip:AddLine("|cffffd100LFG Queue Tracker|r")
            tooltip:AddLine("|cffffffffLeft-Click:|r Open Options", 0.8, 0.8, 0.8)
            tooltip:AddLine("|cffffffffRight-Click:|r Toggle Preview", 0.8, 0.8, 0.8)
        end,
    })

    LDBIcon:Register("LFGQueueTracker", dataObj, LFGQueueTrackerDB.minimap)
end

SLASH_LFGQUEUETRACKER1 = "/lfgqt"
SLASH_LFGQUEUETRACKER2 = "/lfg"
SlashCmdList["LFGQUEUETRACKER"] = ToggleOptionsWindow

local elapsedTimer = 0
frame:SetScript("OnUpdate", function(self, elapsed)
    elapsedTimer = elapsedTimer + elapsed
    if elapsedTimer >= 5 then
        elapsedTimer = 0
        UpdateQueueDisplay()
    end
end)

frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("LFG_UPDATE")
frame:RegisterEvent("LFG_QUEUE_STATUS_UPDATE")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        LFGQueueTrackerDB = LFGQueueTrackerDB or {}
        for k, v in pairs(DEFAULTS) do
            if LFGQueueTrackerDB[k] == nil then
                if type(v) == "table" then
                    LFGQueueTrackerDB[k] = CopyTable(v)
                else
                    LFGQueueTrackerDB[k] = v
                end
            end
        end
        RestorePosition()
        ApplyVisualSettings()
        ApplyLockState()
        SetupMinimapButton()
    elseif event == "PLAYER_REGEN_DISABLED" then
        if not isPreviewMode then
            frame:Hide()
        end
    else
        UpdateQueueDisplay()
    end
end)

