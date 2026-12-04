require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
require "ISUI/ISModalDialog"

local MODULE = "WorldItemsManager"
local window
local sequence = 0
local WorldItemsWindow = ISCollapsableWindow:derive("WorldItemsWindow")

local function sortItems(list)
    list:sort(function(a, b)
        if a.item.count ~= b.item.count then return a.item.count > b.item.count end
        return a.item.type < b.item.type
    end)
end

local function sendCommand(player, command, args)
    if isClient() then
        sendClientCommand(player, MODULE, command, args)
    elseif WorldItemsManagerLocalCommand then
        WorldItemsManagerLocalCommand(MODULE, command, player, args)
    else
        print("[WorldItemsManager] Local server logic is unavailable")
    end
end

function WorldItemsWindow:createChildren()
    ISCollapsableWindow.createChildren(self)
    self.list = ISScrollingListBox:new(10, 65, self.width - 20, self.height - 110)
    self.list:initialise()
    self.list:instantiate()
    self.list:setAnchorRight(true)
    self.list:setAnchorBottom(true)
    self.list.itemheight = 32
    self.list.font = UIFont.Small
    self.list.owner = self
    self.list.onItemMouseHover = function(list, row)
        if row then row.tooltip = row.text end
    end
    self.list.doDrawItem = WorldItemsWindow.drawRow
    self.list.onMouseDown = WorldItemsWindow.onRowClick
    self:addChild(self.list)
    self.refresh = ISButton:new(10, self.height - 38, 100, 28, "Refresh", self, WorldItemsWindow.scan)
    self.refresh:initialise()
    self.refresh:instantiate()
    self.refresh:setAnchorTop(false)
    self.refresh:setAnchorBottom(true)
    self:addChild(self.refresh)
    self.deleteBodies = ISButton:new(120, self.height - 38, 150, 28, "DeleteAllBody", self, WorldItemsWindow.confirmDeleteBodies)
    self.deleteBodies:initialise()
    self.deleteBodies:instantiate()
    self.deleteBodies:setAnchorTop(false)
    self.deleteBodies:setAnchorBottom(true)
    self:addChild(self.deleteBodies)
end

function WorldItemsWindow:confirmDeleteBodies()
    if self.busy then return end
    local dialog = ISModalDialog:new(0, 0, 480, 160, "Delete zombie corpses and their contents in scanned areas?", true, self, WorldItemsWindow.onDeleteConfirmed)
    dialog:initialise()
    dialog:addToUIManager()
end

function WorldItemsWindow:onDeleteConfirmed(button)
    if button.internal ~= "YES" or self.busy then return end
    sequence = sequence + 1
    self.request = sequence
    self.busy = true
    self.status = "Deleting zombie corpses..."
    sendCommand(self.player, "deleteBodies", {request = sequence})
end

function WorldItemsWindow:drawRow(y, row, alt)
    local width = self:getWidth() - 20
    self:drawRect(0, y, width, 31, 0.4, alt and 0.16 or 0.09, 0.1, 0.1)
    local label = row.text
    local maxWidth = width - 195
    while #label > 3 and getTextManager():MeasureStringX(UIFont.Small, label) > maxWidth do
        local last = #label
        while last > 1 and label:byte(last) >= 128 and label:byte(last) <= 191 do
            last = last - 1
        end
        label = label:sub(1, last - 1)
    end
    self:drawText(label, 8, y + 7, 1, 1, 1, 1, UIFont.Small)
    local labels = {"One", "Half", "All"}
    for i = 1, 3 do
        local x = width - 180 + (i - 1) * 60
        self:drawRect(x, y + 3, 55, 25, 0.9, 0.16, 0.22, 0.19)
        self:drawRectBorder(x, y + 3, 55, 25, 0.9, 0.5, 0.7, 0.55)
        self:drawTextCentre(labels[i], x + 27, y + 7, 1, 1, 1, 1, UIFont.Small)
    end
    return y + 32
end

