--!strict
--[[
	ServerConfig.Quests
	Quêtes journalières : liste complète, textes et tirage déterministe des 3 quêtes du jour.
	Réservé au serveur : le client reçoit seulement le texte de la quête en cours.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local Quests = {}

export type QuestKind = "serve" | "earn" | "upgrade" | "review"

export type QuestDef = {
	id: string,
	kind: QuestKind,
	target: number, -- objectif à atteindre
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
} :: { QuestDef }

local questById: { [string]: QuestDef } = {}
local questsByKind: { [QuestKind]: { QuestDef } } = {
	serve = {},
	earn = {},
	upgrade = {},
	review = {},
}
for _, quest in Quests.QUESTS do
	questById[quest.id] = quest
	table.insert(questsByKind[quest.kind], quest)
end

local QUEST_KINDS: { QuestKind } = { "serve", "earn", "upgrade", "review" }

-- Renvoie la définition d'une quête par son identifiant, ou nil si inconnue.
function Quests.getQuest(id: string): QuestDef?
	return questById[id]
end

-- Texte affiché d'une quête ("Servir 10 pizzas", "Encaisser 500 €"...).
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
