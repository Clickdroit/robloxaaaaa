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

------------------------------------------------------------------------------
-- Début de partie (5 premières minutes plus dynamiques)
------------------------------------------------------------------------------

-- Les premiers paliers coûtent moins cher, puis le prix revient progressivement au prix normal.
-- Cela évite les temps morts du début : les premiers achats s'enchaînent sans attente.
Config.EarlyGame = {
	discountLevels = 6, -- le prix est réduit jusqu'au niveau 5, normal à partir du niveau 6
	ovenStartFactor = 0.55, -- four niveau 1 : 55 % du prix normal
	counterStartFactor = 0.7, -- comptoir niveau 1 : 70 % du prix normal
	displayStartFactor = 0.7, -- présentoir niveau 1 : 70 % du prix normal
	openingRushSeconds = 150, -- rush d'ouverture : les 2 min 30 après la création d'une parcelle
	openingRushSpawnFactor = 0.6, -- clients 40 % plus fréquents pendant le rush d'ouverture
	firstClientDelay = 1.5, -- premier client très vite après l'arrivée
}

-- Réduction progressive du prix d'un palier de début de partie (1 = prix normal).
function Config.getEarlyDiscount(currentLevel: number, startFactor: number): number
	local levels = Config.EarlyGame.discountLevels
	if currentLevel >= levels or levels <= 1 then
		return 1
	end
	local ratio = math.clamp((currentLevel - 1) / (levels - 1), 0, 1)
	return startFactor + (1 - startFactor) * ratio
end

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
-- Les premiers niveaux sont réduits (Config.EarlyGame) : niveau 1 -> 2 = 13 €, 2 -> 3 = 98 €,
-- puis le prix revient au prix normal (niveau 10 -> 11 = 9 351 €...).
function Config.getOvenPrice(ovenLevel: number): number
	local intervalSeconds = Config.BASE_PIZZA_INTERVAL_TENTHS / 10
	local incomePerSecond = Config.getPizzaValue(ovenLevel) / intervalSeconds
	local earlyFactor = Config.getEarlyDiscount(ovenLevel, Config.EarlyGame.ovenStartFactor)
	return math.floor(incomePerSecond * Config.getOvenWaitSeconds(ovenLevel) * earlyFactor)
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

-- Prix pour passer au niveau suivant du comptoir (réduit sur les premiers niveaux).
function Config.getCounterPrice(counterLevel: number): number
	local earlyFactor = Config.getEarlyDiscount(counterLevel, Config.EarlyGame.counterStartFactor)
	return math.floor(Config.COUNTER_BASE_PRICE * counterLevel * earlyFactor + 0.5)
end

-- Prix pour passer au niveau suivant du présentoir (réduit sur les premiers niveaux).
function Config.getDisplayPrice(displayLevel: number): number
	local earlyFactor = Config.getEarlyDiscount(displayLevel, Config.EarlyGame.displayStartFactor)
	return math.floor(Config.DISPLAY_BASE_PRICE * displayLevel * earlyFactor + 0.5)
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
		unlockCost = 60,
		cookTime = 5,
		price = 8,
		rarity = "Commune",
	},
	Diavola = {
		id = "Diavola",
		name = "Diavola",
		description = "Tomate, mozzarella, salami piquant.",
		unlockCost = 300,
		cookTime = 6,
		price = 10,
		rarity = "Rare",
	},
	QuattroFormaggi = {
		id = "QuattroFormaggi",
		name = "Quattro Formaggi",
		description = "Quatre fromages fondants.",
		unlockCost = 1_200,
		cookTime = 7,
		price = 12,
		rarity = "Rare",
	},
	Calzone = {
		id = "Calzone",
		name = "Calzone",
		description = "Chausson doré jambon-fromage.",
		unlockCost = 5_000,
		cookTime = 9,
		price = 18,
		rarity = "Épique",
	},
	Tiramisu = {
		id = "Tiramisu",
		name = "Tiramisu",
		description = "Dessert au café et au mascarpone.",
		unlockCost = 18_000,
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
-- Intervalle de base entre deux clients (secondes). Il est modulé par l'ambiance de la
-- pizzeria (Config.getCustomerSpawnInterval) et par le rush d'ouverture (Config.EarlyGame).
Config.CUSTOMER_SPAWN_INTERVAL = 6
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
		hireCost = 250,
		costGrowth = 1.75,
		baseCooldown = 7, -- secondes entre deux cuissons lancées au niveau 1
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
		hireCost = 500,
		costGrowth = 1.85,
		baseCooldown = 2.5, -- secondes de pause entre deux livraisons au niveau 1
		cooldownStep = 0.4,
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
		baseCost = 150,
		costGrowth = 2.3,
	},
	terrace = {
		id = "terrace",
		name = "Terrasse",
		description = "Ajoute une table et une place de plus pour les clients.",
		maxLevel = 3, -- niveau 1 = 2 tables, niveau 2 = 3 tables, niveau 3 = 4 tables
		baseCost = 400,
		costGrowth = 3.0,
	},
	tips = {
		id = "tips",
		name = "Pourboires",
		description = "Augmente le pourboire de chaque client.",
		maxLevel = 5,
		baseCost = 250,
		costGrowth = 2.1,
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
-- Événements dynamiques (Rush du Midi, Critique Culinaire, Soirée VIP)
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
	-- Soirée VIP : un événement périodique qui attire les clients VIP et booste les pourboires.
	vipNightName = "Soirée VIP",
	vipFirstDelaySeconds = 160, -- délai avant la première Soirée VIP après le démarrage du serveur
	vipDurationSeconds = 90,
	vipIntervalSeconds = 210, -- délai entre la fin d'une Soirée VIP et la suivante
	vipTipMultiplier = 1.5,
	vipChanceMultiplier = 2.6, -- probabilité de clients VIP multipliée pendant la Soirée VIP
}

