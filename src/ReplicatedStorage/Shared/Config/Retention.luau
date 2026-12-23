--!strict
--[[
	Config.Retention
	Rétention partagée serveur + client : réglages généraux et récompenses quotidiennes (7 jours).
	Le délai de rupture de série (48 h) est réservé au serveur (ServerConfig.DAILY_MISSED_SECONDS).
	Les quêtes (liste complète, textes, tirage du jour) sont réservées au serveur :
	voir ServerConfig.Quests.
]]

local Ui = require(script.Parent:WaitForChild("Ui"))

local Retention = {}

local SECONDS_PER_MINUTE = 60

-- Réglages généraux de la rétention.
Retention.Retention = {
	questCount = 3, -- nombre de quêtes actives par jour
}

export type DailyReward = {
	cash: number, -- argent donné
	cookBoostPercent: number, -- réduction du temps de cuisson en % (0 = aucun boost)
	cookBoostSeconds: number,
	tipBoostPercent: number, -- bonus de pourboires en % (0 = aucun bonus)
	tipBoostSeconds: number,
}

-- Les 7 récompenses quotidiennes, de plus en plus fortes.
Retention.DAILY_REWARDS = {
	{ cash = 150, cookBoostPercent = 0, cookBoostSeconds = 0, tipBoostPercent = 0, tipBoostSeconds = 0 },
	{ cash = 250, cookBoostPercent = 0, cookBoostSeconds = 0, tipBoostPercent = 0, tipBoostSeconds = 0 },
	{ cash = 400, cookBoostPercent = 20, cookBoostSeconds = 600, tipBoostPercent = 0, tipBoostSeconds = 0 },
	{ cash = 650, cookBoostPercent = 0, cookBoostSeconds = 0, tipBoostPercent = 25, tipBoostSeconds = 900 },
	{ cash = 1_000, cookBoostPercent = 30, cookBoostSeconds = 900, tipBoostPercent = 0, tipBoostSeconds = 0 },
	{ cash = 1_600, cookBoostPercent = 0, cookBoostSeconds = 0, tipBoostPercent = 40, tipBoostSeconds = 1_200 },
	{ cash = 2_500, cookBoostPercent = 40, cookBoostSeconds = 1_800, tipBoostPercent = 50, tipBoostSeconds = 1_800 },
} :: { DailyReward }

-- Récompense du jour demandé (1 à 7 ; borné si hors limites).
function Retention.getDailyReward(day: number): DailyReward
	local index = math.clamp(math.floor(day), 1, #Retention.DAILY_REWARDS)
	return Retention.DAILY_REWARDS[index]
end

-- Texte court d'une durée de bonus : 600 -> "10 min", 45 -> "45 s".
local function formatBoostDuration(seconds: number): string
	if seconds >= SECONDS_PER_MINUTE and seconds % SECONDS_PER_MINUTE == 0 then
		return string.format("%d min", seconds / SECONDS_PER_MINUTE)
	end
	return string.format("%d s", seconds)
end

-- Description lisible d'une récompense quotidienne ("400 € + cuisson −20 % pendant 10 min").
function Retention.getDailyRewardText(reward: DailyReward): string
	local parts: { string } = {}
	if reward.cash > 0 then
		table.insert(parts, Ui.formatMoney(reward.cash) .. " €")
	end
	if reward.cookBoostPercent > 0 and reward.cookBoostSeconds > 0 then
		table.insert(
			parts,
			string.format(
				"cuisson −%d %% pendant %s",
				reward.cookBoostPercent,
				formatBoostDuration(reward.cookBoostSeconds)
			)
		)
	end
	if reward.tipBoostPercent > 0 and reward.tipBoostSeconds > 0 then
		table.insert(
			parts,
			string.format(
				"pourboires +%d %% pendant %s",
				reward.tipBoostPercent,
				formatBoostDuration(reward.tipBoostSeconds)
			)
		)
	end
	return table.concat(parts, " + ")
end

return Retention
