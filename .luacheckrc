std = "lua51"
max_line_length = 180
self = false
files["HIVEFarm"] = {
    globals = {
        "HIVEFarmDB",
        "SLASH_HIVEFARM1", "SLASH_HIVEFARM2",
        "SlashCmdList",
        "HIVEFarm_OnAddonCompartmentClick",
        "HIVEFarm_OnAddonCompartmentEnter",
        "HIVEFarm_OnAddonCompartmentLeave",
    },
    read_globals = {
        "CreateFrame", "UIParent", "Minimap", "GetTime", "GetServerTime", "time", "date",
        "C_Timer", "C_Item", "C_Container", "C_AddOns", "C_ClassColor", "C_ColorOverrides", "C_ChatInfo", "C_TooltipInfo",
        "C_Spell", "C_SpellBook", "IsPlayerSpell", "GetSpellInfo",
        "IsInInstance", "GetInstanceInfo", "ResetInstances", "GetRealZoneText", "GetZoneText",
        "GetMoney", "InCombatLockdown", "UnitAffectingCombat", "UnitIsDeadOrGhost", "UnitIsAFK", "IsResting", "UnitName", "UnitClass", "GetRealmName",
        "CanMerchantRepair", "GetRepairAllCost", "MerchantFrame", "CursorHasItem", "DeleteCursorItem",
        "IsInGroup", "IsInRaid", "GetNumGroupMembers", "UnitIsGroupLeader", "IsShiftKeyDown", "IsControlKeyDown",
        "GetLocale", "GetPhysicalScreenSize", "GetCursorPosition", "GetItemInfo", "GetItemInfoInstant",
        "GameFontNormal", "GameFontNormalLarge", "GameTooltip", "UISpecialFrames", "MinimapShapes",
        "hooksecurefunc", "issecretvalue", "Settings", "SettingsPanel", "HideUIPanel", "PlaySound", "SOUNDKIT",
        "RegisterStateDriver", "UnregisterStateDriver",
        "ERR_TOO_MANY_INSTANCES", "ERR_ITEM_LOCKED", "LOCKED", "INSTANCE_RESET_SUCCESS", "INSTANCE_RESET_FAILED",
        "INSTANCE_RESET_FAILED_OFFLINE", "INSTANCE_RESET_FAILED_ZONING",
        "LOOT_ITEM_SELF", "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF", "LOOT_ITEM_PUSHED_SELF_MULTIPLE",
        "LOOT_ITEM_BONUS_ROLL_SELF", "LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE",
        "GOLD_AMOUNT", "SILVER_AMOUNT", "COPPER_AMOUNT",
        "NUM_BAG_SLOTS", "Enum", "Item",
        "TSM_API", "Auctionator", "NaowhForever", "AucAdvanced", "aux", "Atr_GetAuctionPrice", "Atr_CalcDisenchantPrice",
    },
}
files["HIVEFarm/Locale.lua"] = { max_line_length = false }
files["tests"] = {
    max_line_length = false,
    globals = { "arg" },
    read_globals = { "setfenv", "loadfile", "unpack" },
}