------------------------------------------------------------------------------
-- Ambiance de la pizzeria : propreté, déco et vitesse de service
------------------------------------------------------------------------------

-- La note d'ambiance (1 à 5 étoiles) combine trois éléments observés par le serveur :
-- - la vitesse de service (patience restante des clients servis, clients partis sans payer) ;
-- - la propreté (tables débarrassées : les assiettes sales font baisser la note) ;
-- - la déco (améliorations, recettes débloquées, prestige).
-- Elle agit sur la note globale, les pourboires et la fréquence des clients (et des VIP).
Config.Ambiance = {
	serviceWeight = 0.45,
	cleanWeight = 0.25,
	decorWeight = 0.30,
	historySize = 12, -- nombre des derniers clients pris en compte pour la vitesse de service
	neutralService = 0.55, -- score de service au départ (aucun client servi pour l'instant)
	dirtyDurationSeconds = 35, -- au bout de ce temps, une table se débarrasse toute seule
	cleanPromptDistance = 14, -- distance maximale pour débarrasser une table à la main
	tipFactorMin = 0.85, -- multiplicateur de pourboires minimal (ambiance très basse)
	tipFactorMax = 1.25, -- multiplicateur de pourboires maximal (ambiance parfaite)
	spawnSlowFactor = 1.25, -- intervalle entre deux clients × 1,25 quand l'ambiance est très basse
	spawnFastFactor = 0.65, -- intervalle entre deux clients × 0,65 quand l'ambiance est parfaite
	vipFactorMin = 0.75,
	vipFactorMax = 1.4,
	decorRebirthBonus = 0.02, -- bonus de déco par Rebirth (plafonné à 0,10)
	decorRebirthBonusMax = 0.10,
	ovenDecorLevel = 20, -- niveau de four qui compte comme « déco complète »
}

-- Score de service d'un client servi : 1 = servi avec toute sa patience, 0 = parti sans payer.
function Config.getServiceOutcomeScore(remainingPatience: number, patienceSeconds: number): number
	if patienceSeconds <= 0 then
		return 0
	end
	return math.clamp(remainingPatience / patienceSeconds, 0, 1)
end

-- Note d'ambiance (1 à 5 étoiles, décimales) à partir du score global 0..1.
function Config.getAmbianceStars(score: number): number
	return 1 + 4 * math.clamp(score, 0, 1)
end

-- Score global d'ambiance à partir des trois composantes (chacune entre 0 et 1).
function Config.getAmbianceScore(serviceScore: number, cleanliness: number, decorScore: number): number
	local a = Config.Ambiance
	return math.clamp(
		a.serviceWeight * math.clamp(serviceScore, 0, 1)
			+ a.cleanWeight * math.clamp(cleanliness, 0, 1)
			+ a.decorWeight * math.clamp(decorScore, 0, 1),
		0,
		1
	)
end

-- Multiplicateur de pourboires de l'ambiance (0,85 à 1,25 ; 1 pour une ambiance moyenne).
function Config.getAmbianceTipMultiplier(score: number): number
	local a = Config.Ambiance
	return math.clamp(1 + 0.5 * (math.clamp(score, 0, 1) - 0.5), a.tipFactorMin, a.tipFactorMax)
end

-- Multiplicateur de l'intervalle entre deux clients selon l'ambiance.
function Config.getAmbianceSpawnMultiplier(score: number): number
	local a = Config.Ambiance
	local t = math.clamp(score, 0, 1)
	return a.spawnSlowFactor + (a.spawnFastFactor - a.spawnSlowFactor) * t
end

-- Intervalle réel entre deux clients : base × ambiance × rush d'ouverture éventuel.
function Config.getCustomerSpawnInterval(ambianceScore: number, openingRush: boolean): number
	local interval = Config.CUSTOMER_SPAWN_INTERVAL * Config.getAmbianceSpawnMultiplier(ambianceScore)
	if openingRush then
		interval *= Config.EarlyGame.openingRushSpawnFactor
	end
	return math.clamp(interval, 1.5, 15)
end

-- Probabilité qu'un nouveau client soit VIP : base × ambiance × événement (Soirée VIP).
function Config.getVipChance(ambianceScore: number, eventFactor: number?): number
	local a = Config.Ambiance
	local t = math.clamp(ambianceScore, 0, 1)
	local factor = a.vipFactorMin + (a.vipFactorMax - a.vipFactorMin) * t
	local eventMult = if eventFactor and eventFactor > 0 then eventFactor else 1
	return math.clamp(Config.VIP_CHANCE * factor * eventMult, 0, 0.75)
end

-- Score de déco (0..1) : améliorations, recettes débloquées et Rebirths.
function Config.getDecorScore(upgrades: { [string]: number }, unlockedRecipes: number, rebirths: number): number
	local a = Config.Ambiance
	local function progress(value: number?, minValue: number, maxValue: number): number
		if maxValue <= minValue then
			return 1
		end
		local v = if type(value) == "number" then value else minValue
		return math.clamp((v - minValue) / (maxValue - minValue), 0, 1)
	end
	local oven = progress(upgrades.oven, 1, a.ovenDecorLevel)
	local counter = progress(upgrades.counter, 1, Config.COUNTER_MAX_LEVEL)
	local display = progress(upgrades.display, 1, Config.DISPLAY_MAX_LEVEL)
	local ovenSpeed = progress(upgrades.ovenSpeed, 1, Config.Upgrades.ovenSpeed.maxLevel)
	local terrace = progress(upgrades.terrace, 1, Config.Upgrades.terrace.maxLevel)
	local tips = progress(upgrades.tips, 1, Config.Upgrades.tips.maxLevel)
	local extraRecipes = math.max(0, #Config.RECIPE_IDS - 1)
	local recipes = if extraRecipes > 0 then math.clamp(unlockedRecipes / extraRecipes, 0, 1) else 1
	local base = 0.25 * oven
		+ 0.10 * counter
		+ 0.10 * display
		+ 0.10 * ovenSpeed
		+ 0.15 * terrace
		+ 0.10 * tips
		+ 0.20 * recipes
	local rebirthBonus = math.min(a.decorRebirthBonusMax, math.max(0, rebirths) * a.decorRebirthBonus)
	return math.clamp(base + rebirthBonus, 0, 1)
end

------------------------------------------------------------------------------
-- Prestige / Rebirth : « Ouvrir une nouvelle franchise »
------------------------------------------------------------------------------

-- Une fois les améliorations clés terminées et le seuil de cash atteint, le joueur peut
-- ouvrir une nouvelle franchise : sa pizzeria actuelle repart de zéro (cash, améliorations,
-- recettes, employés, décor) mais il garde ses Rebirths, ses multiplicateurs permanents,
-- ses Jetons Étoile, ses perks, ses cosmétiques, ses gamepasses, ses quêtes, sa série
-- quotidienne, ses statistiques et son classement.
export type PrestigePerkDef = {
	id: string,
	name: string,
	description: string,
	kind: string, -- "bonus" ou "cosmetic"
	maxLevel: number,
	costs: { number }, -- coût en Jetons Étoile de chaque niveau (costs[niveau + 1])
	step: number?, -- gain par niveau (bonus)
	unit: string?, -- "%" ou "€"
}

Config.Prestige = {
	BASE_COST = 75_000, -- cash à avoir pour le premier prestige
	COST_GROWTH = 1.65, -- courbe exponentielle douce du coût à chaque Rebirth
	MAX_REBIRTHS = 20,
	REVENUE_STEP = 0.25, -- +25 % de revenus par Rebirth jusqu'au palier doux
	REVENUE_SOFT_CAP = 10, -- au-delà de 10 Rebirths : rendement décroissant
	REVENUE_HIGH_STEP = 0.10, -- +10 % par Rebirth au-delà du palier doux
	STAR_BASE = 3, -- Jetons Étoile gagnés au premier Rebirth
	STAR_PER_REBIRTHS = 2, -- +1 Jeton Étoile tous les 2 Rebirths déjà effectués
	COOLDOWN_SECONDS = 6, -- anti-spam entre deux demandes de prestige
	PERK_COOLDOWN_SECONDS = 0.5,
	REQUEST_DISTANCE = Config.MAX_UPGRADE_DISTANCE,
	MAX_STARS = 1_000_000,
	-- Améliorations clés à terminer avant de pouvoir ouvrir une nouvelle franchise.
	REQUIREMENTS = {
		oven = 20,
		counter = Config.COUNTER_MAX_LEVEL,
		display = Config.DISPLAY_MAX_LEVEL,
		ovenSpeed = Config.Upgrades.ovenSpeed.maxLevel,
		terrace = Config.Upgrades.terrace.maxLevel,
		tips = Config.Upgrades.tips.maxLevel,
	},
}

-- Perks permanents achetés avec les Jetons Étoile. Ils survivent à tous les Rebirths.
Config.PRESTIGE_PERKS = {
	employeeSpeed = {
		id = "employeeSpeed",
		name = "Équipe étoilée",
		description = "Les employés se déplacent et agissent plus vite.",
		kind = "bonus",
		maxLevel = 5,
		costs = { 2, 3, 4, 5, 6 },
		step = 0.12, -- +12 % par niveau
		unit = "%",
	},
	vipTips = {
		id = "vipTips",
		name = "Pourboires VIP",
		description = "Augmente tous les pourboires reçus.",
		kind = "bonus",
		maxLevel = 5,
		costs = { 2, 3, 4, 5, 6 },
		step = 0.15, -- +15 % par niveau
		unit = "%",
	},
	cookSpeed = {
		id = "cookSpeed",
		name = "Four de maître",
		description = "Réduit le temps de cuisson de toutes les commandes.",
		kind = "bonus",
		maxLevel = 4,
		costs = { 3, 4, 5, 6 },
		step = 0.06, -- −6 % par niveau
		unit = "%",
	},
	headStart = {
		id = "headStart",
		name = "Prime de franchise",
		description = "Chaque nouvelle franchise démarre avec un capital.",
		kind = "bonus",
		maxLevel = 3,
		costs = { 2, 3, 5 },
		step = 300, -- +300 € au départ par niveau
		unit = "€",
	},
	goldSign = {
		id = "goldSign",
		name = "Enseigne dorée",
		description = "Une enseigne d'or pour ta pizzeria.",
		kind = "cosmetic",
		maxLevel = 1,
		costs = { 4 },
	},
	neonSign = {
		id = "neonSign",
		name = "Enseigne néon",
		description = "Une enseigne néon éclatante pour ta franchise.",
		kind = "cosmetic",
		maxLevel = 1,
		costs = { 8 },
	},
} :: { [string]: PrestigePerkDef }

Config.PRESTIGE_PERK_IDS = { "employeeSpeed", "vipTips", "cookSpeed", "headStart", "goldSign", "neonSign" } :: { string }

-- Cash à réunir (en plus des améliorations clés) pour le Rebirth suivant.
function Config.getPrestigeCost(rebirths: number): number
	local r = math.clamp(math.floor(rebirths), 0, Config.Prestige.MAX_REBIRTHS)
	local cost = Config.Prestige.BASE_COST * Config.Prestige.COST_GROWTH ^ r
	return math.min(math.floor(cost + 0.5), Config.MAX_MONEY)
end

-- Multiplicateur de revenus permanent (pizzas servies) pour un nombre de Rebirths.
-- 0 Rebirth = 1 ; 1 = 1,25 ; 10 = 3,5 ; puis +10 % par Rebirth (20 = 4,5).
function Config.getPrestigeRevenueMultiplier(rebirths: number): number
	local r = math.clamp(math.floor(rebirths), 0, Config.Prestige.MAX_REBIRTHS)
	local softCap = Config.Prestige.REVENUE_SOFT_CAP
	local low = math.min(r, softCap) * Config.Prestige.REVENUE_STEP
	local high = math.max(0, r - softCap) * Config.Prestige.REVENUE_HIGH_STEP
	return 1 + low + high
end

-- Jetons Étoile gagnés en passant du Rebirth `rebirths` au suivant (ex : 3, 3, 4, 4, 5...).
function Config.getPrestigeStarsReward(rebirths: number): number
	local r = math.max(0, math.floor(rebirths))
	local per = math.max(1, Config.Prestige.STAR_PER_REBIRTHS)
	return Config.Prestige.STAR_BASE + math.floor(r / per)
end

function Config.getPrestigePerk(id: string): PrestigePerkDef?
	return Config.PRESTIGE_PERKS[id]
end

-- Niveau d'un perk dans une table { [id] = niveau } (0 si absent ou invalide).
function Config.getPrestigePerkLevel(perks: { [string]: number }?, id: string): number
	if type(perks) ~= "table" then
		return 0
	end
	local def = Config.getPrestigePerk(id)
	if not def then
		return 0
	end
	local raw = perks[id]
	if type(raw) ~= "number" or raw ~= raw then
		return 0
	end
	return math.clamp(math.floor(raw), 0, def.maxLevel)
end

-- Coût du prochain niveau d'un perk (math.huge si inconnu ou déjà au niveau maximal).
function Config.getPrestigePerkCost(id: string, currentLevel: number): number
	local def = Config.getPrestigePerk(id)
	if not def then
		return math.huge
	end
	local level = math.clamp(math.floor(currentLevel), 0, def.maxLevel)
	if level >= def.maxLevel then
		return math.huge
	end
	local cost = def.costs[level + 1]
	if type(cost) ~= "number" then
		return math.huge
	end
	return cost
end

-- Effets cumulés des perks de Prestige.
function Config.getPrestigeEmployeeSpeedMultiplier(perks: { [string]: number }?): number
	local def = Config.PRESTIGE_PERKS.employeeSpeed
	local level = Config.getPrestigePerkLevel(perks, "employeeSpeed")
	return 1 + level * (def.step or 0)
end

function Config.getPrestigeTipMultiplier(perks: { [string]: number }?): number
	local def = Config.PRESTIGE_PERKS.vipTips
	local level = Config.getPrestigePerkLevel(perks, "vipTips")
	return 1 + level * (def.step or 0)
end

function Config.getPrestigeCookTimeMultiplier(perks: { [string]: number }?): number
	local def = Config.PRESTIGE_PERKS.cookSpeed
	local level = Config.getPrestigePerkLevel(perks, "cookSpeed")
	return math.max(0.5, 1 - level * (def.step or 0))
end

function Config.getPrestigeStartCash(perks: { [string]: number }?): number
	local def = Config.PRESTIGE_PERKS.headStart
	local level = Config.getPrestigePerkLevel(perks, "headStart")
	return math.floor(level * (def.step or 0) + 0.5)
end

-- Skin d'enseigne choisi (le plus prestigieux d'abord) : "neonSign", "goldSign" ou "".
function Config.getPrestigeSignSkin(perks: { [string]: number }?): string
	if Config.getPrestigePerkLevel(perks, "neonSign") >= 1 then
		return "neonSign"
	elseif Config.getPrestigePerkLevel(perks, "goldSign") >= 1 then
		return "goldSign"
	end
	return ""
end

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
	ambianceWeight = 2, -- poids de la note d'ambiance (en « avis virtuels ») dans la note globale
}

Config.Leaderboard = {
	refreshSeconds = 10, -- le classement du serveur est recalculé toutes les 10 secondes
	topCount = 5, -- nombre de pizzerias affichées dans chaque top
	maxNameLength = 20, -- longueur maximale d'un pseudo affiché
}

-- Note moyenne des avis visiteurs d'une pizzeria (0 si aucun avis).
function Config.getAverageRating(ratingSum: number, ratingCount: number): number
	if ratingCount <= 0 then
		return 0
	end
	return ratingSum / ratingCount
end

-- Note globale (0 à 5) : avis des visiteurs + note d'ambiance (propreté, déco, vitesse).
-- Sans avis visiteur, la note globale est simplement la note d'ambiance.
function Config.getCombinedRating(ratingSum: number, ratingCount: number, ambianceStars: number): number
	local ambiance = math.clamp(ambianceStars, 0, 5)
	local count = math.max(0, ratingCount)
	if count <= 0 then
		return ambiance
	end
	local weight = math.max(0, Config.Reviews.ambianceWeight)
	if weight <= 0 then
		return math.clamp(ratingSum / count, 0, 5)
	end
	return math.clamp((ratingSum + ambiance * weight) / (count + weight), 0, 5)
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
