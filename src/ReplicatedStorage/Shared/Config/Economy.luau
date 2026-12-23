--!strict
--[[
	Config.Economy
	Économie partagée serveur + client : argent, début de partie, four, comptoir, présentoir,
	recettes et prix. Fonctions pures : le client les lit pour afficher les bons montants,
	le serveur les utilise pour calculer les prix réels.
]]

local Economy = {}

export type Rarity = "Commune" | "Rare" | "Épique" | "Légendaire"

export type Order = {
	id: string,
	name: string,
	cookTime: number,
	price: number,
}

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

------------------------------------------------------------------------------
-- Argent et four à pizza (les pizzas à servir)
------------------------------------------------------------------------------

-- Argent donné à l'arrivée.
Economy.STARTING_MONEY = 0

-- Plafond de sécurité pour l'argent (bien en dessous de la limite exacte des nombres).
Economy.MAX_MONEY = 1_000_000_000_000_000

------------------------------------------------------------------------------
-- Début de partie (5 premières minutes plus dynamiques)
------------------------------------------------------------------------------

-- Les premiers paliers coûtent moins cher, puis le prix revient progressivement au prix normal.
-- Cela évite les temps morts du début : les premiers achats s'enchaînent sans attente.
-- Les minuteurs du rush d'ouverture (premier client, durée, fréquence) sont côté serveur
-- dans ServerConfig.Customers (ils ne concernent pas les prix affichés).
Economy.EarlyGame = {
	discountLevels = 6, -- le prix est réduit jusqu'au niveau 5, normal à partir du niveau 6
	ovenStartFactor = 0.55, -- four niveau 1 : 55 % du prix normal
	counterStartFactor = 0.7, -- comptoir niveau 1 : 70 % du prix normal
	displayStartFactor = 0.7, -- présentoir niveau 1 : 70 % du prix normal
}

-- Réduction progressive du prix d'un palier de début de partie (1 = prix normal).
function Economy.getEarlyDiscount(currentLevel: number, startFactor: number): number
	local levels = Economy.EarlyGame.discountLevels
	if currentLevel >= levels or levels <= 1 then
		return 1
	end
	local ratio = math.clamp((currentLevel - 1) / (levels - 1), 0, 1)
	return startFactor + (1 - startFactor) * ratio
end

-- Nombre de dixièmes de seconde dans une seconde (durées de cuisson).
Economy.TENTHS_PER_SECOND = 10

-- Niveau maximal du four.
Economy.MAX_OVEN_LEVEL = 50

-- Valeur d'une pizza au niveau 1.
Economy.BASE_PIZZA_VALUE = 5

-- Note : les recettes ont été rééquilibrées pour que chaque déblocage augmente la marge
-- par seconde de cuisson (Margherita 1,7 €/s, Pepperoni 2 €/s, Diavola 2,4 €/s,
-- Quattro Formaggi 2,8 €/s, Calzone 3,25 €/s, Tiramisu 6,7 €/s).

-- Exposant de la courbe de valeur d'une pizza selon le niveau du four (5 × niveau^1,5).
local OVEN_VALUE_EXPONENT = 1.5

-- Temps d'attente visé, en secondes, pour acheter l'amélioration suivante.
-- 10 s au niveau 1, puis jusqu'à 1 800 s au niveau maximal. La courbe est plus raide qu'avant
-- pour accompagner les recettes plus rentables et garder un premier Prestige vers 1 h 30 – 2 h 30.
Economy.OVEN_WAIT_MIN_SECONDS = 10
Economy.OVEN_WAIT_MAX_SECONDS = 1_800

-- Valeur d'une pizza servie pour un niveau de four donné.
-- Elle augmente plus vite qu'avant : 5 × niveau^1,5, arrondi à l'euro inférieur.
-- Niveau 1 = 5 €, niveau 2 = 14 €, niveau 10 = 158 €, niveau 50 = 1 767 €.
function Economy.getPizzaValue(ovenLevel: number): number
	return math.floor(Economy.BASE_PIZZA_VALUE * ovenLevel ^ OVEN_VALUE_EXPONENT)
