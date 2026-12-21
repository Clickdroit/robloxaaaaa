--!strict
--[[
	Config
	Ce module contient tous les réglages du jeu, au même endroit.
	Le serveur l'utilise pour calculer l'argent et les prix.
	Le client le lit seulement pour afficher les bons textes.
]]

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

-- Prix de l'amélioration du four, au niveau 1.
Config.OVEN_BASE_PRICE = 25

-- Temps entre deux tics de cuisson (en secondes).
Config.PRODUCTION_TICK = 0.1

-- Valeur d'une pizza servie pour un niveau de four donné.
-- Niveau 1 = 5 €, niveau 2 = 10 €, niveau 3 = 15 €...
function Config.getPizzaValue(ovenLevel: number): number
	return Config.BASE_PIZZA_VALUE * ovenLevel
end

-- Prix pour passer au niveau suivant du four.
-- Le prix est multiplié par 1,5 à chaque niveau, puis arrondi à l'euro inférieur.
-- Niveau 1 -> 2 = 25 €, niveau 2 -> 3 = 37 €, niveau 3 -> 4 = 56 €...
function Config.getOvenPrice(ovenLevel: number): number
	return math.floor(Config.OVEN_BASE_PRICE * 1.5 ^ (ovenLevel - 1))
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

return Config
