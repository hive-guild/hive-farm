-- Media.lua: OFL 1.1 Inter typography (crisp on WoW UI scales — never Expressway),
-- chosen 2C brand logo (128x128 TGA), 64x64 vector UI icons and obsidian sheen.
local _, ns = ...

local Media = {}
ns.Media = Media

local BASE = "Interface\\AddOns\\HIVEFarm\\Media\\"
Media.FONT_BODY   = BASE .. "Fonts\\Inter-Regular.ttf"
Media.FONT_STRONG = BASE .. "Fonts\\Inter-SemiBold.ttf"
Media.FONT_NUM    = BASE .. "Fonts\\Inter-SemiBold.ttf"

Media.ICON = BASE .. "Brand\\icon"
Media.WORDMARK = BASE .. "Brand\\wordmark"
Media.WORDMARK_COORDS = { 0, 153 / 256, 0, 36 / 64 }
Media.WORDMARK_RATIO = 153 / 36
Media.SHEEN = BASE .. "Shapes\\sheen"

local iconCache = {}
function Media.Icon(name)
    if not name then return nil end
    local path = iconCache[name]
    if not path then
        path = BASE .. "Icons\\" .. name
        iconCache[name] = path
    end
    return path
end

-- Crisp minification for every addon texture: 64px icons / 128px logo are drawn at 12-28 UI units,
-- so sample from mipmaps (TRILINEAR) instead of 4-texel bilinear taps that alias thin strokes.
-- Falls back to the plain call if the client rejects the extended signature.
function Media.SetTex(tex, path)
    if not tex or not tex.SetTexture then return end
    if path ~= nil then
        local ok = pcall(tex.SetTexture, tex, path, "CLAMP", "CLAMP", "TRILINEAR")
        if ok then return end
    end
    tex:SetTexture(path)
end

function Media.SetIcon(tex, name)
    Media.SetTex(tex, Media.Icon(name))
end

-- style: "body" (default) | "strong" | "num" | "caps"
function Media.SetFont(fs, size, style, flags)
    if not fs or not fs.SetFont then return end
    local sz = math.max(12, size or 13)
    local face = Media.FONT_BODY
    if style == true or style == "num" or style == "strong" or style == "caps" then
        face = Media.FONT_STRONG
    end
    local ok = pcall(fs.SetFont, fs, face, sz, flags or "")
    if not ok then
        local fallback = _G.GameFontNormal and _G.GameFontNormal:GetFont()
        if fallback then pcall(fs.SetFont, fs, fallback, sz, flags or "") end
    end
end
