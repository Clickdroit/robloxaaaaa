--!strict
--[[
	Config
	Ce module contient tous les réglages du jeu, au même endroit.
	Le serveur l'utilise pour calculer l'argent et les prix.
	Le client le lit seulement pour afficher les bons textes.
]]

export type DailyRewardDef = {
	cash: number,
	cookBoost: number,
	cookBoostSeconds: number,
	tipBoost: number,
	tipBoostSeconds: number,
}

export type DailyQuestTier = {
	target: number,
	reward: number,
}

export type DailyQuestDef = {
	key: string,
	kind: string,
	target: number,
	reward: number,
	text: string,
}

local Config = {}

------------------------------------------------------------------------------
-- Parcelles
------------------------------------------------------------------------------

-- Nombre de parcelles disponibles sur un serveur.
-- Les joueurs en plus attendent qu'une parcelle se libère.
-- Le sol s'élargit tout seul si tu augmentes ce nombre.
Config.MAX_PLOTS = 6

-- Distance entre le centre de deux parcelles (en studs).
Config.PLOT_SPACING = 40

-- Largeur et profondeur d'une parcelle (en studs).
Config.PLOT_SIZE = 32

------------------------------------------------------------------------------
-- Argent et four à pizza (les pizzas à servir)
------------------------------------------------------------------------------

-- Argent donné à l'arrivée.
Config.STARTING_MONEY = 0

-- Plafond de sécurité pour l'argent (bien en dessous de la limite exacte des nombres).
Config.MAX_MONEY = 1_000_000_000_000_000

-- Niveau maximal du four.
Config.MAX_OVEN_LEVEL = 50

-- Valeur d'une pizza au niveau 1.
Config.BASE_PIZZA_VALUE = 5

-- Temps d'attente visé, en secondes, pour acheter l'amélioration suivante.
-- 10 s au niveau 1, puis jusqu'à 600 s (10 min) au niveau maximal.
Config.OVEN_WAIT_MIN_SECONDS = 10
Config.OVEN_WAIT_MAX_SECONDS = 600

-- Temps entre deux tics de cuisson (en secondes).
Config.PRODUCTION_TICK = 0.1

-- Valeur d'une pizza servie pour un niveau de four donné.
-- Elle augmente plus vite qu'avant : 5 × niveau^1,5, arrondi à l'euro inférieur.
-- Niveau 1 = 5 €, niveau 2 = 14 €, niveau 10 = 158 €, niveau 50 = 1 767 €.
function Config.getPizzaValue(ovenLevel: number): number
	return math.floor(Config.BASE_PIZZA_VALUE * ovenLevel ^ 1.5)
end

-- Temps d'attente visé (en secondes) pour passer au niveau suivant du four.
-- Il augmente avec le niveau : 10 s au niveau 1, 600 s (10 min) au niveau 50.
function Config.getOvenWaitSeconds(ovenLevel: number): number
	local clampedLevel = math.clamp(ovenLevel, 1, Config.MAX_OVEN_LEVEL)
	local ratio = (clampedLevel - 1) / (Config.MAX_OVEN_LEVEL - 1)
	return Config.OVEN_WAIT_MIN_SECONDS + (Config.OVEN_WAIT_MAX_SECONDS - Config.OVEN_WAIT_MIN_SECONDS) * ratio
end

-- Prix pour passer au niveau suivant du four.
-- On vise le temps d'attente ci-dessus, en supposant que le joueur sert chaque pizza
-- dès qu'elle est prête : prix = revenu par seconde × temps d'attente.
-- Niveau 1 -> 2 = 25 €, niveau 2 -> 3 = 154 €, niveau 10 -> 11 = 9 351 €...
function Config.getOvenPrice(ovenLevel: number): number
	local intervalSeconds = Config.BASE_PIZZA_INTERVAL_TENTHS / 10
	local incomePerSecond = Config.getPizzaValue(ovenLevel) / intervalSeconds
	return math.floor(incomePerSecond * Config.getOvenWaitSeconds(ovenLevel))
end

------------------------------------------------------------------------------
-- Comptoir (vitesse de cuisson) et présentoir (pizzas prêtes)
------------------------------------------------------------------------------

-- Temps de cuisson d'une pizza au comptoir niveau 1, en dixièmes de seconde.
Config.BASE_PIZZA_INTERVAL_TENTHS = 20

-- Gain de vitesse par niveau de comptoir (en dixièmes de seconde).
Config.COUNTER_STEP_TENTHS = 2

-- Temps de cuisson minimal, même au niveau maximal du comptoir.
Config.MIN_PIZZA_INTERVAL_TENTHS = 6

-- Niveau maximal et prix de base du comptoir.
Config.COUNTER_MAX_LEVEL = 8
Config.COUNTER_BASE_PRICE = 30

-- Pizzas prêtes en plus du présentoir (niveau 1 = 2 + 1 = 3 pizzas).
Config.BASE_MAX_READY = 2

