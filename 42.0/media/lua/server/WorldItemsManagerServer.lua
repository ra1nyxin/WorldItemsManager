local MODULE = "WorldItemsManager"
local RADIUS = 128
local MIN_Z, MAX_Z = -4, 7
local BUDGET = 2000
local jobs = {}
local snapshots = {}

local function send(player, command, args)
    if isServer() then
        sendServerCommand(player, MODULE, command, args)
    elseif WorldItemsManagerLocalResponse then
        WorldItemsManagerLocalResponse(MODULE, command, args)
    end
end

local function startScan(player, request, deleting)
    local players = getOnlinePlayers()
    local origins = {}
    if players then
        for i = 0, players:size() - 1 do
            local p = players:get(i)
            if p then
                origins[#origins + 1] = {x = math.floor(p:getX()), y = math.floor(p:getY())}
            end
        end
    end
    if not isServer() and #origins == 0 then
        origins[1] = {x = math.floor(player:getX()), y = math.floor(player:getY())}
    end
    if #origins == 0 then return end
    snapshots[player] = nil
    jobs[player] = {request = request, origins = origins, origin = 1, x = -RADIUS, y = -RADIUS, z = MIN_Z, groups = {}, seen = {}, deleting = deleting, removed = 0, started = getTimestampMs()}
end

local function addSquare(job, square)
    if not square then return end
    if job.deleting then
        local bodies = square:getDeadBodys()
        if bodies then
            for i = bodies:size() - 1, 0, -1 do
                local body = bodies:get(i)
                if body and body:isZombie() and not body:isPlayer() and not body:isAnimal() then
                    square:removeCorpse(body, false)
                    job.removed = job.removed + 1
                end
            end
        end
        return
    end
    local objects = square:getWorldObjects()
    if not objects then return end
    for i = 0, objects:size() - 1 do
        local object = objects:get(i)
        local item = object and object:getItem()
        if item then
            local id = item:getID()
            if not job.seen[id] then
                job.seen[id] = true
                local kind = item:getFullType()
                local group = job.groups[kind]
                if not group then group = {}; job.groups[kind] = group end
                group[#group + 1] = {x = square:getX(), y = square:getY(), z = square:getZ(), id = id}
            end
        end
    end
end

local function advance(job)
    job.z = job.z + 1
    if job.z <= MAX_Z then return end
    job.z = MIN_Z
    job.x = job.x + 1
    if job.x <= RADIUS then return end
    job.x = -RADIUS
    job.y = job.y + 1
    if job.y <= RADIUS then return end
    job.y = -RADIUS
    job.origin = job.origin + 1
end

local function finishScan(player, job)
    if job.deleting then
        jobs[player] = nil
        send(player, "deleted", {request = job.request, count = job.removed, seconds = (getTimestampMs() - job.started) / 1000})
        return
    end
    snapshots[player] = job.groups
    local batch = {}
    for kind, group in pairs(job.groups) do
        batch[#batch + 1] = {type = kind, count = #group}
        if #batch >= 40 then
            send(player, "results", {request = job.request, items = batch})
            batch = {}
        end
    end
    if #batch > 0 then send(player, "results", {request = job.request, items = batch}) end
    send(player, "complete", {request = job.request, seconds = (getTimestampMs() - job.started) / 1000})
    jobs[player] = nil
end

local function takeItems(player, args)
    local snapshot = snapshots[player]
    local group = snapshot and snapshot[args.type]
    if not group then return end
    local amount = args.mode == "one" and 1 or args.mode == "half" and math.ceil(#group / 2) or args.mode == "all" and #group or 0
    local moved = 0
    for _, ref in ipairs(group) do
        if moved >= amount then break end
        local square = getCell():getGridSquare(ref.x, ref.y, ref.z)
        local objects = square and square:getWorldObjects()
        if objects then
            for i = objects:size() - 1, 0, -1 do
                local object = objects:get(i)
                local item = object and object:getItem()
                if item and item:getID() == ref.id and item:getFullType() == args.type then
                    local removed = square:transmitRemoveItemFromSquare(object)
                    if removed and removed >= 0 then
                        item:setWorldItem(nil)
                        local added = player:getInventory():AddItem(item)
                        if added then
                            if isServer() then sendAddItemToContainer(player:getInventory(), item) end
                            moved = moved + 1
                        else
                            print("[WorldItemsManager] Failed to add item to inventory: " .. tostring(ref.id))
                        end
                    end
                    break
                end
            end
        end
    end
    send(player, "taken", {count = moved})
    startScan(player, args.request)
end

local function onCommand(module, command, player, args)
    if module ~= MODULE or not player or not args then return end
    if command == "scan" then
        startScan(player, args.request)
    elseif command == "deleteBodies" then
        startScan(player, args.request, true)
    elseif command == "take" and type(args.type) == "string" then
        takeItems(player, args)
    elseif command == "close" then
        jobs[player] = nil
        snapshots[player] = nil
    end
end

local function onTick()
    local players = getOnlinePlayers()
    local online = {}
    if players then
        for i = 0, players:size() - 1 do
            local player = players:get(i)
            if player then
                online[player] = true
                if player:getMaxWeight() ~= 32 then player:setMaxWeight(32) end
            end
        end
    end
    if not isServer() then
        local player = getSpecificPlayer(0)
        if player then online[player] = true end
    end
    for player in pairs(snapshots) do
        if not online[player] then snapshots[player] = nil end
    end
    for player, job in pairs(jobs) do
        if not online[player] then
            jobs[player] = nil
            snapshots[player] = nil
        else
            for i = 1, BUDGET do
                local origin = job.origins[job.origin]
                if not origin then finishScan(player, job); break end
                addSquare(job, getCell():getGridSquare(origin.x + job.x, origin.y + job.y, job.z))
                advance(job)
            end
        end
    end
end

Events.OnClientCommand.Add(onCommand)
Events.OnTick.Add(onTick)
WorldItemsManagerLocalCommand = onCommand
