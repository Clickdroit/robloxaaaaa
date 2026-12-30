--!strict
--[[
	Config
	Point d'entrée des réglages partagés serveur + client.
	Le dossier Config/ est découpé en modules thématiques :
	- PlotLayout : parcelles (nombre, espacement, taille) ;
	- Economy : argent, début de partie, four, comptoir, présentoir, recettes et prix ;
	- Employees : employés PNJ et améliorations du restaurant ;
	- Customers : commandes servies, prix et capacité d'accueil ;
	- Prestige : franchises, Rebirths, Jetons Étoile et perks permanents ;
	- Retention : récompenses quotidiennes ;
	- Reviews : avis et classement (limites d'affichage) ;
	- Constructions : catalogue des éléments constructibles (refonte tycoon) ;
	- ConstructionSlots : emplacements physiques du terrain (refonte tycoon) ;
	- Startup : contrats de lancement (compatibilité des sauvegardes) ;
	- CityConfig : ville vivante (circulation, piétons, cycle jour/nuit, bâtiments accessibles) ;
	- Ui : formatage des montants et des durées.

	Les réglages réservés au serveur (événements, monétisation, ambiance, quêtes, formules
	de réputation, anti-triche, apparition des clients) sont dans ServerStorage.ServerConfig :
	ils ne sont jamais envoyés au client.

	Ce module ré-exporte la même API publique qu'avant : les require("Config") existants
	continuent de fonctionner sans changement.
]]

local PlotLayout = require(script:WaitForChild("PlotLayout"))
local Economy = require(script:WaitForChild("Economy"))
local Employees = require(script:WaitForChild("Employees"))
local Customers = require(script:WaitForChild("Customers"))
local Prestige = require(script:WaitForChild("Prestige"))
local Retention = require(script:WaitForChild("Retention"))
local Reviews = require(script:WaitForChild("Reviews"))
local Ui = require(script:WaitForChild("Ui"))
local Constructions = require(script:WaitForChild("Constructions"))
local ConstructionSlots = require(script:WaitForChild("ConstructionSlots"))
local Startup = require(script:WaitForChild("Startup"))
local CityConfig = require(script:WaitForChild("CityConfig"))

local Config = {}

-- Types publics (mêmes noms qu'avant).
export type Order = Economy.Order
export type Rarity = Economy.Rarity
export type Recipe = Economy.Recipe
export type EmployeeKind = Employees.EmployeeKind
export type EmployeeDef = Employees.EmployeeDef
export type UpgradeId = Employees.UpgradeId
export type UpgradeDef = Employees.UpgradeDef
export type PrestigePerkDef = Prestige.PrestigePerkDef
export type DailyReward = Retention.DailyReward
export type ConstructionDef = Constructions.ConstructionDef
export type ConstructionKind = Constructions.ConstructionKind
export type StartupContract = Startup.StartupContract
export type StartupRequirement = Startup.StartupRequirement
export type StartupState = Startup.StartupState

------------------------------------------------------------------------------
-- Parcelles (PlotLayout)
------------------------------------------------------------------------------

Config.PlotLayout = PlotLayout
Config.MAX_PLOTS = PlotLayout.MAX_PLOTS
Config.PLOT_SPACING = PlotLayout.PLOT_SPACING
Config.PLOT_SIZE = PlotLayout.PLOT_SIZE

------------------------------------------------------------------------------
-- Économie et recettes (Economy)
------------------------------------------------------------------------------

Config.STARTING_MONEY = Economy.STARTING_MONEY
Config.MAX_MONEY = Economy.MAX_MONEY
Config.EarlyGame = Economy.EarlyGame
Config.getEarlyDiscount = Economy.getEarlyDiscount
Config.MAX_OVEN_LEVEL = Economy.MAX_OVEN_LEVEL
Config.BASE_PIZZA_VALUE = Economy.BASE_PIZZA_VALUE
Config.OVEN_WAIT_MIN_SECONDS = Economy.OVEN_WAIT_MIN_SECONDS
Config.OVEN_WAIT_MAX_SECONDS = Economy.OVEN_WAIT_MAX_SECONDS
Config.getPizzaValue = Economy.getPizzaValue
Config.getOvenWaitSeconds = Economy.getOvenWaitSeconds
Config.getOvenPrice = Economy.getOvenPrice
Config.BASE_PIZZA_INTERVAL_TENTHS = Economy.BASE_PIZZA_INTERVAL_TENTHS
Config.COUNTER_STEP_TENTHS = Economy.COUNTER_STEP_TENTHS
Config.MIN_PIZZA_INTERVAL_TENTHS = Economy.MIN_PIZZA_INTERVAL_TENTHS
Config.COUNTER_MAX_LEVEL = Economy.COUNTER_MAX_LEVEL
Config.COUNTER_BASE_PRICE = Economy.COUNTER_BASE_PRICE
Config.BASE_MAX_READY = Economy.BASE_MAX_READY
Config.DISPLAY_MAX_LEVEL = Economy.DISPLAY_MAX_LEVEL
Config.DISPLAY_BASE_PRICE = Economy.DISPLAY_BASE_PRICE
Config.getPizzaIntervalTenths = Economy.getPizzaIntervalTenths
Config.getMaxReady = Economy.getMaxReady
Config.getCounterPrice = Economy.getCounterPrice
Config.getDisplayPrice = Economy.getDisplayPrice
Config.Recipes = Economy.Recipes
Config.RECIPE_IDS = Economy.RECIPE_IDS
Config.getRecipe = Economy.getRecipe
Config.getRecipeName = Economy.getRecipeName
Config.isRecipeUnlocked = Economy.isRecipeUnlocked
Config.getUnlockedOrders = Economy.getUnlockedOrders

------------------------------------------------------------------------------
-- Employés et améliorations du restaurant (Employees)
------------------------------------------------------------------------------

Config.Employees = Employees.Employees
Config.getEmployee = Employees.getEmployee
Config.getEmployeeUpgradeCost = Employees.getEmployeeUpgradeCost
Config.getEmployeeCooldown = Employees.getEmployeeCooldown
Config.getEmployeeSpeed = Employees.getEmployeeSpeed
Config.Upgrades = Employees.Upgrades
Config.UPGRADE_IDS = Employees.UPGRADE_IDS
Config.OVEN_SPEED_STEP = Employees.OVEN_SPEED_STEP
Config.TIP_MULTIPLIER_STEP = Employees.TIP_MULTIPLIER_STEP
Config.BASE_TERRACE_TABLES = Employees.BASE_TERRACE_TABLES
Config.getUpgrade = Employees.getUpgrade
Config.getUpgradeCost = Employees.getUpgradeCost
Config.getOvenSpeedFactor = Employees.getOvenSpeedFactor
Config.getTipMultiplier = Employees.getTipMultiplier
Config.getTerraceTables = Employees.getTerraceTables

------------------------------------------------------------------------------
-- Commandes servies (Customers)
------------------------------------------------------------------------------

Config.ORDERS = Customers.ORDERS
Config.MAX_CUSTOMERS_PER_PLOT = Customers.MAX_CUSTOMERS_PER_PLOT
Config.getCookTenths = Customers.getCookTenths
Config.getOrderPrice = Customers.getOrderPrice
Config.getMaxCustomers = Customers.getMaxCustomers

------------------------------------------------------------------------------
-- Prestige / Rebirth (Prestige)
------------------------------------------------------------------------------

Config.Prestige = Prestige.Prestige
Config.PRESTIGE_PERKS = Prestige.PRESTIGE_PERKS
Config.PRESTIGE_PERK_IDS = Prestige.PRESTIGE_PERK_IDS
Config.REQUIREMENT_IDS = Prestige.REQUIREMENT_IDS
Config.getPrestigeCost = Prestige.getPrestigeCost
Config.getPrestigeProgress = Prestige.getPrestigeProgress
Config.getPrestigeRevenueMultiplier = Prestige.getPrestigeRevenueMultiplier
Config.getPrestigeStarsReward = Prestige.getPrestigeStarsReward
Config.getPrestigePerk = Prestige.getPrestigePerk
Config.getPrestigePerkLevel = Prestige.getPrestigePerkLevel
Config.getPrestigePerkCost = Prestige.getPrestigePerkCost
Config.getPrestigeEmployeeSpeedMultiplier = Prestige.getPrestigeEmployeeSpeedMultiplier
Config.getPrestigeTipMultiplier = Prestige.getPrestigeTipMultiplier
Config.getPrestigeCookTimeMultiplier = Prestige.getPrestigeCookTimeMultiplier
Config.getPrestigeStartCash = Prestige.getPrestigeStartCash
Config.getPrestigeSignSkin = Prestige.getPrestigeSignSkin

------------------------------------------------------------------------------
-- Rétention : récompenses quotidiennes (Retention)
------------------------------------------------------------------------------

Config.Retention = Retention.Retention
Config.DAILY_REWARDS = Retention.DAILY_REWARDS
Config.getDailyReward = Retention.getDailyReward
Config.getDailyRewardText = Retention.getDailyRewardText

------------------------------------------------------------------------------
-- Avis et classement : limites d'affichage (Reviews)
------------------------------------------------------------------------------

Config.Reviews = Reviews.Reviews
Config.Leaderboard = Reviews.Leaderboard

------------------------------------------------------------------------------
-- Refonte tycoon : constructions et contrats de lancement (Constructions, Startup)
------------------------------------------------------------------------------

Config.Constructions = Constructions
Config.ConstructionSlots = ConstructionSlots
Config.Startup = Startup

------------------------------------------------------------------------------
-- Ville vivante (CityConfig)
------------------------------------------------------------------------------

Config.City = CityConfig

------------------------------------------------------------------------------
-- Affichage (Ui)
------------------------------------------------------------------------------

Config.formatInterval = Ui.formatInterval
Config.formatMoney = Ui.formatMoney

return Config
