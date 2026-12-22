--!strict
--[[
	Config
	Ce module contient tous les réglages du jeu, au même endroit.
	Le serveur l'utilise pour calculer l'argent et les prix.
	Le client le lit seulement pour afficher les bons textes.
]]

local Config = {}

-- Forme d'un Gamepass et d'un Developer Product (voir la section Monétisation plus bas).
export type GamepassConfig = {
	id: number,
	label: string,
	cashMultiplier: number?,
	cookTimeMultiplier: number?,
}

export type DeveloperProductConfig = {
	id: number,
	label: string,
	kind: string,
	amount: number?,
}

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
-- Sécurité côté serveur
------------------------------------------------------------------------------

-- Distance maximale (en studs) entre le personnage et le centre de SA parcelle
-- pour qu'une demande d'amélioration soit acceptée (un joueur au coin de sa
-- parcelle est à environ 23 studs du centre ; une autre parcelle est à 40 studs).
Config.MAX_UPGRADE_DISTANCE = 28

-- Distance maximale (en studs) entre le personnage et le four pour servir une pizza
-- (l'invitation « Servir » a une portée de 12 studs ; on garde une petite marge).
Config.MAX_SERVE_DISTANCE = 16

-- Délais minimum (en secondes) entre deux actions d'un même joueur (anti-spam).
Config.UPGRADE_COOLDOWN = 0.25
Config.SERVE_COOLDOWN = 0.15

------------------------------------------------------------------------------
-- Monétisation (MarketplaceService)
------------------------------------------------------------------------------

-- IDs placeholder : remplace 0 par l'ID réel une fois le Gamepass ou le
-- Developer Product créé sur create.roblox.com (Monétisation).
-- Tant que l'ID vaut 0, l'objet est ignoré (aucun achat n'est accordé).
Config.PLACEHOLDER_ID = 0

-- Gamepasses (avantages permanents, vérifiés avec UserOwnsGamePassAsync).
-- cashMultiplier : multiplicateur de l'argent gagné en servant une pizza.
-- cookTimeMultiplier : multiplicateur du temps de cuisson (0,75 = 25 % plus rapide).
-- Les multiplicateurs de plusieurs Gamepasses se multiplient entre eux (Cash x2 + VIP = x3).
local GAMEPASSES: { [string]: GamepassConfig } = {
	CASH_X2 = { id = Config.PLACEHOLDER_ID, label = "Argent x2", cashMultiplier = 2 },
	FAST_COOKING = { id = Config.PLACEHOLDER_ID, label = "Cuisson rapide", cookTimeMultiplier = 0.75 },
	VIP = { id = Config.PLACEHOLDER_ID, label = "VIP", cashMultiplier = 1.5 },
}
Config.GAMEPASSES = GAMEPASSES

-- Developer Products (achats uniques, traités par ProcessReceipt).
-- kind = "cash" : donne "amount" euros (plafonné à MAX_MONEY).
-- kind = "rushHour" : lance un Rush Hour pour tout le serveur (réglages ci-dessous).
local DEVELOPER_PRODUCTS: { [string]: DeveloperProductConfig } = {
	CASH_PACK_SMALL = { id = Config.PLACEHOLDER_ID, label = "Petit sac d'argent", kind = "cash", amount = 1000 },
	CASH_PACK_MEDIUM = { id = Config.PLACEHOLDER_ID, label = "Sac d'argent moyen", kind = "cash", amount = 10000 },
	CASH_PACK_LARGE = { id = Config.PLACEHOLDER_ID, label = "Coffre d'argent", kind = "cash", amount = 100000 },
	RUSH_HOUR = { id = Config.PLACEHOLDER_ID, label = "Rush Hour", kind = "rushHour" },
}
Config.DEVELOPER_PRODUCTS = DEVELOPER_PRODUCTS

-- Rush Hour : événement serveur temporaire déclenché par le Developer Product RUSH_HOUR.
Config.RUSH_HOUR = {
	DURATION_SECONDS = 120,
	COOK_TIME_MULTIPLIER = 0.5, -- cuisson 2 fois plus rapide
	CASH_MULTIPLIER = 2, -- pizzas servies 2 fois plus payées
}

return Config
