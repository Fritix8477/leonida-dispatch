local T = require("vise_test")

T.test("garage: old OFF livery does not remove a selected police preset", function()
    local C,V = {},{hex=function(s)return s end,unhex=function(s)return s end}
    local parts = { [0x805D8F10]=0x95751F71, [0x8AC08784]=0x9D6D6B4C, [0xFDB508CB]=0x07446F7B }
    require("leonida_patrol_shop")({C=C,V=V,log=function()end,hint=function()end,valid=function()return true end,
        call=function(name,_,_,slot)
            if name == "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE" then return true,parts[slot] or 0 end
            return true,true
        end})
    V.shop_looks.D879B1C4 = {off={"livery"}}
    local job = V.shop_look_job("car","0xAB8A9425D879B1C4","D879B1C4")
    T.equal(#job.ops,0)
    V.shop_looks.D879B1C4 = {livery="66413F71"}
    job = V.shop_look_job("car","0xAB8A9425D879B1C4","D879B1C4")
    T.equal(#job.ops,2)
    T.equal(job.ops[1][2],0x95751F71)
    T.equal(job.ops[2][2],0x66413F71)
end)

T.test("garage: Montagne exposes the original 22 liveries even when the slot is unreadable", function()
    local C,V = {},{hex=function(s)return s end,unhex=function(s)return s end,
        shop_offer=function() return {name="Montagne"} end,show_aim=function() end}
    require("leonida_patrol_shop")({C=C,V=V,log=function()end,hint=function()end,valid=function()return true end,
        call=function(name)
            if name == "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE" then return true,0 end
            return true,true
        end})
    local s = { look_key="D879B1C4" }
    T.equal(V.shop_start(s,"car","0xAB8A9425D879B1C4"),true)
    T.equal(#s.shop.liveries,22)
    T.equal(#V.shop_paints,16)
    T.truthy(s.shop.liv > 0)
    local found = false
    for _, row in s.shop.rows do if row.id == "livery" then found = true end end
    T.truthy(found)
    V.shop_looks.D879B1C4 = {livery="66413F71"}
    local job = V.shop_look_job("car","0xAB8A9425D879B1C4","D879B1C4")
    T.equal(job.ops[#job.ops][2],0x66413F71)
end)