end

-- Temps d'attente visé (en secondes) pour passer au niveau suivant du four.
-- Il augmente avec le niveau : 10 s au niveau 1, 1 800 s au niveau 50.
function Economy.getOvenWaitSeconds(ovenLevel: number): number
	local clampedLevel = math.clamp(ovenLevel, 1, Economy.MAX_OVEN_LEVEL)
	local ratio = (clampedLevel - 1) / (Economy.MAX_OVEN_LEVEL - 1)
	return Economy.OVEN_WAIT_MIN_SECONDS + (Economy.OVEN_WAIT_MAX_SECONDS - Economy.OVEN_WAIT_MIN_SECONDS) * ratio
end

-- Prix pour passer au niveau suivant du four.
-- On vise le temps d'attente ci-dessus, en supposant que le joueur sert chaque pizza
-- dès qu'elle est prête : prix = revenu par seconde × temps d'attente.
-- Les premiers niveaux sont réduits (Economy.EarlyGame) : niveau 1 -> 2 = 13 €, puis le prix
-- revient progressivement au prix normal à partir du niveau 6.
function Economy.getOvenPrice(ovenLevel: number): number
	local intervalSeconds = Economy.BASE_PIZZA_INTERVAL_TENTHS / Economy.TENTHS_PER_SECOND
	local incomePerSecond = Economy.getPizzaValue(ovenLevel) / intervalSeconds
	local earlyFactor = Economy.getEarlyDiscount(ovenLevel, Economy.EarlyGame.ovenStartFactor)
	return math.floor(incomePerSecond * Economy.getOvenWaitSeconds(ovenLevel) * earlyFactor)
end

------------------------------------------------------------------------------
-- Comptoir (vitesse de cuisson) et présentoir (pizzas prêtes)
------------------------------------------------------------------------------

-- Temps de cuisson d'une pizza au comptoir niveau 1, en dixièmes de seconde.
Economy.BASE_PIZZA_INTERVAL_TENTHS = 20

-- Gain de vitesse par niveau de comptoir (en dixièmes de seconde).
Economy.COUNTER_STEP_TENTHS = 2

-- Temps de cuisson minimal, même au niveau maximal du comptoir.
Economy.MIN_PIZZA_INTERVAL_TENTHS = 6

-- Niveau maximal et prix de base du comptoir.
Economy.COUNTER_MAX_LEVEL = 8
Economy.COUNTER_BASE_PRICE = 60

-- Pizzas prêtes en plus du présentoir (niveau 1 = 2 + 1 = 3 pizzas).
Economy.BASE_MAX_READY = 2

-- Niveau maximal et prix de base du présentoir.
Economy.DISPLAY_MAX_LEVEL = 5
Economy.DISPLAY_BASE_PRICE = 80

-- Temps de cuisson d'une pizza pour un niveau de comptoir donné (en dixièmes).
-- Comptoir 1 = 20 (2 s), 2 = 18 (1,8 s)... jusqu'à 6 (0,6 s).
function Economy.getPizzaIntervalTenths(counterLevel: number): number
	return math.max(
		Economy.MIN_PIZZA_INTERVAL_TENTHS,
		Economy.BASE_PIZZA_INTERVAL_TENTHS - Economy.COUNTER_STEP_TENTHS * (counterLevel - 1)
	)
end

-- Nombre maximal de pizzas prêtes pour un niveau de présentoir donné.
-- Présentoir 1 = 3 pizzas, présentoir 5 = 7 pizzas.
function Economy.getMaxReady(displayLevel: number): number
	return Economy.BASE_MAX_READY + displayLevel
end

