--!strict
--[[
	Config.Customers
	Commandes servies et prix vus par le joueur (partagé serveur + client).
	Les réglages internes des PNJ (patience, apparition, VIP, pourboire de base) sont
	réservés au serveur : voir ServerConfig.Customers.
]]

local Economy = require(script.Parent:WaitForChild("Economy"))
local Employees = require(script.Parent:WaitForChild("Employees"))

local Customers = {}

-- Menu des commandes débloquées au départ (conservé pour le client et les anciens appels).
Customers.ORDERS = { Economy.Recipes.Margherita } :: { Economy.Order }

-- Plafond absolu de clients actifs sur une parcelle : 1 au comptoir + toutes les tables
-- de la terrasse au niveau maximal (2 tables de base + 2 niveaux = 4 tables, soit 5 clients).
Customers.MAX_CUSTOMERS_PER_PLOT = 1 + Employees.BASE_TERRACE_TABLES + (Employees.Upgrades.terrace.maxLevel - 1)

-- Temps de cuisson (en dixièmes de seconde) d'une commande pour un niveau de comptoir,
-- accéléré en plus par l'amélioration « Four rapide » (niveau facultatif, 1 par défaut).
-- Comptoir niveau 1 : cookTime secondes ; le comptoir accélère la cuisson comme le reste.
function Customers.getCookTenths(order: Economy.Order, counterLevel: number, ovenSpeedLevel: number?): number
	local speedLevel = if ovenSpeedLevel then ovenSpeedLevel else 1
	local factor = Economy.getPizzaIntervalTenths(counterLevel) / Economy.BASE_PIZZA_INTERVAL_TENTHS
	local speedFactor = Employees.getOvenSpeedFactor(speedLevel)
	return math.max(1, math.round(order.cookTime * Economy.TENTHS_PER_SECOND * factor * speedFactor))
end

-- Prix d'une commande (avant pourboire) pour un niveau de four donné.
-- Le prix de base de la commande suit la valeur de la pizza du four (×1 au niveau 1).
function Customers.getOrderPrice(order: Economy.Order, ovenLevel: number): number
	local factor = Economy.getPizzaValue(ovenLevel) / Economy.BASE_PIZZA_VALUE
	return math.max(1, math.floor(order.price * factor))
end

-- Nombre maximal de clients actifs sur une parcelle : 1 au comptoir + les tables de la terrasse.
function Customers.getMaxCustomers(terraceLevel: number): number
	return math.min(1 + Employees.getTerraceTables(terraceLevel), Customers.MAX_CUSTOMERS_PER_PLOT)
end

return Customers
