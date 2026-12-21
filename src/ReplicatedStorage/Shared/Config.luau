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
-- Argent et four à pizza (le collecteur)
------------------------------------------------------------------------------

-- Argent donné à l'arrivée.
Config.STARTING_MONEY = 0

-- Argent gagné à chaque fois, au niveau 1.
Config.BASE_INCOME = 5

-- Nombre de secondes entre deux gains.
Config.INCOME_INTERVAL = 2

-- Prix de l'amélioration, au niveau 1.
Config.BASE_PRICE = 25

-- Gain d'argent pour un niveau donné.
-- Niveau 1 = 5 €, niveau 2 = 10 €, niveau 3 = 15 €...
function Config.getIncome(level: number): number
	return Config.BASE_INCOME * level
end

-- Prix pour passer au niveau suivant.
-- Niveau 1 -> 2 = 25 €, niveau 2 -> 3 = 50 €, niveau 3 -> 4 = 75 €...
function Config.getUpgradePrice(level: number): number
	return Config.BASE_PRICE * level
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
