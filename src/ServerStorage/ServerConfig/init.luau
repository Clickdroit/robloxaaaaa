--!strict
--[[
	ServerConfig
	Réglages réservés au serveur (ServerStorage) : jamais envoyés au client.
	Le dossier ServerConfig/ est découpé en modules thématiques :
	- Security : seuils anti-triche, distances, délais anti-spam et plafonds ;
	- Customers : patience, apparition, VIP, déplacement, repas, pourboire de base, début de partie ;
	- Events : Rush du Midi, Critique Gastronomique, Heure VIP ;
	- Monetization : Gamepasses, Developer Products et Rush Hour ;
	- Ambiance : propreté, déco, vitesse de service et multiplicateurs ;
	- Quests : liste des quêtes, textes et tirage des quêtes du jour ;
	- Retention : délai de rupture de la série quotidienne ;
	- Reviews : paramètres, formules et formats des avis, de la réputation et du classement.

	Les réglages partagés serveur + client (prix, recettes, employés, prestige, rétention,
	affichage) restent dans ReplicatedStorage.Shared.Config.
]]

local Security = require(script:WaitForChild("Security"))
local Customers = require(script:WaitForChild("Customers"))
local Events = require(script:WaitForChild("Events"))
local Monetization = require(script:WaitForChild("Monetization"))
local Ambiance = require(script:WaitForChild("Ambiance"))
local Quests = require(script:WaitForChild("Quests"))
local Retention = require(script:WaitForChild("Retention"))
local Reviews = require(script:WaitForChild("Reviews"))

local ServerConfig = {}

-- Types publics côté serveur.
export type GamepassConfig = Monetization.GamepassConfig
export type DeveloperProductConfig = Monetization.DeveloperProductConfig
export type QuestKind = Quests.QuestKind
export type QuestDef = Quests.QuestDef

------------------------------------------------------------------------------
-- Anti-triche et limites (Security)
------------------------------------------------------------------------------

ServerConfig.MAX_UPGRADE_DISTANCE = Security.MAX_UPGRADE_DISTANCE
ServerConfig.UPGRADE_COOLDOWN = Security.UPGRADE_COOLDOWN
ServerConfig.OVEN_INTERACT_DISTANCE = Security.OVEN_INTERACT_DISTANCE
ServerConfig.STARTUP_INTERACT_DISTANCE = Security.STARTUP_INTERACT_DISTANCE
ServerConfig.STARTUP_ACTION_COOLDOWN = Security.STARTUP_ACTION_COOLDOWN
ServerConfig.CONSTRUCTION_INTERACT_DISTANCE = Security.CONSTRUCTION_INTERACT_DISTANCE
ServerConfig.CONSTRUCTION_ACTION_COOLDOWN = Security.CONSTRUCTION_ACTION_COOLDOWN
ServerConfig.SERVE_DISTANCE = Security.SERVE_DISTANCE
ServerConfig.OVEN_ACTION_COOLDOWN = Security.OVEN_ACTION_COOLDOWN
ServerConfig.SERVE_ACTION_COOLDOWN = Security.SERVE_ACTION_COOLDOWN
ServerConfig.PRODUCTION_TICK = Security.PRODUCTION_TICK
ServerConfig.PRESTIGE_COOLDOWN_SECONDS = Security.PRESTIGE_COOLDOWN_SECONDS
ServerConfig.PRESTIGE_REQUEST_DISTANCE = Security.PRESTIGE_REQUEST_DISTANCE
ServerConfig.PRESTIGE_MAX_STARS = Security.PRESTIGE_MAX_STARS
ServerConfig.REVIEW_SUBMIT_COOLDOWN = Security.REVIEW_SUBMIT_COOLDOWN
ServerConfig.REVIEW_DETECT_INTERVAL = Security.REVIEW_DETECT_INTERVAL
ServerConfig.REVIEW_MAX_HISTORY = Security.REVIEW_MAX_HISTORY

------------------------------------------------------------------------------
-- Clients PNJ et début de partie (Customers)
------------------------------------------------------------------------------

