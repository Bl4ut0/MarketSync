-- =============================================================
-- MarketSync - Localization core
--
-- Text lookup:  MarketSync.L(key, ...)
--   Returns the text for the active language. Keys that a language
--   file does not define fall back to English (enUS). Extra arguments
--   are applied with string.format.
--
-- Language files live in Locales/<code>.lua and register themselves:
--   MarketSync.Locale.Register("deDE", { KEY = "text", ... })
--
-- Active language:
--   MarketSyncDB.Language = "auto" (default) -> the game client locale
--   MarketSyncDB.Language = "<code>"          -> that language
-- The game client locale is read with GetLocale(). enGB uses the
-- English strings. "pirate" is never chosen automatically.
--
-- Only user-facing text is translated. Item names, auction house
-- names, data pack keys and realm/character identifiers are data and
-- are never passed through this lookup.
-- =============================================================

MarketSync = MarketSync or {}

local Locale = {}
MarketSync.Locale = Locale

Locale.packs = {}

-- Languages offered in the settings dropdown, in display order.
-- Names are written in each language so a speaker can find theirs.
Locale.LANGUAGES = {
    { code = "enUS",   name = "English" },
    { code = "deDE",   name = "Deutsch" },
    { code = "frFR",   name = "Français" },
    { code = "esES",   name = "Español (España)" },
    { code = "esMX",   name = "Español (Latinoamérica)" },
    { code = "itIT",   name = "Italiano" },
    { code = "ptBR",   name = "Português (Brasil)" },
    { code = "ruRU",   name = "Русский" },
    { code = "koKR",   name = "한국어" },
    { code = "zhCN",   name = "简体中文" },
    { code = "zhTW",   name = "繁體中文" },
    { code = "jaJP",   name = "日本語" },
    { code = "plPL",   name = "Polski" },
    { code = "trTR",   name = "Türkçe" },
    { code = "pirate", name = "Pirate (English)" },
}

-- Game client locales that map onto a language file.
local CLIENT_ALIASES = { enGB = "enUS" }

-- Registers the strings for one language. Called by each language file.
function Locale.Register(code, strings)
    Locale.packs[code] = strings
end

function Locale.IsSupported(code)
    return code ~= nil and Locale.packs[code] ~= nil
end

-- The language the game client is set to, or enUS when unknown.
function Locale.GetClientLocale()
    local raw = (type(GetLocale) == "function" and GetLocale()) or "enUS"
    raw = CLIENT_ALIASES[raw] or raw
    if Locale.IsSupported(raw) then return raw end
    return "enUS"
end

-- The saved preference: "auto" or a language code.
function Locale.GetPreference()
    local pref = MarketSyncDB and MarketSyncDB.Language
    if type(pref) == "string" and Locale.IsSupported(pref) then return pref end
    return "auto"
end

-- The language used for lookups right now.
function Locale.GetActiveCode()
    local pref = Locale.GetPreference()
    if pref ~= "auto" then return pref end
    return Locale.GetClientLocale()
end

-- Saves the preference. Windows that were already built keep their
-- text until /reload, so callers should show a reload hint.
function Locale.SetPreference(code)
    if not MarketSyncDB then return end
    if code == nil or code == "auto" or not Locale.IsSupported(code) then
        MarketSyncDB.Language = "auto"
    else
        MarketSyncDB.Language = code
    end
end

-- Text lookup with English fallback.
function MarketSync.L(key, ...)
    local active = Locale.packs[Locale.GetActiveCode()]
    local text = active and active[key]
    if text == nil then
        text = Locale.packs.enUS and Locale.packs.enUS[key]
    end
    if text == nil then
        return key
    end
    if select("#", ...) > 0 then
        local ok, formatted = pcall(string.format, text, ...)
        if ok then return formatted end
    end
    return text
end
