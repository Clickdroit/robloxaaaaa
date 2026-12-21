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

-- Temps de cuisson d'une pizza, en dixièmes de seconde (20 = 2,0 s).
Config.PIZZA_INTERVAL_TENTHS = 20

-- Nombre de pizzas prêtes au maximum dans le présentoir.
Config.MAX_READY_PIZZAS = 3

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
