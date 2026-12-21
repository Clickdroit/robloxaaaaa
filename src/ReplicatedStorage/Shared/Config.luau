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

-- Temps d'attente visé, en secondes, pour acheter l'amélioration suivante.
-- 10 s au niveau 1, puis jusqu'à 600 s (10 min) au niveau maximal.
Config.OVEN_WAIT_MIN_SECONDS = 10
Config.OVEN_WAIT_MAX_SECONDS = 600

-- Temps de cuisson d'une pizza, en dixièmes de seconde (20 = 2,0 s).
Config.PIZZA_INTERVAL_TENTHS = 20

-- Nombre de pizzas prêtes au maximum dans le présentoir.
Config.MAX_READY_PIZZAS = 3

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
	local intervalSeconds = Config.PIZZA_INTERVAL_TENTHS / 10
	local incomePerSecond = Config.getPizzaValue(ovenLevel) / intervalSeconds
	return math.floor(incomePerSecond * Config.getOvenWaitSeconds(ovenLevel))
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
