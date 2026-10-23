local ZRZ = ZonesRefugioZ
if ZRZ._outpostConstantsLoaded then return end
ZRZ._outpostConstantsLoaded = true

ZRZ.OUTPOSTS_MODULE = "ZonesRefugioZOutposts"
ZRZ.OUTPOSTS_SCHEMA_VERSION = 1
ZRZ.OUTPOSTS_STORE_KEY = "ZonesRefugioZ_Outposts_State"

-- B42's getFileWriter only allows writing files whose extension is in the
-- engine's ALLOWED_FILE_EXTENSIONS set (ini/cfg/txt/log) -- .lua is rejected
-- (returns a null writer, silently no-op'ing every save). These files are
-- plain Lua source ("return {...}") read back with ZRZ.parseSerializedTable
-- (see ZRZ_Shared.lua) regardless of extension, so .ini is safe and restores
-- the ability to actually persist.
ZRZ.EDITABLE_OUTPOSTS_FILE = "ZonesRefugioZ_outposts.ini"
ZRZ.EDITABLE_OUTPOST_TYPES_FILE = "ZonesRefugioZ_outpost_types.ini"
ZRZ.EDITABLE_OUTPOST_LOOT_FILE = "ZonesRefugioZ_outpost_loot.ini"
ZRZ.EDITABLE_OUTPOST_SHOPS_FILE = "ZonesRefugioZ_outpost_shops.ini"

ZRZ.OUTPOST_TYPES = {
    "fuel",
    "food",
    "medical",
    "ammo",
    "workshop",
    "agriculture",
    "materials",
    "tools",
    "fishing",
}