-- Niveau maximal et prix de base du présentoir.
Config.DISPLAY_MAX_LEVEL = 5
Config.DISPLAY_BASE_PRICE = 50

-- Temps de cuisson d'une pizza pour un niveau de comptoir donné (en dixièmes).
-- Comptoir 1 = 20 (2 s), 2 = 18 (1,8 s)... jusqu'à 6 (0,6 s).
function Config.getPizzaIntervalTenths(counterLevel: number): number
	return math.max(
		Config.MIN_PIZZA_INTERVAL_TENTHS,
		Config.BASE_PIZZA_INTERVAL_TENTHS - Config.COUNTER_STEP_TENTHS * (counterLevel - 1)
	)
end

-- Formate un temps en dixièmes de seconde (20 -> "2 s", 18 -> "1,8 s", 6 -> "0,6 s").
function Config.formatInterval(tenths: number): string
	local whole = math.floor(tenths / 10)
	local remainder = tenths % 10
	if remainder == 0 then
		return string.format("%d s", whole)
	end
	return string.format("%d,%d s", whole, remainder)
end

-- Nombre maximal de pizzas prêtes pour un niveau de présentoir donné.
-- Présentoir 1 = 3 pizzas, présentoir 5 = 7 pizzas.
function Config.getMaxReady(displayLevel: number): number
	return Config.BASE_MAX_READY + displayLevel
end

-- Prix pour passer au niveau suivant du comptoir.
function Config.getCounterPrice(counterLevel: number): number
	return Config.COUNTER_BASE_PRICE * counterLevel
end

-- Prix pour passer au niveau suivant du présentoir.
function Config.getDisplayPrice(displayLevel: number): number
	return Config.DISPLAY_BASE_PRICE * displayLevel
end

------------------------------------------------------------------------------
-- Sons et affichage (étape 4)
------------------------------------------------------------------------------

-- Identifiants audio Roblox ("rbxassetid://...") ou "" pour désactiver.
Config.SOUND_COIN = ""
Config.SOUND_UPGRADE = ""

-- Formate un montant entier avec un espace tous les 3 chiffres (ex: 1250 -> "1 250").
function Config.formatMoney(amount: number): string
	local rounded = math.floor(math.abs(amount) + 0.5)
	local str = tostring(rounded)
	local formatted = str:reverse():gsub("(%d%d%d)", "%1 "):reverse():gsub("^ ", "")
	if amount < 0 then
		return "-" .. formatted
	end
	return formatted
end

------------------------------------------------------------------------------
-- Rétention : récompense quotidienne (7 jours)
------------------------------------------------------------------------------

-- Si le joueur reste plus de 48 h sans réclamer, sa série repart au jour 1.
Config.DAILY_RESET_SECONDS = 48 * 3600

-- Une récompense par jour (index 1 à 7). La valeur augmente chaque jour :
-- argent, boost temporaire de cuisson et bonus temporaire de pourboires.
local DAILY_REWARDS: { DailyRewardDef } = {
	{ cash = 50, cookBoost = 1, cookBoostSeconds = 0, tipBoost = 1, tipBoostSeconds = 0 },
	{ cash = 100, cookBoost = 1, cookBoostSeconds = 0, tipBoost = 1, tipBoostSeconds = 0 },
	{ cash = 150, cookBoost = 1.5, cookBoostSeconds = 300, tipBoost = 1, tipBoostSeconds = 0 },
	{ cash = 250, cookBoost = 1, cookBoostSeconds = 0, tipBoost = 2, tipBoostSeconds = 300 },
	{ cash = 350, cookBoost = 2, cookBoostSeconds = 300, tipBoost = 1, tipBoostSeconds = 0 },
	{ cash = 500, cookBoost = 2, cookBoostSeconds = 600, tipBoost = 1, tipBoostSeconds = 0 },
	{ cash = 1000, cookBoost = 2, cookBoostSeconds = 600, tipBoost = 2, tipBoostSeconds = 600 },
}
Config.DAILY_REWARDS = DAILY_REWARDS
Config.DAILY_REWARD_COUNT = #DAILY_REWARDS
Config.DAILY_BOOST_MAX = 10

-- Formate un multiplicateur en texte français (1.5 -> "1,5").
function Config.formatMultiplier(multiplier: number): string
	if multiplier == math.floor(multiplier) then
		return string.format("%d", multiplier)
	end
	local text = string.format("%.2f", multiplier)
	text = text:gsub("0+$", "")
	text = text:gsub("%.", ",")
	return text
end

-- Formate une durée en secondes (300 -> "5 min", 45 -> "45 s").
function Config.formatSeconds(seconds: number): string
	if seconds >= 60 then
		return string.format("%d min", math.floor(seconds / 60 + 0.5))
	end
	return string.format("%d s", math.floor(seconds + 0.5))
end

