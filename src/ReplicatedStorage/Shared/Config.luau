--!strict
--[[
	Config
	Ce module contient tous les réglages du jeu, au même endroit.
	Le serveur l'utilise pour calculer l'argent et les prix.
	Le client le lit seulement pour afficher les bons textes.
]]

local Config = {}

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

export type Order = {
	id: string,
	name: string,
	cookTime: number,
	price: number,
}

export type Rarity = "Commune" | "Rare" | "Épique" | "Légendaire"

-- Recette d'un plat : c'est aussi une commande possible (mêmes champs que Order),
-- avec en plus son prix de déblocage, sa description et sa rareté.
export type Recipe = {
	id: string,
	name: string,
	description: string,
	unlockCost: number, -- prix de déblocage (0 = débloquée dès le départ)
	cookTime: number, -- temps de cuisson de base (secondes, comptoir niv. 1)
	price: number, -- prix de vente de base (€, four niv. 1)
	rarity: Rarity,
}

export type EmployeeKind = "chef" | "serveur"

-- Type d'employé recrutable (Chef ou Serveur).
export type EmployeeDef = {
	id: EmployeeKind,
	name: string,
	description: string,
	maxLevel: number,
	hireCost: number, -- coût de recrutement (niveau 1)
	costGrowth: number, -- multiplicateur du coût du niveau suivant
	baseCooldown: number, -- délai entre deux actions au niveau 1 (secondes)
	cooldownStep: number, -- réduction du délai par niveau (secondes)
	minCooldown: number, -- délai minimal, même au niveau maximal
	baseSpeed: number, -- vitesse de déplacement au niveau 1 (studs par seconde)
	speedStep: number, -- gain de vitesse par niveau
}

export type UpgradeId = "ovenSpeed" | "terrace" | "tips"

