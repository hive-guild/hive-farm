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
        "C_Timer", "C_Item", "C_Container", "C_AddOns", "C_ClassColor", "C_ColorOverrides",
        "IsInInstance", "GetInstanceInfo", "ResetInstances",
        "GetMoney", "InCombatLockdown", "UnitAffectingCombat", "UnitIsDeadOrGhost", "UnitName", "UnitClass", "GetRealmName",
        "CanMerchantRepair", "GetRepairAllCost",
        "IsInGroup", "IsInRaid", "UnitIsGroupLeader", "IsShiftKeyDown", "IsControlKeyDown",
        "GetLocale", "GetPhysicalScreenSize", "GetCursorPosition", "GetItemInfo", "GetItemInfoInstant",
        "GameFontNormal", "GameFontNormalLarge", "GameTooltip", "UISpecialFrames", "MinimapShapes",
        "hooksecurefunc", "issecretvalue", "Settings", "SettingsPanel", "HideUIPanel", "PlaySound",
        "ERR_TOO_MANY_INSTANCES", "INSTANCE_RESET_SUCCESS", "INSTANCE_RESET_FAILED",
        "INSTANCE_RESET_FAILED_OFFLINE", "INSTANCE_RESET_FAILED_ZONING",
        "NUM_BAG_SLOTS", "Enum", "Item",
        "TSM_API", "Auctionator", "AucAdvanced", "aux", "Atr_GetAuctionPrice", "Atr_CalcDisenchantPrice",
    },
}
files["HIVEFarm/Locale.lua"] = { max_line_length = false }
files["tests"] = {
    max_line_length = false,
    globals = { "arg" },
    read_globals = { "setfenv", "loadfile", "unpack" },
}
