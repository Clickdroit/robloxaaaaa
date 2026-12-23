--!strict
--[[
	ServerConfig.Retention
	Rétention réservée au serveur : délai au-delà duquel la série quotidienne repart au jour 1.
	Les récompenses quotidiennes affichées restent dans Config.Retention et Config.DAILY_REWARDS.
]]

local Retention = {}

local SECONDS_PER_HOUR = 3600

-- Au-delà de 48 h sans réclamer, la série quotidienne repart au jour 1.
Retention.DAILY_MISSED_SECONDS = 48 * SECONDS_PER_HOUR

return Retention
