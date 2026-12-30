local T = require("vise_test")

local function fixture()
    local C, V = {}, { ai_off = {}, native_jobs = {}, native_fights = {} }
    local deleted, tasks, group_released = {}, {}, false
    local seats = {}
    V.keep_driver = function() end
    V.delete_entity = function(h) deleted[h] = true end
    V.group_release = function() group_released = true; V.group_ped = nil end
    V.ai = function(_, name) table.insert(tasks, name); return true end
    require("leonida_dispatch/renforts/backup")({C=C,V=V,log=function()end,hint=function()end,
        call=function(name) table.insert(tasks, name); return true,true end,
        valid=function(h)return h ~= nil and not deleted[h] end,
        pos=function()return 0,0,0 end,clock=function()return 0 end,stop=function()return nil end,
        speed=function()return V.test_speed or 10 end,dist_between=function()return V.test_far or 10 end,vehicle_of=function(h)return seats[h] end,
        driver_of=function()return nil end,is_dead=function()return false end,handle_buf=function()return buffer.create(16) end,
        follow_blip=function()return 1 end,remove_blip=function()end,rand=function()return 0 end,pick=function(list)return list[1]end})
    return V, deleted, tasks, seats, function()return group_released end
end

T.test("backup: multiple patrol units and a SWAT unit have independent slots", function()
    local V = fixture()
    V.backups.assist = { phase="scene" }
    T.equal(V.unit_refusal("assist"),nil)
    V.backups.assist2 = { phase="scene" }
    T.equal(V.unit_refusal("assist"),nil)
    V.backups.assist3 = { phase="scene" }
    T.truthy(V.unit_refusal("assist") ~= nil)
    T.equal(V.unit_refusal("swat"),nil)
end)

T.test("backup: closing the incident releases the group and removes a stalled spawned unit", function()
    local V, deleted, tasks, _, released = fixture()
    local scene = {}
    V.group_ped = "ped"
    V.backups.assist = { task="assist", phase="scene", ped="ped", car="car", join="in", incident=scene }
    V.native_fights = {{ped="ped",target="suspect"}}
    V.finish_incident_backups(scene)
    T.equal(V.backups.assist,nil)
    T.truthy(released())
    T.equal(#V.native_fights,0)
    V.update_backup_retiring("player",0.5)
    T.truthy(table.find(tasks,"TASK::TASK_ENTER_VEHICLE") ~= nil)
    for _=1,121 do V.update_backup_retiring("player",0.5) end
    T.truthy(deleted.ped)
    T.truthy(deleted.car)
end)

-- the prisoner van used to stay in the road without a driver, the prisoner still inside
local function van()
    local V, deleted, tasks, seats = fixture()
    seats.cop, seats.man = "van", "van"
    V.spawn_in_view = function() return true end
    V.retire_service("van", "cop", "man")
    return V, deleted, tasks, function(seconds) for _ = 1, seconds * 2 do V.update_backup_retiring("player", 0.5) end end
end

T.test("backup: the prisoner van drives off, then van, driver and prisoner are all gone", function()
    local V, deleted, tasks, run = van()
    run(12)
    T.truthy(table.find(tasks, "TASK::TASK_VEHICLE_DRIVE_WANDER") ~= nil)
    T.equal(deleted.van, nil) -- not under your eyes
    V.test_far = 90
    run(1)
    T.truthy(deleted.van and deleted.cop and deleted.man)
end)

T.test("backup: a prisoner van that is blocked never stays planted in the road", function()
    local V, deleted, _, run = van()
    V.test_speed = 0
    run(30)
    T.truthy(deleted.van and deleted.cop and deleted.man)
end)
