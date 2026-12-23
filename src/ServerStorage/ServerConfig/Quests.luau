--!strict
--[[
	ServerConfig.Quests
	Quêtes journalières : liste complète, textes et tirage déterministe des 3 quêtes du jour.
	Réservé au serveur : le client reçoit seulement le texte de la quête en cours.

	Familles de quêtes (3 familles différentes tirées chaque jour UTC) :
	- serve : servir des clients ;
	- earn : encaisser des euros ;
	- upgrade : acheter des améliorations ;
	- review : donner un avis à une autre pizzeria ;
	- cook : réussir des cuissons au four (pizza sortie du four) ;
	- rush : servir des clients pendant un événement (Rush du Midi ou Heure VIP) ;
	- fast : réussir des services éclair (client servi à la main avec ≥ 70 % de patience) ;
	- rating : atteindre une note globale en étoiles (cible en dixièmes : 40 = ★ 4,0).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local Quests = {}

export type QuestKind = "serve" | "earn" | "upgrade" | "review" | "cook" | "rush" | "fast" | "rating"

export type QuestDef = {
	id: string,
	kind: QuestKind,
	target: number, -- objectif à atteindre (dixièmes d'étoile pour « rating »)
	reward: number, -- récompense en euros
}

-- Toutes les quêtes possibles. Chaque jour UTC, 3 quêtes de familles différentes sont tirées.
Quests.QUESTS = {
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
	{ id = "cook_8", kind = "cook", target = 8, reward = 120 },
	{ id = "cook_20", kind = "cook", target = 20, reward = 260 },
	{ id = "cook_40", kind = "cook", target = 40, reward = 420 },
	{ id = "rush_3", kind = "rush", target = 3, reward = 180 },
	{ id = "rush_8", kind = "rush", target = 8, reward = 360 },
	{ id = "fast_3", kind = "fast", target = 3, reward = 140 },
	{ id = "fast_6", kind = "fast", target = 6, reward = 240 },
	{ id = "rating_40", kind = "rating", target = 40, reward = 220 },
	{ id = "rating_45", kind = "rating", target = 45, reward = 380 },
} :: { QuestDef }

local questById: { [string]: QuestDef } = {}
local questsByKind: { [QuestKind]: { QuestDef } } = {
	serve = {},
	earn = {},
	upgrade = {},
	review = {},
	cook = {},
	rush = {},
	fast = {},
	rating = {},
}
for _, quest in Quests.QUESTS do
	questById[quest.id] = quest
	table.insert(questsByKind[quest.kind], quest)
end

local QUEST_KINDS: { QuestKind } = { "serve", "earn", "upgrade", "review", "cook", "rush", "fast", "rating" }

-- Renvoie la définition d'une quête par son identifiant, ou nil si inconnue.
function Quests.getQuest(id: string): QuestDef?
	return questById[id]
end

-- Note en étoiles lisible à partir d'une cible en dixièmes (40 -> "4,0").
function Quests.formatRatingTarget(tenths: number): string
	local rounded = math.max(0, math.floor(tenths + 0.5))
	return string.format("%d,%d", math.floor(rounded / 10), rounded % 10)
end

-- Texte affiché d'une quête ("Servir 10 pizzas", "Encaisser 500 €"…).
function Quests.getQuestText(quest: QuestDef): string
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
	elseif quest.kind == "cook" then
		return string.format("Réussir %d cuissons", quest.target)
	elseif quest.kind == "rush" then
		return string.format(
			"Servir %d %s pendant un événement",
			quest.target,
			if quest.target > 1 then "clients" else "client"
		)
	elseif quest.kind == "fast" then
		return string.format("Réussir %d %s éclair", quest.target, if quest.target > 1 then "services" else "service")
	elseif quest.kind == "rating" then
		return string.format("Atteindre ★ %s", Quests.formatRatingTarget(quest.target))
	end
	return string.format("Donner %d avis", quest.target)
end

-- Générateur pseudo-aléatoire simple et déterministe (même jour = mêmes quêtes).
local DAY_HASH_MULTIPLIER = 104_729
local DAY_HASH_OFFSET = 12_345
local DAY_HASH_MODULUS = 2_147_483_646
local RNG_MULTIPLIER = 16_807
local RNG_MODULUS = 2_147_483_647

local function makeDayRng(utcDay: number)
	local state = ((math.abs(math.floor(utcDay)) * DAY_HASH_MULTIPLIER + DAY_HASH_OFFSET) % DAY_HASH_MODULUS) + 1
	return function(count: number): number
		state = (state * RNG_MULTIPLIER) % RNG_MODULUS
		return (state % count) + 1
	end
end

-- Renvoie les 3 quêtes du jour UTC demandé (mêmes quêtes pour tous les joueurs du serveur).
function Quests.getDailyQuests(utcDay: number): { QuestDef }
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

return Quests