ServerConfig.CUSTOMER_PATIENCE = Customers.CUSTOMER_PATIENCE
ServerConfig.CUSTOMER_EAT_TIME = Customers.CUSTOMER_EAT_TIME
ServerConfig.ORDER_MAX_TIP = Customers.ORDER_MAX_TIP
ServerConfig.ORDER_TIP_RATE = Customers.ORDER_TIP_RATE
ServerConfig.VIP_CHANCE = Customers.VIP_CHANCE
ServerConfig.VIP_PAY_MULTIPLIER = Customers.VIP_PAY_MULTIPLIER
ServerConfig.VIP_TIP_MULTIPLIER = Customers.VIP_TIP_MULTIPLIER
ServerConfig.MANUAL_FAST_THRESHOLD = Customers.MANUAL_FAST_THRESHOLD
ServerConfig.MANUAL_FAST_TIP_BONUS = Customers.MANUAL_FAST_TIP_BONUS
ServerConfig.HOT_PIZZA_WINDOW_SECONDS = Customers.HOT_PIZZA_WINDOW_SECONDS
ServerConfig.HOT_PIZZA_PRICE_BONUS = Customers.HOT_PIZZA_PRICE_BONUS
ServerConfig.CUSTOMER_FIRST_SPAWN_DELAY = Customers.CUSTOMER_FIRST_SPAWN_DELAY
ServerConfig.CUSTOMER_SPAWN_INTERVAL = Customers.CUSTOMER_SPAWN_INTERVAL
ServerConfig.CUSTOMER_WALK_SPEED = Customers.CUSTOMER_WALK_SPEED
ServerConfig.EARLY_FIRST_CLIENT_DELAY = Customers.EARLY_FIRST_CLIENT_DELAY
ServerConfig.EARLY_OPENING_RUSH_SECONDS = Customers.EARLY_OPENING_RUSH_SECONDS
ServerConfig.EARLY_OPENING_RUSH_SPAWN_FACTOR = Customers.EARLY_OPENING_RUSH_SPAWN_FACTOR
ServerConfig.getTip = Customers.getTip

------------------------------------------------------------------------------
-- Événements (Events)
------------------------------------------------------------------------------

ServerConfig.Events = Events.Events

------------------------------------------------------------------------------
-- Monétisation (Monetization)
------------------------------------------------------------------------------

ServerConfig.PLACEHOLDER_ID = Monetization.PLACEHOLDER_ID
ServerConfig.GAMEPASSES = Monetization.GAMEPASSES
ServerConfig.DEVELOPER_PRODUCTS = Monetization.DEVELOPER_PRODUCTS
ServerConfig.RUSH_HOUR = Monetization.RUSH_HOUR

------------------------------------------------------------------------------
-- Ambiance (Ambiance)
------------------------------------------------------------------------------

ServerConfig.Ambiance = Ambiance.Ambiance
ServerConfig.getServiceOutcomeScore = Ambiance.getServiceOutcomeScore
ServerConfig.getAmbianceStars = Ambiance.getAmbianceStars
ServerConfig.getAmbianceScore = Ambiance.getAmbianceScore
ServerConfig.getAmbianceTipMultiplier = Ambiance.getAmbianceTipMultiplier
ServerConfig.getAmbianceSpawnMultiplier = Ambiance.getAmbianceSpawnMultiplier
ServerConfig.getCustomerSpawnInterval = Ambiance.getCustomerSpawnInterval
ServerConfig.getVipChance = Ambiance.getVipChance
ServerConfig.getDecorScore = Ambiance.getDecorScore

------------------------------------------------------------------------------
-- Quêtes (Quests)
------------------------------------------------------------------------------

ServerConfig.QUESTS = Quests.QUESTS
ServerConfig.getQuest = Quests.getQuest
ServerConfig.getQuestText = Quests.getQuestText
ServerConfig.getDailyQuests = Quests.getDailyQuests

------------------------------------------------------------------------------
-- Rétention : rupture de série quotidienne (Retention)
------------------------------------------------------------------------------

ServerConfig.DAILY_MISSED_SECONDS = Retention.DAILY_MISSED_SECONDS

------------------------------------------------------------------------------
-- Avis, réputation et classement (Reviews)
------------------------------------------------------------------------------

ServerConfig.REVIEW_TIP_BONUS_MAX = Reviews.TIP_BONUS_MAX
ServerConfig.REVIEW_TIP_BASE_STARS = Reviews.TIP_BASE_STARS
ServerConfig.REVIEW_MAX_STARS = Reviews.MAX_STARS
ServerConfig.REVIEW_AMBIANCE_WEIGHT = Reviews.AMBIANCE_WEIGHT
ServerConfig.REVIEW_VIP_RATING_MIN = Reviews.VIP_RATING_MIN
ServerConfig.REVIEW_VIP_RATING_MAX = Reviews.VIP_RATING_MAX
ServerConfig.getRatingVipFactor = Reviews.getRatingVipFactor
ServerConfig.LEADERBOARD_REFRESH_SECONDS = Reviews.LEADERBOARD_REFRESH_SECONDS
ServerConfig.LEADERBOARD_MAX_NAME_LENGTH = Reviews.LEADERBOARD_MAX_NAME_LENGTH
ServerConfig.getAverageRating = Reviews.getAverageRating
ServerConfig.getCombinedRating = Reviews.getCombinedRating
ServerConfig.getReputationBonus = Reviews.getReputationBonus
ServerConfig.getReputationMultiplier = Reviews.getReputationMultiplier
ServerConfig.formatStars = Reviews.formatStars
ServerConfig.shortenName = Reviews.shortenName

return ServerConfig
