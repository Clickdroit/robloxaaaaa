--!strict
--[[
	Fixtures de test : reproduit les valeurs de Config et ServerConfig utiles à SaveSchema.
	Economy et Employees sont les vrais modules (purs, sans API Roblox) ; Constructions, Startup
	et SaveSchema aussi. Les limites de Config/Prestige, Config/Reviews et ServerConfig sont
	recopiées ici (mêmes valeurs que dans src/) : elles ne servent qu'à borner le nettoyage.
]]

local Economy = require("../src/ReplicatedStorage/Shared/Config/Economy")
local Employees = require("../src/ReplicatedStorage/Shared/Config/Employees")
local Constructions = require("../src/ReplicatedStorage/Shared/Config/Constructions")
local ConstructionSlots = require("../src/ReplicatedStorage/Shared/Config/ConstructionSlots")
local HologramRules = require("../src/ReplicatedStorage/Shared/HologramRules")
local Startup = require("../src/ReplicatedStorage/Shared/Config/Startup")
local SaveSchema = require("../src/ServerScriptService/SaveSchema")

local Fixtures = {}

Fixtures.NOW = 1_800_000_000

local PERK_DEFS: { [string]: { maxLevel: number } } = {
	employeeSpeed = { maxLevel = 5 },
	vipTips = { maxLevel = 5 },
	cookSpeed = { maxLevel = 4 },
	headStart = { maxLevel = 3 },
	goldSign = { maxLevel = 1 },
	neonSign = { maxLevel = 1 },
}

local function makeDailyRewards(): { any }
	local rewards = {}
	for _ = 1, 7 do
		table.insert(rewards, { cash = 100 })
	end
	return rewards
end

Fixtures.config = {
	MAX_MONEY = Economy.MAX_MONEY,
	MAX_OVEN_LEVEL = Economy.MAX_OVEN_LEVEL,
	COUNTER_MAX_LEVEL = Economy.COUNTER_MAX_LEVEL,
	DISPLAY_MAX_LEVEL = Economy.DISPLAY_MAX_LEVEL,
	Upgrades = Employees.Upgrades,
	Employees = Employees.Employees,
	RECIPE_IDS = Economy.RECIPE_IDS,
	Recipes = Economy.Recipes,
	DAILY_REWARDS = makeDailyRewards(),
	Prestige = { MAX_REBIRTHS = 20 },
	PRESTIGE_PERK_IDS = { "employeeSpeed", "vipTips", "cookSpeed", "headStart", "goldSign", "neonSign" },
	getPrestigePerk = function(perkId: string)
		return PERK_DEFS[perkId]
	end,
	-- Fonctions pures de Config (Economy, Employees et formules de Customers, recopiées à
	-- l'identique car Config/Customers dépend de l'API Roblox script.Parent).
	getPizzaValue = Economy.getPizzaValue,
	getMaxReady = Economy.getMaxReady,
	getUnlockedOrders = Economy.getUnlockedOrders,
	getUpgradeCost = Employees.getUpgradeCost,
	getOrderPrice = function(order: any, ovenLevel: number): number
		local factor = Economy.getPizzaValue(ovenLevel) / Economy.BASE_PIZZA_VALUE
		return math.max(1, math.floor(order.price * factor))
	end,
	getCookTenths = function(order: any, counterLevel: number, ovenSpeedLevel: number?): number
		local speedLevel = if ovenSpeedLevel then ovenSpeedLevel else 1
		local factor = Economy.getPizzaIntervalTenths(counterLevel) / Economy.BASE_PIZZA_INTERVAL_TENTHS
		local speedFactor = Employees.getOvenSpeedFactor(speedLevel)
		return math.max(1, math.round(order.cookTime * Economy.TENTHS_PER_SECOND * factor * speedFactor))
	end,
	Reviews = { cooldownSeconds = 600, maxRatings = 1_000_000 },
	Constructions = Constructions,
	ConstructionSlots = ConstructionSlots,
	Startup = Startup,
}

-- Sous-ensemble représentatif de ServerConfig.QUESTS (identifiants et objectifs réels).
Fixtures.serverConfig = {
	PRESTIGE_MAX_STARS = 1_000_000,
	REVIEW_MAX_HISTORY = 50,
	QUESTS = {
		{ id = "serve_3", target = 3 },
		{ id = "serve_6", target = 6 },
		{ id = "earn_300", target = 300 },
		{ id = "upgrade_1", target = 1 },
		{ id = "cook_8", target = 8 },
		{ id = "review_1", target = 1 },
	},
}

Fixtures.Economy = Economy
Fixtures.Employees = Employees
Fixtures.Constructions = Constructions
Fixtures.ConstructionSlots = ConstructionSlots
Fixtures.HologramRules = HologramRules
Fixtures.Startup = Startup
Fixtures.SaveSchema = SaveSchema
Fixtures.deps = SaveSchema.buildDeps(Fixtures.config, Fixtures.serverConfig)

-- Fiche canonique neuve (mêmes conditions qu'un nouveau joueur).
function Fixtures.newProfile()
	return SaveSchema.sanitize(nil, nil, Fixtures.deps, Fixtures.NOW)
end

-- Copie profonde d'une valeur (tables, nombres, textes, booléens).
function Fixtures.clone(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, item in value do
		copy[Fixtures.clone(key)] = Fixtures.clone(item)
	end
	return copy
end

-- Nombre de clés d'une table (pour vérifier qu'aucun identifiant inconnu ne subsiste).
function Fixtures.countKeys(map: any): number
	local count = 0
	for _ in map do
		count += 1
	end
	return count
end

return Fixtures
