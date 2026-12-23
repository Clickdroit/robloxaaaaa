--!strict
--[[
	Config.Prestige
	Prestige / Rebirth : « Ouvrir une nouvelle franchise ». Coûts, multiplicateurs, Jetons Étoile
	et perks permanents, partagés serveur + client (le client affiche les coûts et les bonus).
	Les seuils anti-spam et plafonds réservés au serveur sont dans ServerConfig.Security.
]]

local Economy = require(script.Parent:WaitForChild("Economy"))
local Employees = require(script.Parent:WaitForChild("Employees"))

local Prestige = {}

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

-- Plancher du multiplicateur de temps de cuisson (perk « Four de maître »).
local COOK_TIME_MIN_MULTIPLIER = 0.5

-- Une fois les améliorations clés terminées et le seuil de cash atteint, le joueur peut
-- ouvrir une nouvelle franchise : sa pizzeria actuelle repart de zéro (cash, améliorations,
-- recettes, employés, décor) mais il garde ses Rebirths, ses multiplicateurs permanents,
-- ses Jetons Étoile, ses perks, ses cosmétiques, ses gamepasses, ses quêtes, sa série
-- quotidienne, ses statistiques et son classement.
Prestige.Prestige = {
	BASE_COST = 75_000, -- cash à avoir pour le premier prestige
	COST_GROWTH = 1.65, -- courbe exponentielle douce du coût à chaque Rebirth
	MAX_REBIRTHS = 20,
	REVENUE_STEP = 0.25, -- +25 % de revenus par Rebirth jusqu'au palier doux
	REVENUE_SOFT_CAP = 10, -- au-delà de 10 Rebirths : rendement décroissant
	REVENUE_HIGH_STEP = 0.10, -- +10 % par Rebirth au-delà du palier doux
	STAR_BASE = 3, -- Jetons Étoile gagnés au premier Rebirth
	STAR_PER_REBIRTHS = 2, -- +1 Jeton Étoile tous les 2 Rebirths déjà effectués
	PERK_COOLDOWN_SECONDS = 0.5, -- anti-spam des achats de perk (repris côté client pour le bouton)
	-- Améliorations clés à terminer avant de pouvoir ouvrir une nouvelle franchise.
	REQUIREMENTS = {
		oven = 20,
		counter = Economy.COUNTER_MAX_LEVEL,
		display = Economy.DISPLAY_MAX_LEVEL,
		ovenSpeed = Employees.Upgrades.ovenSpeed.maxLevel,
		terrace = Employees.Upgrades.terrace.maxLevel,
		tips = Employees.Upgrades.tips.maxLevel,
	},
}