-- Amélioration du restaurant (en plus des trois améliorations historiques).
export type UpgradeDef = {
	id: UpgradeId,
	name: string,
	description: string,
	maxLevel: number,
	baseCost: number, -- prix du premier achat (niveau 1 -> 2)
	costGrowth: number, -- multiplicateur du prix par niveau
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
-- Recettes (plats à débloquer)
------------------------------------------------------------------------------

-- Toutes les recettes du jeu, rangées par identifiant.
-- Margherita est débloquée dès le départ : les 5 autres recettes s'achètent.
Config.Recipes = {
	Margherita = {
		id = "Margherita",
		name = "Margherita",
		description = "Tomate, mozzarella, basilic frais.",
		unlockCost = 0,
		cookTime = 4,
		price = 5,
		rarity = "Commune",
	},
	Pepperoni = {
		id = "Pepperoni",
		name = "Pepperoni",
		description = "Tomate, mozzarella, pepperoni épicé.",
		unlockCost = 120,
		cookTime = 5,
		price = 8,
		rarity = "Commune",
	},
	Diavola = {
		id = "Diavola",
		name = "Diavola",
		description = "Tomate, mozzarella, salami piquant.",
		unlockCost = 500,
		cookTime = 6,
		price = 10,
		rarity = "Rare",
	},
	QuattroFormaggi = {
		id = "QuattroFormaggi",
		name = "Quattro Formaggi",
		description = "Quatre fromages fondants.",
		unlockCost = 1_800,
		cookTime = 7,
		price = 12,
		rarity = "Rare",
	},
	Calzone = {
		id = "Calzone",
		name = "Calzone",
		description = "Chausson doré jambon-fromage.",
		unlockCost = 7_500,
		cookTime = 9,
		price = 18,
		rarity = "Épique",
	},
	Tiramisu = {
		id = "Tiramisu",
		name = "Tiramisu",
		description = "Dessert au café et au mascarpone.",
		unlockCost = 25_000,
		cookTime = 3,
		price = 28,
		rarity = "Légendaire",
	},
} :: { [string]: Recipe }

-- Ordre d'affichage des recettes (boutique, listes).
Config.RECIPE_IDS = { "Margherita", "Pepperoni", "Diavola", "QuattroFormaggi", "Calzone", "Tiramisu" } :: { string }

-- Renvoie la recette d'un identifiant, ou nil si elle n'existe pas.
function Config.getRecipe(id: string): Recipe?
	return Config.Recipes[id]
end

-- Renvoie le nom affiché d'une commande (recette connue), ou l'identifiant sinon.
function Config.getRecipeName(id: string): string
	local recipe = Config.Recipes[id]
	if recipe then
		return recipe.name
	end
	return id
end

-- Vrai si une recette est débloquée pour une table de recettes débloquées.
-- Les recettes à 0 € (Margherita) sont toujours débloquées.
function Config.isRecipeUnlocked(unlocked: { [string]: boolean }, id: string): boolean
	local recipe = Config.Recipes[id]
	if not recipe then
		return false
	end
	if recipe.unlockCost <= 0 then
		return true
	end
	return unlocked[id] == true
end

-- Commandes que les clients peuvent choisir selon les recettes débloquées.
-- Renvoie toujours au moins une commande (Margherita) pour qu'un client puisse commander.
function Config.getUnlockedOrders(unlocked: { [string]: boolean }): { Order }
	local orders: { Order } = {}
	for _, id in Config.RECIPE_IDS do
		if Config.isRecipeUnlocked(unlocked, id) then
			table.insert(orders, Config.Recipes[id])
		end
	end
	if #orders == 0 then
		table.insert(orders, Config.Recipes.Margherita)
	end
	return orders
end

------------------------------------------------------------------------------
-- Clients et commandes (service en salle)
------------------------------------------------------------------------------

-- Menu des commandes débloquées au départ (conservé pour le client et les anciens appels).
Config.ORDERS = { Config.Recipes.Margherita } :: { Order }

-- Patience d'un client, en secondes, avant qu'il ne parte sans payer.
Config.CUSTOMER_PATIENCE = 30

-- Temps que le client passe à manger après avoir reçu sa pizza (en secondes).
Config.CUSTOMER_EAT_TIME = 3

-- Pourboire maximal (en €), obtenu quand le client est servi avec toute sa patience.
Config.ORDER_MAX_TIP = 3

-- Clients VIP : plus rares, ils portent une couronne et un panneau dorés.
-- Un client VIP reste un client normal côté paiement : aucun bonus d'argent.
Config.VIP_CHANCE = 0.15 -- probabilité qu'un nouveau client soit VIP (entre 0 et 1)

-- Apparition des clients sur une parcelle.
Config.CUSTOMER_FIRST_SPAWN_DELAY = 2 -- délai avant le premier client (secondes)
Config.CUSTOMER_SPAWN_INTERVAL = 6 -- délai entre deux clients (secondes)
-- Plafond absolu de clients actifs sur une parcelle : 1 au comptoir + 4 tables (terrasse au niveau max).
Config.MAX_CUSTOMERS_PER_PLOT = 5

-- Déplacement des clients PNJ.
Config.CUSTOMER_WALK_SPEED = 10 -- vitesse de marche (studs par seconde)

-- Distances et délais des interactions, toujours vérifiés côté serveur.
Config.OVEN_INTERACT_DISTANCE = 12 -- distance maximale entre le joueur et le four (studs)
Config.SERVE_DISTANCE = 12 -- distance maximale entre le joueur et le client servi (studs)
Config.OVEN_ACTION_COOLDOWN = 0.2 -- secondes entre deux actions sur le four
Config.SERVE_ACTION_COOLDOWN = 0.2 -- secondes entre deux services

-- Temps de cuisson (en dixièmes de seconde) d'une commande pour un niveau de comptoir,
-- accéléré en plus par l'amélioration « Four rapide » (niveau facultatif, 1 par défaut).
-- Comptoir niveau 1 : cookTime secondes ; le comptoir accélère la cuisson comme le reste.
function Config.getCookTenths(order: Order, counterLevel: number, ovenSpeedLevel: number?): number
	local speedLevel = if ovenSpeedLevel then ovenSpeedLevel else 1
	local factor = Config.getPizzaIntervalTenths(counterLevel) / Config.BASE_PIZZA_INTERVAL_TENTHS
	local speedFactor = Config.getOvenSpeedFactor(speedLevel)
	return math.max(1, math.floor(order.cookTime * 10 * factor * speedFactor + 0.5))
end

-- Prix d'une commande (avant pourboire) pour un niveau de four donné.
-- Le prix de base de la commande suit la valeur de la pizza du four (×1 au niveau 1).
function Config.getOrderPrice(order: Order, ovenLevel: number): number
	local factor = Config.getPizzaValue(ovenLevel) / Config.BASE_PIZZA_VALUE
	return math.max(1, math.floor(order.price * factor))
end

-- Pourboire entier de base (de 0 à ORDER_MAX_TIP) selon la patience restante du client.
-- Les multiplicateurs (amélioration « Pourboires », Rush du Midi) s'appliquent ensuite.
function Config.getTip(remainingPatience: number, patienceSeconds: number): number
	if patienceSeconds <= 0 then
		return 0
	end
	local fraction = math.clamp(remainingPatience / patienceSeconds, 0, 1)
	return math.floor(Config.ORDER_MAX_TIP * fraction + 0.5)
end

------------------------------------------------------------------------------
-- Employés PNJ (Chef et Serveur)
------------------------------------------------------------------------------

-- Les deux employés recrutables sur une parcelle. Le niveau 0 veut dire « pas encore recruté ».
-- - Chef : cuit tout seul les commandes en attente au four.
-- - Serveur : prend une pizza prête et la porte au client correspondant.
Config.Employees = {
	chef = {
		id = "chef",
		name = "Chef",
		description = "Cuit tout seul les commandes en attente au four.",
		maxLevel = 5,
		hireCost = 350,
		costGrowth = 1.8,
		baseCooldown = 8, -- secondes entre deux cuissons lancées au niveau 1
		cooldownStep = 1.25,
		minCooldown = 3,
		baseSpeed = 8,
		speedStep = 0.5,
	},
	serveur = {
		id = "serveur",
		name = "Serveur",
		description = "Porte les pizzas prêtes jusqu'aux clients qui les attendent.",
		maxLevel = 5,
		hireCost = 600,
		costGrowth = 1.9,
		baseCooldown = 3, -- secondes de pause entre deux livraisons au niveau 1
		cooldownStep = 0.5,
		minCooldown = 1,
		baseSpeed = 9, -- studs par seconde au niveau 1
		speedStep = 1.5,
	},
} :: { chef: EmployeeDef, serveur: EmployeeDef }

-- Renvoie la définition d'un employé, ou nil si l'identifiant est inconnu.
function Config.getEmployee(kind: string): EmployeeDef?
	if kind == "chef" or kind == "serveur" then
		return Config.Employees[kind]
	end
	return nil
end

-- Prix pour recruter (currentLevel = 0) ou pour passer au niveau suivant.
-- Renvoie math.huge si l'employé est inconnu ou déjà au niveau maximal.
function Config.getEmployeeUpgradeCost(kind: string, currentLevel: number): number
	local def = Config.getEmployee(kind)
	if not def or currentLevel < 0 or currentLevel >= def.maxLevel then
		return math.huge
	end
	return math.floor(def.hireCost * def.costGrowth ^ currentLevel + 0.5)
end

-- Délai entre deux actions d'un employé (secondes) pour un niveau donné.
function Config.getEmployeeCooldown(kind: string, level: number): number
	local def = Config.getEmployee(kind)
	if not def or level < 1 then
		return math.huge
	end
	return math.max(def.minCooldown, def.baseCooldown - def.cooldownStep * (level - 1))
end

-- Vitesse de déplacement d'un employé (studs par seconde) pour un niveau donné.
function Config.getEmployeeSpeed(kind: string, level: number): number
	local def = Config.getEmployee(kind)
	if not def or level < 1 then
		return 0
	end
	return def.baseSpeed + def.speedStep * (level - 1)
end

------------------------------------------------------------------------------
-- Améliorations du restaurant (en plus de four, comptoir, présentoir)
------------------------------------------------------------------------------

Config.Upgrades = {
	ovenSpeed = {
		id = "ovenSpeed",
		name = "Four rapide",
		description = "Réduit le temps de cuisson de toutes les commandes.",
		maxLevel = 5,
		baseCost = 180,
		costGrowth = 2.4,
	},
	terrace = {
		id = "terrace",
		name = "Terrasse",
		description = "Ajoute une table et une place de plus pour les clients.",
		maxLevel = 3, -- niveau 1 = 2 tables, niveau 2 = 3 tables, niveau 3 = 4 tables
		baseCost = 450,
		costGrowth = 3.2,
	},
	tips = {
		id = "tips",
		name = "Pourboires",
		description = "Augmente le pourboire de chaque client.",
		maxLevel = 5,
		baseCost = 300,
		costGrowth = 2.2,
	},
} :: { ovenSpeed: UpgradeDef, terrace: UpgradeDef, tips: UpgradeDef }

Config.UPGRADE_IDS = { "ovenSpeed", "terrace", "tips" } :: { string }

-- Réduction du temps de cuisson par niveau de « Four rapide » (8 % par niveau au-dessus de 1).
Config.OVEN_SPEED_STEP = 0.08

-- Gain de multiplicateur de pourboire par niveau de « Pourboires » (+25 % par niveau au-dessus de 1).
Config.TIP_MULTIPLIER_STEP = 0.25

-- Nombre de tables de terrasse au niveau 1 (le niveau maximal en ajoute une par niveau).
Config.BASE_TERRACE_TABLES = 2

-- Renvoie la définition d'une amélioration du restaurant, ou nil si inconnue.
function Config.getUpgrade(id: string): UpgradeDef?
	if id == "ovenSpeed" or id == "terrace" or id == "tips" then
		return Config.Upgrades[id]
	end
	return nil
end

-- Prix pour passer au niveau suivant d'une amélioration du restaurant.
-- Renvoie math.huge si l'amélioration est inconnue ou déjà au niveau maximal.
function Config.getUpgradeCost(id: string, currentLevel: number): number
	local def = Config.getUpgrade(id)
	if not def or currentLevel < 1 or currentLevel >= def.maxLevel then
		return math.huge
	end
	return math.floor(def.baseCost * def.costGrowth ^ (currentLevel - 1) + 0.5)
end

-- Multiplicateur de temps de cuisson du « Four rapide » (niveau 1 = 1, niveau 5 = 0,68).
function Config.getOvenSpeedFactor(level: number): number
	local def = Config.Upgrades.ovenSpeed
	local clamped = math.clamp(level, 1, def.maxLevel)
	return 1 - Config.OVEN_SPEED_STEP * (clamped - 1)
end

-- Multiplicateur de pourboire de l'amélioration « Pourboires » (niveau 1 = 1, niveau 5 = 2).
function Config.getTipMultiplier(level: number): number
	local def = Config.Upgrades.tips
	local clamped = math.clamp(level, 1, def.maxLevel)
	return 1 + Config.TIP_MULTIPLIER_STEP * (clamped - 1)
end

-- Nombre de tables de la terrasse pour un niveau donné (2 au niveau 1, 4 au niveau 3).
function Config.getTerraceTables(level: number): number
	local def = Config.Upgrades.terrace
	local clamped = math.clamp(level, 1, def.maxLevel)
	return Config.BASE_TERRACE_TABLES + (clamped - 1)
end

-- Nombre maximal de clients actifs sur une parcelle : 1 au comptoir + les tables de la terrasse.
function Config.getMaxCustomers(terraceLevel: number): number
	return math.min(1 + Config.getTerraceTables(terraceLevel), Config.MAX_CUSTOMERS_PER_PLOT)
end

------------------------------------------------------------------------------
-- Sécurité côté serveur et monétisation
------------------------------------------------------------------------------

Config.MAX_UPGRADE_DISTANCE = 28
Config.UPGRADE_COOLDOWN = 0.2

Config.PLACEHOLDER_ID = 0

Config.GAMEPASSES = {
	CASH_X2 = { id = Config.PLACEHOLDER_ID, label = "Argent x2", cashMultiplier = 2 },
	FAST_COOKING = { id = Config.PLACEHOLDER_ID, label = "Cuisson rapide", cookTimeMultiplier = 0.75 },
	VIP = { id = Config.PLACEHOLDER_ID, label = "VIP", cashMultiplier = 1.5 },
} :: { [string]: GamepassConfig }

Config.DEVELOPER_PRODUCTS = {
	CASH_PACK_SMALL = { id = Config.PLACEHOLDER_ID, label = "Petit sac d'argent", kind = "cash", amount = 1000 },
	CASH_PACK_MEDIUM = { id = Config.PLACEHOLDER_ID, label = "Sac d'argent moyen", kind = "cash", amount = 10000 },
	CASH_PACK_LARGE = { id = Config.PLACEHOLDER_ID, label = "Coffre d'argent", kind = "cash", amount = 100000 },
	RUSH_HOUR = { id = Config.PLACEHOLDER_ID, label = "Rush Hour", kind = "rushHour" },
} :: { [string]: DeveloperProductConfig }

Config.RUSH_HOUR = {
	DURATION_SECONDS = 120,
	COOK_TIME_MULTIPLIER = 0.5,
	CASH_MULTIPLIER = 2,
}

------------------------------------------------------------------------------
-- Événements dynamiques (Rush du Midi, Critique Culinaire)
------------------------------------------------------------------------------

Config.Events = {
	-- Rush du Midi : un événement périodique qui double les pourboires pendant 2 minutes.
	firstDelaySeconds = 90, -- délai avant le premier Rush après le démarrage du serveur
	intervalSeconds = 180, -- délai entre la fin d'un Rush et le début du suivant
	rushDurationSeconds = 120,
	rushTipMultiplier = 2,
	rushName = "Rush du Midi",
	-- Critique Culinaire : un client spécial qui arrive de temps en temps chez un joueur.
	criticMinDelaySeconds = 75,
	criticMaxDelaySeconds = 180,
	criticChance = 0.5, -- probabilité qu'un créneau fasse vraiment venir un critique
	criticPatienceThreshold = 0.5, -- au-dessus de 50 % de patience restante : paiement ×3
	criticPayMultiplier = 3,
}

------------------------------------------------------------------------------
-- Rétention : récompenses quotidiennes (7 jours) et quêtes du jour
------------------------------------------------------------------------------

-- Réglages généraux de la rétention.
Config.Retention = {
	questCount = 3, -- nombre de quêtes actives par jour
	dailyMissedSeconds = 48 * 3600, -- au-delà de 48 h sans réclamer, la série repart au jour 1
}

export type DailyReward = {
	cash: number, -- argent donné
	cookBoostPercent: number, -- réduction du temps de cuisson en % (0 = aucun boost)
	cookBoostSeconds: number,
	tipBoostPercent: number, -- bonus de pourboires en % (0 = aucun bonus)
	tipBoostSeconds: number,
}

-- Les 7 récompenses quotidiennes, de plus en plus fortes.
Config.DAILY_REWARDS = {
	{ cash = 150, cookBoostPercent = 0, cookBoostSeconds = 0, tipBoostPercent = 0, tipBoostSeconds = 0 },
	{ cash = 250, cookBoostPercent = 0, cookBoostSeconds = 0, tipBoostPercent = 0, tipBoostSeconds = 0 },
	{ cash = 400, cookBoostPercent = 20, cookBoostSeconds = 600, tipBoostPercent = 0, tipBoostSeconds = 0 },
	{ cash = 650, cookBoostPercent = 0, cookBoostSeconds = 0, tipBoostPercent = 25, tipBoostSeconds = 900 },
	{ cash = 1_000, cookBoostPercent = 30, cookBoostSeconds = 900, tipBoostPercent = 0, tipBoostSeconds = 0 },
	{ cash = 1_600, cookBoostPercent = 0, cookBoostSeconds = 0, tipBoostPercent = 40, tipBoostSeconds = 1_200 },
	{ cash = 2_500, cookBoostPercent = 40, cookBoostSeconds = 1_800, tipBoostPercent = 50, tipBoostSeconds = 1_800 },
} :: { DailyReward }

-- Récompense du jour demandé (1 à 7 ; borné si hors limites).
function Config.getDailyReward(day: number): DailyReward
	local index = math.clamp(math.floor(day), 1, #Config.DAILY_REWARDS)
	return Config.DAILY_REWARDS[index]
end

-- Texte court d'une durée de bonus : 600 -> "10 min", 45 -> "45 s".
local function formatBoostDuration(seconds: number): string
	if seconds >= 60 and seconds % 60 == 0 then
		return string.format("%d min", seconds / 60)
	end
	return string.format("%d s", seconds)
end

-- Description lisible d'une récompense quotidienne ("400 € + cuisson −20 % pendant 10 min").
function Config.getDailyRewardText(reward: DailyReward): string
	local parts: { string } = {}
	if reward.cash > 0 then
		table.insert(parts, Config.formatMoney(reward.cash) .. " €")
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

export type QuestKind = "serve" | "earn" | "upgrade" | "review"

export type QuestDef = {
	id: string,
	kind: QuestKind,
	target: number, -- objectif à atteindre
	reward: number, -- récompense en euros
}

-- Toutes les quêtes possibles. Chaque jour UTC, 3 quêtes de familles différentes sont tirées.
Config.QUESTS = {
	{ id = "serve_3", kind = "serve", target = 3, reward = 100 },
	{ id = "serve_6", kind = "serve", target = 6, reward = 160 },
	{ id = "serve_10", kind = "serve", target = 10, reward = 250 },
	{ id = "serve_15", kind = "serve", target = 15, reward = 350 },
	{ id = "earn_300", kind = "earn", target = 300, reward = 110 },
	{ id = "earn_500", kind = "earn", target = 500, reward = 170 },
	{ id = "earn_1000", kind = "earn", target = 1_000, reward = 300 },
	{ id = "earn_2000", kind = "earn", target = 2_000, reward = 520 },
	{ id = "upgrade_1", kind = "upgrade", target = 1, reward = 120 },
	{ id = "upgrade_2", kind = "upgrade", target = 2, reward = 230 },
	{ id = "upgrade_3", kind = "upgrade", target = 3, reward = 360 },
	{ id = "review_1", kind = "review", target = 1, reward = 100 },
	{ id = "review_2", kind = "review", target = 2, reward = 190 },
} :: { QuestDef }

local questById: { [string]: QuestDef } = {}
local questsByKind: { [QuestKind]: { QuestDef } } = {
	serve = {},

	earn = {},
	upgrade = {},
	review = {},
}
for _, quest in Config.QUESTS do
	questById[quest.id] = quest
	table.insert(questsByKind[quest.kind], quest)
end

local QUEST_KINDS: { QuestKind } = { "serve", "earn", "upgrade", "review" }

-- Renvoie la définition d'une quête par son identifiant, ou nil si inconnue.
function Config.getQuest(id: string): QuestDef?
	return questById[id]
end

-- Texte affiché d'une quête ("Servir 10 pizzas", "Encaisser 500 €"...).
function Config.getQuestText(quest: QuestDef): string
	if quest.kind == "serve" then
		return string.format("Servir %d %s", quest.target, if quest.target > 1 then "pizzas" else "pizza")
	elseif quest.kind == "earn" then
		return string.format("Encaisser %s €", Config.formatMoney(quest.target))
	elseif quest.kind == "upgrade" then
		return string.format(
			"Acheter %d %s",
			quest.target,
			if quest.target > 1 then "améliorations" else "amélioration"
		)
	end
	return string.format("Donner %d avis", quest.target)
end

-- Générateur pseudo-aléatoire simple et déterministe (même jour = mêmes quêtes).
local function makeDayRng(utcDay: number)
	local state = ((math.abs(math.floor(utcDay)) * 104_729 + 12_345) % 2_147_483_646) + 1
	return function(count: number): number
		state = (state * 16_807) % 2_147_483_647
		return (state % count) + 1
	end
end

-- Renvoie les 3 quêtes du jour UTC demandé (mêmes quêtes pour tous les joueurs du serveur).
function Config.getDailyQuests(utcDay: number): { QuestDef }
	local rng = makeDayRng(utcDay)
	local kinds: { QuestKind } = table.clone(QUEST_KINDS)
	for index = #kinds, 2, -1 do
		local swap = rng(index)
		kinds[index], kinds[swap] = kinds[swap], kinds[index]
	end
	local result: { QuestDef } = {}
	local count = math.min(Config.Retention.questCount, #kinds)
	for index = 1, count do
		local pool = questsByKind[kinds[index]]
		table.insert(result, pool[rng(#pool)])
	end
	return result
end

------------------------------------------------------------------------------
-- Visite & avis (1 à 5 étoiles) et classement du serveur
------------------------------------------------------------------------------

Config.Reviews = {
	cooldownSeconds = 600, -- un seul avis par couple visiteur/pizzeria toutes les 10 min
	submitCooldown = 0.5, -- anti-spam des demandes d'avis
	detectInterval = 0.5, -- période de détection des visiteurs dans une parcelle (secondes)
	tipBonusMax = 0.15, -- bonus maximal de pourboires (+15 %) pour une note moyenne de 5 étoiles
	tipBaseStars = 3, -- en dessous de 3 étoiles de moyenne : aucun bonus
	maxRatings = 1_000_000, -- plafond du nombre d'avis comptés par pizzeria
	maxHistory = 50, -- nombre maximal d'avis récents gardés par joueur (anti-spam)
}

Config.Leaderboard = {
	refreshSeconds = 10, -- le classement du serveur est recalculé toutes les 10 secondes
	topCount = 5, -- nombre de pizzerias affichées dans chaque top
	maxNameLength = 20, -- longueur maximale d'un pseudo affiché
}

-- Note moyenne d'une pizzeria (0 si aucun avis).
function Config.getAverageRating(ratingSum: number, ratingCount: number): number
	if ratingCount <= 0 then
		return 0
	end
	return ratingSum / ratingCount
end

-- Bonus de pourboires (entre 0 et Reviews.tipBonusMax) selon la note moyenne.
-- 3 étoiles ou moins : aucun bonus ; 5 étoiles : bonus maximal.
function Config.getReputationBonus(ratingSum: number, ratingCount: number): number
	if ratingCount <= 0 then
		return 0
	end
	local span = 5 - Config.Reviews.tipBaseStars
	if span <= 0 then
		return 0
	end
	local average = Config.getAverageRating(ratingSum, ratingCount)
	local ratio = math.clamp((average - Config.Reviews.tipBaseStars) / span, 0, 1)
	return ratio * Config.Reviews.tipBonusMax
end

-- Multiplicateur de pourboires du à la réputation (1 = aucun bonus, 1,15 = +15 %).
function Config.getReputationMultiplier(ratingSum: number, ratingCount: number): number
	return 1 + Config.getReputationBonus(ratingSum, ratingCount)
end

-- Étoiles lisibles : 4 -> "★★★★☆".
function Config.formatStars(stars: number): string
	local clamped = math.clamp(math.floor(stars), 0, 5)
	return string.rep("★", clamped) .. string.rep("☆", 5 - clamped)
end

-- Raccourcit un pseudo trop long sans couper un caractère UTF-8.
function Config.shortenName(name: string, maxLength: number?): string
	local limit = math.max(2, math.floor(maxLength or Config.Leaderboard.maxNameLength))
	local length = utf8.len(name)
	if length == nil then
		if #name <= limit then
			return name
		end
		return string.sub(name, 1, limit - 1) .. "…"
	end
	if length <= limit then
		return name
	end
	local cut = utf8.offset(name, limit)
	if not cut then
		return name
	end
	return string.sub(name, 1, cut - 1) .. "…"
end

------------------------------------------------------------------------------
-- Affichage
------------------------------------------------------------------------------

-- Les identifiants des sons de l'interface sont regroupés dans
-- src/StarterPlayerScripts/Controllers/AudioController.luau.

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
