-- Ensures the authoritative context exists before alphabetically-loaded engines.
if isClient() and not isServer() then return end
require "ZRZ_Server"
require "ZRZ_SafehouseProtection"