function WorldItemsWindow:onRowClick(x, y)
    local index = self:rowAt(x, y)
    local row = self.items[index]
    if not row or self.owner.busy then return end
    local start = self:getWidth() - 20 - 180
    local button = math.floor((x - start) / 60) + 1
    if x < start or button < 1 or button > 3 or (x - start) % 60 >= 55 then return end
    self.owner.busy = true
    self.owner.status = "Taking items..."
    sequence = sequence + 1
    self.owner.request = sequence
    sendCommand(self.owner.player, "take", {type = row.item.type, mode = ({"one", "half", "all"})[button], request = sequence})
end

function WorldItemsWindow:scan()
    sequence = sequence + 1
    self.request = sequence
    self.busy = true
    self.status = "Scanning squares: 0"
    self.scanBatches = {}
    self.scanBatchCount = 0
    self.scanComplete = nil
    self.scanned = 0
    self.list:clear()
    sendCommand(self.player, "scan", {request = sequence})
end

function WorldItemsWindow:prerender()
    ISCollapsableWindow.prerender(self)
    self:drawText(self.status, 12, 38, 1, 1, 1, 1, UIFont.Small)
end

function WorldItemsWindow:close()
    sendCommand(self.player, "close", {})
    self:removeFromUIManager()
    window = nil
end

function WorldItemsWindow:new(player)
    local o = ISCollapsableWindow.new(self, 80, 80, 620, 500)
    o.player = player
    o.title = "World Items Manager"
    o.status = "Scanning squares: 0"
    o.resizable = true
    o.minimumWidth = 500
    o.minimumHeight = 250
    return o
end

local function onKey(key)
    if key ~= Keyboard.KEY_N or not getPlayer() then return end
    if window then window:close(); return end
    window = WorldItemsWindow:new(getPlayer())
    window:initialise()
    window:addToUIManager()
    window:scan()
end

local function finishResults()
    local complete = window.scanComplete
    if not complete or window.scanBatchCount < complete.batches then return end
    sortItems(window.list)
    window.scanComplete = nil
    window.busy = false
    window.status = string.format("Scanned nearby loaded areas (128 tiles, Z -4 to 7) in %.2f s", complete.seconds or 0)
end

local function onServer(module, command, args)
    if module ~= MODULE or not window or not args then return end
    if args.request and args.request ~= window.request then return end
    if command == "results" then
        if not window.scanBatches or window.scanBatches[args.index] then return end
        window.scanBatches[args.index] = true
        window.scanBatchCount = window.scanBatchCount + 1
        for _, entry in ipairs(args.items) do
            local script = getScriptManager():FindItem(entry.type)
            local name = script and script:getDisplayName() or entry.type
            window.list:addItem(name .. "  x" .. tostring(entry.count), entry)
        end
        finishResults()
    elseif command == "complete" then
        window.scanComplete = args
        finishResults()
    elseif command == "progress" then
        if window.busy and not window.scanComplete and args.scanned > (window.scanned or 0) then
            window.scanned = args.scanned
            window.status = string.format("Scanning squares: %d", args.scanned)
        end
    elseif command == "taken" then
        for i, row in ipairs(window.list.items) do
            if row.item.type == args.type then
                if args.remaining <= 0 then
                    window.list:removeItemByIndex(i)
                else
                    row.item.count = args.remaining
                    local script = getScriptManager():FindItem(args.type)
                    local name = script and script:getDisplayName() or args.type
                    row.text = name .. "  x" .. tostring(args.remaining)
                end
                break
            end
        end
        sortItems(window.list)
        window.busy = false
        window.status = string.format("Taken: %d", args.count or 0)
    elseif command == "deleted" then
        window.busy = false
        window.status = string.format("Deleted %d zombie corpses in %.2f s (128 tiles, Z -4 to 7)", args.count or 0, args.seconds or 0)
    end
end

local function updatePlayer(player)
    if player and player:isLocalPlayer() and player:getMaxWeight() ~= 32 then player:setMaxWeight(32) end
end

Events.OnKeyStartPressed.Add(onKey)
Events.OnServerCommand.Add(onServer)
Events.OnPlayerUpdate.Add(updatePlayer)
WorldItemsManagerLocalResponse = onServer
print("[WorldItemsManager] Client loaded")