-- Prix pour passer au niveau suivant du comptoir (réduit sur les premiers niveaux).
function Economy.getCounterPrice(counterLevel: number): number
	local earlyFactor = Economy.getEarlyDiscount(counterLevel, Economy.EarlyGame.counterStartFactor)
	return math.floor(Economy.COUNTER_BASE_PRICE * counterLevel * earlyFactor + 0.5)
end

-- Prix pour passer au niveau suivant du présentoir (réduit sur les premiers niveaux).
function Economy.getDisplayPrice(displayLevel: number): number
	local earlyFactor = Economy.getEarlyDiscount(displayLevel, Economy.EarlyGame.displayStartFactor)
	return math.floor(Economy.DISPLAY_BASE_PRICE * displayLevel * earlyFactor + 0.5)
end

------------------------------------------------------------------------------
-- Recettes (plats à débloquer)
------------------------------------------------------------------------------

-- Toutes les recettes du jeu, rangées par identifiant.
-- Margherita est débloquée dès le départ : les 5 autres recettes s'achètent.
Economy.Recipes = {
	Margherita = {
		id = "Margherita",
		name = "Margherita",
		description = "Tomate, mozzarella, basilic frais.",
		unlockCost = 0,
		cookTime = 3,
		price = 5,
		rarity = "Commune",
	},
	Pepperoni = {
		id = "Pepperoni",
		name = "Pepperoni",
		description = "Tomate, mozzarella, pepperoni épicé.",
		unlockCost = 60,
		cookTime = 4,
		price = 8,
		rarity = "Commune",
	},
	Diavola = {
		id = "Diavola",
		name = "Diavola",
		description = "Tomate, mozzarella, salami piquant.",
		unlockCost = 450,
		cookTime = 5,
		price = 12,
		rarity = "Rare",
	},
	QuattroFormaggi = {
		id = "QuattroFormaggi",
		name = "Quattro Formaggi",
		description = "Quatre fromages fondants.",
		unlockCost = 2_000,
		cookTime = 6,
		price = 17,
		rarity = "Rare",
	},
	Calzone = {
		id = "Calzone",
		name = "Calzone",
		description = "Chausson doré jambon-fromage.",
		unlockCost = 8_000,
		cookTime = 8,
		price = 26,
		rarity = "Épique",
	},
	Tiramisu = {
		id = "Tiramisu",
		name = "Tiramisu",
		description = "Dessert au café et au mascarpone.",
		unlockCost = 28_000,
		cookTime = 6,
		price = 40,
		rarity = "Légendaire",
	},
} :: { [string]: Recipe }

-- Ordre d'affichage des recettes (boutique, listes).
Economy.RECIPE_IDS = { "Margherita", "Pepperoni", "Diavola", "QuattroFormaggi", "Calzone", "Tiramisu" } :: { string }

-- Renvoie la recette d'un identifiant, ou nil si elle n'existe pas.
function Economy.getRecipe(id: string): Recipe?
	return Economy.Recipes[id]
end

-- Renvoie le nom affiché d'une commande (recette connue), ou l'identifiant sinon.
function Economy.getRecipeName(id: string): string
	local recipe = Economy.Recipes[id]
	if recipe then
		return recipe.name
	end
	return id
end

-- Vrai si une recette est débloquée pour une table de recettes débloquées.
-- Les recettes à 0 € (Margherita) sont toujours débloquées.
function Economy.isRecipeUnlocked(unlocked: { [string]: boolean }, id: string): boolean
	local recipe = Economy.Recipes[id]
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
function Economy.getUnlockedOrders(unlocked: { [string]: boolean }): { Order }
	local orders: { Order } = {}
	for _, id in Economy.RECIPE_IDS do
		if Economy.isRecipeUnlocked(unlocked, id) then
			table.insert(orders, Economy.Recipes[id])
		end
	end
	if #orders == 0 then
		table.insert(orders, Economy.Recipes.Margherita)
	end
	return orders
end

return Economy
