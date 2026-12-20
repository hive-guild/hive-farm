-- Shared by the HUD preview and the Forever tests. The two drops and the result have distinct icons.
return function(env)
    local sangLink = "|cff0070dd|Hitem:9379::::::::60:::::::|h[Sang'thraze the Deflector]|h|r"
    local jangLink = "|cff0070dd|Hitem:11086::::::::60:::::::|h[Jang'thraze the Protector]|h|r"
    local sulLink  = "|cffa335ee|Hitem:9372::::::::60:::::::|h[Sul'thraze the Lasher]|h|r"
    env.state.items[9379] = {
        id = 9379, name = "Sang'thraze the Deflector", link = sangLink,
        quality = 3, icon = 135355, sellPrice = 26383, classID = 2, subClassID = 7, bindType = 1, ilvl = 50, minLevel = 44,
    }
    env.state.items[11086] = {
        id = 11086, name = "Jang'thraze the Protector", link = jangLink,
        quality = 3, icon = 135353, sellPrice = 27403, classID = 2, subClassID = 7, bindType = 1, ilvl = 50, minLevel = 45,
    }
    env.state.items[9372] = {
        id = 9372, name = "Sul'thraze the Lasher", link = sulLink,
        quality = 4, icon = 135350, sellPrice = 63136, classID = 2, subClassID = 8, bindType = 1, ilvl = 55, minLevel = 50,
    }
    return sangLink, jangLink, sulLink
end