-- Texte lisible d'une récompense quotidienne (ex: "150 € + boost cuisson ×1,5 (5 min)").
function Config.formatDailyReward(reward: DailyRewardDef): string
	local parts: { string } = { Config.formatMoney(reward.cash) .. " €" }
	if reward.cookBoost > 1 and reward.cookBoostSeconds > 0 then
		table.insert(
			parts,
			string.format(
				"boost cuisson ×%s (%s)",
				Config.formatMultiplier(reward.cookBoost),
				Config.formatSeconds(reward.cookBoostSeconds)
			)
		)
	end
	if reward.tipBoost > 1 and reward.tipBoostSeconds > 0 then
		table.insert(
			parts,
			string.format(
				"bonus pourboires ×%s (%s)",
				Config.formatMultiplier(reward.tipBoost),
				Config.formatSeconds(reward.tipBoostSeconds)
			)
		)
	end
	return table.concat(parts, " + ")
end

-- Récompense du jour (1 à 7), avec repli sur le jour 1.
function Config.getDailyReward(day: number): DailyRewardDef
	local index = math.clamp(math.floor(day), 1, #DAILY_REWARDS)
	return DAILY_REWARDS[index]
end

-- Accélère la cuisson selon un multiplicateur (temps en dixièmes de seconde).
function Config.getBoostedIntervalTenths(baseTenths: number, multiplier: number): number
	if multiplier <= 1 then
		return baseTenths
	end
	return math.max(1, math.floor(baseTenths / multiplier + 0.5))
end

------------------------------------------------------------------------------
-- Quêtes quotidiennes (3 quêtes par jour, une par type)
------------------------------------------------------------------------------

Config.DAILY_QUEST_COUNT = 3
Config.DAILY_QUEST_MAX_PROGRESS = 1_000_000

-- Trois paliers par type de quête. Chaque jour, le serveur en choisit un par type.
local DAILY_QUEST_TIERS: { [string]: { DailyQuestTier } } = {
	serve = {
		{ target = 5, reward = 100 },
		{ target = 10, reward = 180 },
		{ target = 20, reward = 320 },
	},

	earn = {
		{ target = 250, reward = 120 },
		{ target = 500, reward = 220 },
		{ target = 1000, reward = 400 },
	},

	upgrade = {
		{ target = 1, reward = 80 },
		{ target = 2, reward = 160 },
		{ target = 3, reward = 260 },
	},
}
local DAILY_QUEST_KINDS: { string } = { "serve", "earn", "upgrade" }
Config.DAILY_QUEST_TIERS = DAILY_QUEST_TIERS
Config.DAILY_QUEST_KINDS = DAILY_QUEST_KINDS

-- Génère les 3 quêtes d'un joueur pour un jour UTC donné.
-- Fonction pure : le serveur et le client obtiennent le même résultat.
function Config.getDailyQuests(day: number, userId: number): { DailyQuestDef }
	local quests: { DailyQuestDef } = {}
	for index, kind in DAILY_QUEST_KINDS do
		local tiers = DAILY_QUEST_TIERS[kind]
		local pick = ((math.floor(day) + math.floor(userId) + index * 7) % #tiers) + 1
		local tier = tiers[pick]
		local text = ""
		if kind == "serve" then
			text = string.format("Servir %d pizzas", tier.target)
		elseif kind == "earn" then
			text = string.format("Encaisser %s €", Config.formatMoney(tier.target))
		else
			local plural = if tier.target > 1 then "s" else ""
			text = string.format("Acheter %d amélioration%s", tier.target, plural)
		end
		table.insert(quests, {
			key = string.format("%s_%d", kind, tier.target),
			kind = kind,
			target = tier.target,
			reward = tier.reward,
			text = text,
		})
	end
	return quests
end

------------------------------------------------------------------------------
-- Classement serveur et avis (visites)
------------------------------------------------------------------------------

-- Le classement du serveur est recalculé toutes les 10 secondes.
Config.SERVER_LEADERBOARD_REFRESH = 10
Config.SERVER_LEADERBOARD_SIZE = 5

-- Délai minimum (en secondes) entre deux avis d'un même joueur sur une même parcelle.
Config.REVIEW_COOLDOWN_SECONDS = 30 * 60
Config.REVIEW_MIN_STARS = 1
Config.REVIEW_MAX_STARS = 5

-- Bonus de pourboire par étoile de note moyenne (0,01 = +1 % par étoile, max +5 %).
Config.REVIEW_TIP_BONUS_PER_STAR = 0.01
Config.REVIEW_MAX_COUNT = 1_000_000_000
Config.REVIEW_GIVEN_MAX_ENTRIES = 100

-- Vérification des visiteurs dans les parcelles (en secondes).
Config.VISIT_CHECK_INTERVAL = 0.5
Config.VISIT_MAX_HEIGHT = 40

-- Taux de pourboire (entre 0 et 0,05) selon la note moyenne de la parcelle.
function Config.getReviewTipRate(ratingSum: number, ratingCount: number): number
	if ratingCount <= 0 then
		return 0
	end
	local average = math.clamp(ratingSum / ratingCount, 0, Config.REVIEW_MAX_STARS)
	return average * Config.REVIEW_TIP_BONUS_PER_STAR
end

return Config
