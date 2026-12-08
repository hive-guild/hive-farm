-- Media.lua: fonts (OFL HIVE Highway + Overpass Bold — never Expressway) and brand assets.
local _, ns = ...

local Media = {}
ns.Media = Media

local BASE = "Interface\\AddOns\\HIVEFarm\\Media\\"
Media.FONT_BODY = BASE .. "HIVEHighway.ttf"
Media.FONT_NUM = BASE .. "Overpass-Bold.ttf"
Media.ICON = BASE .. "Brand\\icon"
Media.WORDMARK = BASE .. "Brand\\wordmark"
Media.WORDMARK_COORDS = { 0, 153 / 256, 0, 36 / 64 }
Media.WORDMARK_RATIO = 153 / 36

function Media.SetFont(fs, size, isNum, flags)
    if not fs or not fs.SetFont then return end
    local face = isNum and Media.FONT_NUM or Media.FONT_BODY
    local ok = pcall(fs.SetFont, fs, face, size or 13, flags or "")
    if not ok then
        local fallback = _G.GameFontNormal and _G.GameFontNormal:GetFont()
        if fallback then pcall(fs.SetFont, fs, fallback, size or 13, flags or "") end
    end
end
