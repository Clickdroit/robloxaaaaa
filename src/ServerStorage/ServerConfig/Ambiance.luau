--!strict
--[[
	ServerConfig.Ambiance
	Ambiance de la pizzeria : propreté, déco et vitesse de service.
	Poids, formule du score (1 à 5 étoiles), multiplicateurs de pourboires, de fréquence des
	clients et de chance VIP. Réservé au serveur : le client reçoit seulement la note calculée.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local Customers = require(script.Parent:WaitForChild("Customers"))
local Reviews = require(script.Parent:WaitForChild("Reviews"))

local Ambiance = {}

-- Bornes de la note d'ambiance (en étoiles) ; le maximum est partagé avec les avis.
local STAR_MIN = 1
local STAR_MAX = Reviews.MAX_STARS

-- Multiplicateur de pourboire « neutre » (score 0,5) dans la formule d'ambiance.
local NEUTRAL_TIP_MULTIPLIER = 1

-- La note d'ambiance (1 à 5 étoiles) combine trois éléments observés par le serveur :
-- - la vitesse de service (patience restante des clients servis, clients partis sans payer) ;
-- - la propreté (tables débarrassées : les assiettes sales font baisser la note) ;
-- - la déco (améliorations, recettes débloquées, prestige).
-- Elle agit sur la note globale, les pourboires et la fréquence des clients (et des VIP).
Ambiance.Ambiance = {
	serviceWeight = 0.45,
	cleanWeight = 0.25,
	decorWeight = 0.30,
	historySize = 12, -- nombre des derniers clients pris en compte pour la vitesse de service
	neutralService = 0.55, -- score de service au départ (aucun client servi pour l'instant)
	dirtyDurationSeconds = 35, -- au bout de ce temps, une table se débarrasse toute seule
	cleanPromptDistance = 14, -- distance maximale pour débarrasser une table à la main
	tipFactorMin = 0.85, -- multiplicateur de pourboires minimal (ambiance très basse)
	tipFactorMax = 1.25, -- multiplicateur de pourboires maximal (ambiance parfaite)
	tipNeutralScore = 0.5, -- score d'ambiance « moyen » (multiplicateur neutre avant bornes)
	tipCurveSlope = 0.5, -- pente de la courbe des pourboires autour du score moyen
	spawnSlowFactor = 1.25, -- intervalle entre deux clients × 1,25 quand l'ambiance est très basse
	spawnFastFactor = 0.65, -- intervalle entre deux clients × 0,65 quand l'ambiance est parfaite
	spawnIntervalMin = 1.5, -- intervalle minimal entre deux clients (secondes)
	spawnIntervalMax = 15, -- intervalle maximal entre deux clients (secondes)
	vipFactorMin = 0.75, -- chance VIP minimale (ambiance très basse)
	vipFactorMax = 1.4, -- chance VIP maximale (ambiance parfaite)
	vipChanceMax = 0.75, -- plafond absolu de la chance VIP (entre 0 et 1)
	decorRebirthBonus = 0.02, -- bonus de déco par Rebirth (plafonné à 0,10)
	decorRebirthBonusMax = 0.10,
	ovenDecorLevel = Config.Prestige.REQUIREMENTS.oven, -- niveau de four qui compte comme « déco complète » (même seuil que le Prestige)
	-- Poids de chaque élément dans le score de déco (la somme vaut 1).
	decorWeights = {
		oven = 0.25,
		counter = 0.10,
		display = 0.10,
		ovenSpeed = 0.10,
		terrace = 0.15,
		tips = 0.10,
		recipes = 0.20,
	},
}

-- Score de service d'un client servi : 1 = servi avec toute sa patience, 0 = parti sans payer.
function Ambiance.getServiceOutcomeScore(remainingPatience: number, patienceSeconds: number): number
	if patienceSeconds <= 0 then
		return 0
	end
	return math.clamp(remainingPatience / patienceSeconds, 0, 1)
end

-- Note d'ambiance (1 à 5 étoiles, décimales) à partir du score global 0..1.
function Ambiance.getAmbianceStars(score: number): number
	return STAR_MIN + (STAR_MAX - STAR_MIN) * math.clamp(score, 0, 1)
end

-- Score global d'ambiance à partir des trois composantes (chacune entre 0 et 1).
function Ambiance.getAmbianceScore(serviceScore: number, cleanliness: number, decorScore: number): number
	local a = Ambiance.Ambiance
	return math.clamp(
		a.serviceWeight * math.clamp(serviceScore, 0, 1)
			+ a.cleanWeight * math.clamp(cleanliness, 0, 1)
			+ a.decorWeight * math.clamp(decorScore, 0, 1),
		0,
		1
	)
end

-- Multiplicateur de pourboires de l'ambiance (0,85 à 1,25 ; 1 pour une ambiance moyenne).
function Ambiance.getAmbianceTipMultiplier(score: number): number
	local a = Ambiance.Ambiance
	return math.clamp(
		NEUTRAL_TIP_MULTIPLIER + a.tipCurveSlope * (math.clamp(score, 0, 1) - a.tipNeutralScore),
		a.tipFactorMin,
		a.tipFactorMax
	)
end

-- Multiplicateur de l'intervalle entre deux clients selon l'ambiance.
function Ambiance.getAmbianceSpawnMultiplier(score: number): number
	local a = Ambiance.Ambiance
	local t = math.clamp(score, 0, 1)
	return a.spawnSlowFactor + (a.spawnFastFactor - a.spawnSlowFactor) * t
end

-- Intervalle réel entre deux clients : base × ambiance × rush d'ouverture éventuel.
function Ambiance.getCustomerSpawnInterval(ambianceScore: number, openingRush: boolean): number
	local a = Ambiance.Ambiance
	local interval = Customers.CUSTOMER_SPAWN_INTERVAL * Ambiance.getAmbianceSpawnMultiplier(ambianceScore)
	if openingRush then
		interval *= Customers.EARLY_OPENING_RUSH_SPAWN_FACTOR
	end
	return math.clamp(interval, a.spawnIntervalMin, a.spawnIntervalMax)
end

-- Probabilité qu'un nouveau client soit VIP : base × ambiance × événement (Heure VIP) × note.
function Ambiance.getVipChance(ambianceScore: number, eventFactor: number?): number
	local a = Ambiance.Ambiance
	local t = math.clamp(ambianceScore, 0, 1)
	local factor = a.vipFactorMin + (a.vipFactorMax - a.vipFactorMin) * t
	local eventMult = if eventFactor and eventFactor > 0 then eventFactor else 1
	return math.clamp(Customers.VIP_CHANCE * factor * eventMult, 0, a.vipChanceMax)
end

-- Score de déco (0..1) : améliorations, recettes débloquées et Rebirths.
function Ambiance.getDecorScore(upgrades: { [string]: number }, unlockedRecipes: number, rebirths: number): number
	local a = Ambiance.Ambiance
	local weights = a.decorWeights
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
	local base = weights.oven * oven
		+ weights.counter * counter
		+ weights.display * display
		+ weights.ovenSpeed * ovenSpeed
		+ weights.terrace * terrace
		+ weights.tips * tips
		+ weights.recipes * recipes
	local rebirthBonus = math.min(a.decorRebirthBonusMax, math.max(0, rebirths) * a.decorRebirthBonus)
	return math.clamp(base + rebirthBonus, 0, 1)
end

return Ambiance
