local MODULE = "WorldItemsManager"
local RADIUS = 128
local MIN_Z, MAX_Z = -4, 7
local BUDGET = 2000
local CHUNK_SIZE = 8
local PROGRESS_INTERVAL_MS = 500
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
    local chunks, seenChunks = {}, {}
    for _, origin in ipairs(origins) do
        for cy = math.floor((origin.y - RADIUS) / CHUNK_SIZE), math.floor((origin.y + RADIUS) / CHUNK_SIZE) do
            for cx = math.floor((origin.x - RADIUS) / CHUNK_SIZE), math.floor((origin.x + RADIUS) / CHUNK_SIZE) do
                local key = cx .. ":" .. cy
                if not seenChunks[key] then
                    seenChunks[key] = true
                    chunks[#chunks + 1] = {x = cx * CHUNK_SIZE, y = cy * CHUNK_SIZE}
                end
            end
        end
    end
    if not deleting then snapshots[player] = nil end
    local now = getTimestampMs()
    jobs[player] = {request = request, origins = origins, chunks = chunks, chunk = 1, x = 0, y = 0, z = MIN_Z, groups = {}, seen = {}, deleting = deleting, removed = 0, started = now, lastProgress = now, scanned = 0}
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
    if job.x < CHUNK_SIZE then return end
    job.x = 0
    job.y = job.y + 1
    if job.y < CHUNK_SIZE then return end
    job.y = 0
    job.chunk = job.chunk + 1
end

local function inRange(job, x, y)
    for _, origin in ipairs(job.origins) do
        if math.abs(x - origin.x) <= RADIUS and math.abs(y - origin.y) <= RADIUS then return true end
    end
    return false
end

local function finishScan(player, job)
    if job.deleting then
        jobs[player] = nil
        send(player, "deleted", {request = job.request, count = job.removed, seconds = (getTimestampMs() - job.started) / 1000})
        return
    end
    snapshots[player] = job.groups
    local batches, batch = {}, {}
    for kind, group in pairs(job.groups) do
        batch[#batch + 1] = {type = kind, count = #group}
        if #batch >= 40 then
            batches[#batches + 1] = batch
            batch = {}
        end
    end
    if #batch > 0 then batches[#batches + 1] = batch end
    for i, items in ipairs(batches) do
        send(player, "results", {request = job.request, index = i, items = items})
    end
    send(player, "complete", {request = job.request, batches = #batches, seconds = (getTimestampMs() - job.started) / 1000})
    jobs[player] = nil
end

local function takeItems(player, args)
    local snapshot = snapshots[player]
    local group = snapshot and snapshot[args.type]
    if not group then
        send(player, "taken", {request = args.request, type = args.type, count = 0, remaining = 0})
        return
    end
    local amount = args.mode == "one" and 1 or args.mode == "half" and math.ceil(#group / 2) or args.mode == "all" and #group or 0
    local moved = 0
    local kept = {}
    for _, ref in ipairs(group) do
        if moved >= amount then
            kept[#kept + 1] = ref
        else
            local square = getCell():getGridSquare(ref.x, ref.y, ref.z)
            local objects = square and square:getWorldObjects()
            local found, removeRef = false, false
            if objects then
                for i = objects:size() - 1, 0, -1 do
                    local object = objects:get(i)
                    local item = object and object:getItem()
                    if item and item:getID() == ref.id and item:getFullType() == args.type then
                        found = true
                        local removed = square:transmitRemoveItemFromSquare(object)
                        if removed and removed >= 0 then
                            removeRef = true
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
            if square and not found then removeRef = true end
            if not removeRef then kept[#kept + 1] = ref end
        end
    end
    local remaining = #kept
    snapshot[args.type] = remaining > 0 and kept or nil
    send(player, "taken", {request = args.request, type = args.type, count = moved, remaining = remaining})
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
            local cell = getCell()
            local checkedChunk, loaded
            for i = 1, BUDGET do
                local chunk = job.chunks[job.chunk]
                if not chunk then finishScan(player, job); break end
                if checkedChunk ~= job.chunk then
                    checkedChunk = job.chunk
                    -- Preserve the old square lookup for negative coordinates.
                    loaded = chunk.x < 0 or chunk.y < 0 or cell:getChunkForGridSquare(chunk.x, chunk.y, 0) ~= nil
                end
                if not loaded then
                    job.chunk = job.chunk + 1
                    job.x, job.y, job.z = 0, 0, MIN_Z
                else
                    local x, y = chunk.x + job.x, chunk.y + job.y
                    if job.z == MIN_Z then job.inRange = inRange(job, x, y) end
                    if job.inRange then
                        addSquare(job, cell:getGridSquare(x, y, job.z))
                        job.scanned = job.scanned + 1
                    end
                    advance(job)
                end
            end
            if jobs[player] == job and not job.deleting then
                local now = getTimestampMs()
                if now - job.lastProgress >= PROGRESS_INTERVAL_MS then
                    job.lastProgress = now
                    send(player, "progress", {request = job.request, scanned = job.scanned})
                end
            end
        end
    end
end

Events.OnClientCommand.Add(onCommand)
Events.OnTick.Add(onTick)
WorldItemsManagerLocalCommand = onCommand