-- Perks permanents achetés avec les Jetons Étoile. Ils survivent à tous les Rebirths.
Prestige.PRESTIGE_PERKS = {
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

Prestige.PRESTIGE_PERK_IDS =
	{ "employeeSpeed", "vipTips", "cookSpeed", "headStart", "goldSign", "neonSign" } :: { string }

-- Ordre d'affichage des prérequis d'amélioration (partagé serveur + client).
Prestige.REQUIREMENT_IDS = { "oven", "counter", "display", "ovenSpeed", "terrace", "tips" } :: { string }

-- Cash à réunir (en plus des améliorations clés) pour le Rebirth suivant.
function Prestige.getPrestigeCost(rebirths: number): number
	local r = math.clamp(math.floor(rebirths), 0, Prestige.Prestige.MAX_REBIRTHS)
	local cost = Prestige.Prestige.BASE_COST * Prestige.Prestige.COST_GROWTH ^ r
	return math.min(math.floor(cost + 0.5), Economy.MAX_MONEY)
end

-- Progression (0 à 1) vers le prochain Prestige : moyenne de l'avancement des 6 améliorations
-- clés et du cash requis. Sert à la barre de progression du HUD (le serveur reste seul juge).
-- upgrades : table { oven = niveau, counter = niveau, ... }.
function Prestige.getPrestigeProgress(upgrades: { [string]: number }, money: number, rebirths: number): number
	if rebirths >= Prestige.Prestige.MAX_REBIRTHS then
		return 1
	end
	local reqs = Prestige.Prestige.REQUIREMENTS
	local total = 0
	local count = 0
	for _, key in Prestige.REQUIREMENT_IDS do
		local target = reqs[key]
		if target and target > 0 then
			local current = upgrades[key]
			if type(current) ~= "number" then
				current = 1
			end
			total += math.clamp(current / target, 0, 1)
			count += 1
		end
	end
	local cost = Prestige.getPrestigeCost(rebirths)
	if cost > 0 then
		total += math.clamp(money / cost, 0, 1)
		count += 1
	end
	if count <= 0 then
		return 1
	end
	return math.clamp(total / count, 0, 1)
end

-- Multiplicateur de revenus permanent (pizzas servies) pour un nombre de Rebirths.
-- 0 Rebirth = 1 ; 1 = 1,25 ; 10 = 3,5 ; puis +10 % par Rebirth (20 = 4,5).
function Prestige.getPrestigeRevenueMultiplier(rebirths: number): number
	local r = math.clamp(math.floor(rebirths), 0, Prestige.Prestige.MAX_REBIRTHS)
	local softCap = Prestige.Prestige.REVENUE_SOFT_CAP
	local low = math.min(r, softCap) * Prestige.Prestige.REVENUE_STEP
	local high = math.max(0, r - softCap) * Prestige.Prestige.REVENUE_HIGH_STEP
	return 1 + low + high
end

-- Jetons Étoile gagnés en passant du Rebirth `rebirths` au suivant (ex : 3, 3, 4, 4, 5...).
function Prestige.getPrestigeStarsReward(rebirths: number): number
	local r = math.max(0, math.floor(rebirths))
	local per = math.max(1, Prestige.Prestige.STAR_PER_REBIRTHS)
	return Prestige.Prestige.STAR_BASE + math.floor(r / per)
end

function Prestige.getPrestigePerk(id: string): PrestigePerkDef?
	return Prestige.PRESTIGE_PERKS[id]
end

-- Niveau d'un perk dans une table { [id] = niveau } (0 si absent ou invalide).
function Prestige.getPrestigePerkLevel(perks: { [string]: number }?, id: string): number
	if type(perks) ~= "table" then
		return 0
	end
	local def = Prestige.getPrestigePerk(id)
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
function Prestige.getPrestigePerkCost(id: string, currentLevel: number): number
	local def = Prestige.getPrestigePerk(id)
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
function Prestige.getPrestigeEmployeeSpeedMultiplier(perks: { [string]: number }?): number
	local def = Prestige.PRESTIGE_PERKS.employeeSpeed
	local level = Prestige.getPrestigePerkLevel(perks, "employeeSpeed")
	return 1 + level * (def.step or 0)
end

function Prestige.getPrestigeTipMultiplier(perks: { [string]: number }?): number
	local def = Prestige.PRESTIGE_PERKS.vipTips
	local level = Prestige.getPrestigePerkLevel(perks, "vipTips")
	return 1 + level * (def.step or 0)
end

function Prestige.getPrestigeCookTimeMultiplier(perks: { [string]: number }?): number
	local def = Prestige.PRESTIGE_PERKS.cookSpeed
	local level = Prestige.getPrestigePerkLevel(perks, "cookSpeed")
	return math.max(COOK_TIME_MIN_MULTIPLIER, 1 - level * (def.step or 0))
end

function Prestige.getPrestigeStartCash(perks: { [string]: number }?): number
	local def = Prestige.PRESTIGE_PERKS.headStart
	local level = Prestige.getPrestigePerkLevel(perks, "headStart")
	return math.floor(level * (def.step or 0) + 0.5)
end

-- Skin d'enseigne choisi (le plus prestigieux d'abord) : "neonSign", "goldSign" ou "".
function Prestige.getPrestigeSignSkin(perks: { [string]: number }?): string
	if Prestige.getPrestigePerkLevel(perks, "neonSign") >= 1 then
		return "neonSign"
	elseif Prestige.getPrestigePerkLevel(perks, "goldSign") >= 1 then
		return "goldSign"
	end
	return ""
end

return Prestige
