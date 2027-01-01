std = "lua51"
max_line_length = 180
self = false
files["HIVEFarm"] = {
    globals = {
        "HIVEFarmDB",
        "HIVEFarmAPI",
        "SLASH_HIVEFARM1", "SLASH_HIVEFARM2",
        "SlashCmdList",
        "HIVEFarm_OnAddonCompartmentClick",
        "HIVEFarm_OnAddonCompartmentEnter",
        "HIVEFarm_OnAddonCompartmentLeave",
    },
    read_globals = {
        "CreateFrame", "UIParent", "GetTime", "GetServerTime", "time", "date",
        "C_Timer", "C_Item", "C_Container", "C_EquipmentSet", "C_ChatInfo", "C_TooltipInfo",
        "ItemLocation", "INVSLOT_FIRST_EQUIPPED", "INVSLOT_LAST_EQUIPPED", "SpellIsTargeting",
        "GetInventoryItemID", "GetInventoryItemLink", "GetInventoryItemCooldown", "GetLootRollItemLink", "GetLootRollItemInfo",
        "C_Spell", "C_SpellBook", "IsPlayerSpell", "GetSpellInfo",
        "IsInInstance", "GetInstanceInfo", "ResetInstances", "GetRealZoneText", "GetZoneText",
        "GetMoney", "InCombatLockdown", "UnitAffectingCombat", "UnitIsDeadOrGhost", "UnitIsAFK", "IsResting", "UnitName", "UnitGUID", "UnitClass", "UnitLevel", "GetRealmName",
        "CanMerchantRepair", "GetRepairAllCost", "CursorHasItem", "GetCursorInfo", "ClearCursor", "DeleteCursorItem", "EquipCursorItem",
        "GetNumBuybackItems", "GetBuybackItemInfo", "GetBuybackItemLink",
        "IsInGroup", "IsInRaid", "GetNumGroupMembers", "UnitIsGroupLeader", "IsShiftKeyDown",
        "UnitIsConnected", "UnitIsVisible", "UnitPosition", "GetSubZoneText",
        "GetLocale", "GetPhysicalScreenSize", "GetCursorPosition", "GetItemInfo", "GetItemInfoInstant",
        "UISpecialFrames",
        "UnitCanAttack", "UnitExists", "UnitIsDead", "UnitIsPlayer", "UnitIsTapDenied", "UnitClassification", "UnitIsUnit",
        "SetPortraitTexture", "C_NamePlate", "CreateColor",
        "hooksecurefunc", "issecretvalue", "PlaySound", "PlaySoundFile", "SOUNDKIT",
        "RegisterStateDriver", "UnregisterStateDriver",
        "ERR_TOO_MANY_INSTANCES", "INSTANCE_RESET_SUCCESS", "INSTANCE_RESET_FAILED",
        "INSTANCE_RESET_FAILED_OFFLINE", "INSTANCE_RESET_FAILED_ZONING",
        "LOOT_ITEM_SELF", "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF", "LOOT_ITEM_PUSHED_SELF_MULTIPLE",
        "LOOT_ITEM_BONUS_ROLL_SELF", "LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE",
        "LOOT_ITEM_CREATED_SELF", "LOOT_ITEM_CREATED_SELF_MULTIPLE",
        "GOLD_AMOUNT", "SILVER_AMOUNT", "COPPER_AMOUNT",
        "NUM_BAG_SLOTS", "NUM_TOTAL_EQUIPPED_BAG_SLOTS",
        "TSM_API", "Auctionator", "NaowhForever", "AuctionDB", "AucAdvanced", "aux", "Atr_GetAuctionPrice",
    },
}
files["HIVEFarm/Locale.lua"] = { max_line_length = false }
files["tests"] = {
    max_line_length = false,
    globals = { "arg" },
}
