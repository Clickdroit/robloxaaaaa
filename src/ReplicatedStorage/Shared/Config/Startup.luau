--!strict
--[[
	Config.Startup
	Contrats de lancement (historique, conservé pour la compatibilité des sauvegardes v7) :
	le nouveau démarrage utilise les emplacements de construction (Config.ConstructionSlots).
	Module pur (aucune API Roblox) : partagé serveur + client et testable hors Studio avec Lune.

	Les contrats se valident dans l'ordre de Startup.LIST :
	- kind = "spots" : le joueur touche des repères physiques (gravats, piquets) ;
	- kind = "build" ou "hire" : les conditions `requires` doivent être remplies.
		La validation verse `reward` une fois les conditions `requires` remplies.
	`unlocksConstruction` et `unlocksEmployee` désignent ce que le contrat rend disponible
gratuitement PENDANT qu'il est actif (respectivement le bouton d'une construction offerte
	et le recrutement d'un employé offert) : la construction ou l'employé peut donc être
	obtenu avant la validation du contrat.
	Un ancien joueur migré (v1 à v6) a déjà tous les contrats validés (startup.legacy = true).
]]

export type StartupContractKind = "spots" | "build" | "hire"

export type StartupRequirementKind = "construction" | "recipe" | "employee"

export type StartupRequirement = {
	kind: StartupRequirementKind,
	id: string,
	level: number?, -- niveau minimal pour un employé (nil pour une construction ou une recette)
}

export type StartupContract = {
	id: string,
	title: string,
	description: string,
	kind: StartupContractKind,
	spotsKind: string?, -- "rubble" ou "stake" (kind = "spots")
	spotsCount: number?, -- nombre de repères à toucher (kind = "spots")
	requires: { StartupRequirement }, -- conditions à remplir (kind = "build" ou "hire")
	reward: number, -- montant versé à la validation (sans symbole monétaire)
	unlocksConstruction: string?, -- construction dont le bouton est ouvert gratuitement pendant ce contrat
	unlocksEmployee: string?, -- employé recrutable gratuitement pendant ce contrat
}

export type StartupState = {
	completed: { [string]: boolean }, -- contrats validés (identifiant -> true)
	legacy: boolean, -- true = ancien joueur (v1 à v6) : contrats déjà considérés comme validés
	spots: { [string]: { [number]: boolean } }, -- contrat "spots" en cours : index du repère touché -> true
	slots: boolean?, -- true = sauvegarde du démarrage par emplacements (refonte holographique)
}

local Startup = {}

-- Types de repères physiques des contrats « spots ».
Startup.SPOT_KINDS = { "rubble", "stake" } :: { string }

-- Contrats de lancement, dans l'ordre de validation.
-- Chaîne économique validée par les tests : chaque contrat rapporte assez pour financer
-- les constructions qu'il demande (fondation 0, murs 25, four 40, comptoir 25,
-- présentoir 20, Chef offert) et laisse 50 au joueur à la fin.
Startup.LIST = {
	{
		id = "clear_lot",
		title = "Déblayer le terrain",
		description = "Touche les gravats pour nettoyer la parcelle.",
		kind = "spots",
		spotsKind = "rubble",
		spotsCount = 4,
		requires = {},
		reward = 30,
	},
	{
		id = "trace_slab",
		title = "Tracer la dalle",
		description = "Touche les piquets pour délimiter la pizzeria.",
		kind = "spots",
		spotsKind = "stake",
		spotsCount = 3,
		requires = {},
		reward = 30,
	},
	{
		id = "first_stone",
		title = "Poser la première pierre",
		description = "Construis la fondation de ta pizzeria.",
		kind = "build",
		requires = { { kind = "construction", id = "foundation" } },
		reward = 20,
		unlocksConstruction = "foundation",
	},
	{
		id = "raise_walls",
		title = "Élever les murs",
		description = "Construis les murs de la pizzeria.",
		kind = "build",
		requires = { { kind = "construction", id = "walls" } },
		reward = 30,
	},
	{
		id = "kitchen",
		title = "Installer la cuisine",
		description = "Installe le four à pizza puis le comptoir.",
		kind = "build",
		requires = {
			{ kind = "construction", id = "oven" },
			{ kind = "construction", id = "counter" },
		},
		reward = 30,
	},
	{
		id = "open_service",
		title = "Ouvrir le service",
		description = "Installe le présentoir et recrute ton premier Chef (offert).",
		kind = "hire",
		requires = {
			{ kind = "construction", id = "display" },
			{ kind = "employee", id = "chef", level = 1 },
		},
		reward = 20,
		unlocksEmployee = "chef",
	},
} :: { StartupContract }

local byId: { [string]: StartupContract } = {}
local knownIds: { [string]: boolean } = {}
for _, contract in Startup.LIST do
	byId[contract.id] = contract
	knownIds[contract.id] = true
end

Startup.ById = byId
Startup.ids = knownIds

-- Renvoie un contrat par son identifiant, ou nil s'il est inconnu.
function Startup.get(id: string): StartupContract?
	return byId[id]
end

-- État de départ d'un nouveau joueur : aucun contrat validé, aucun repère touché, pas un ancien
-- joueur, et marqueur des emplacements de construction (pour ne jamais être confondu avec
-- une ancienne fiche lors du chargement).
function Startup.createState(): StartupState
	return { completed = {}, legacy = false, spots = {}, slots = true }
end

-- Table avec tous les contrats validés (ancien joueur migré).
function Startup.createCompleted(): { [string]: boolean }
	local completed: { [string]: boolean } = {}
	for _, contract in Startup.LIST do
		completed[contract.id] = true
	end
	return completed
end

-- Nombre de contrats validés au début de la liste (étape courante = ce nombre + 1).
function Startup.getStep(completed: { [string]: boolean }): number
	local step = 0
	for _, contract in Startup.LIST do
		if completed[contract.id] ~= true then
			break
		end
		step += 1
	end
	return step
end

-- Contrat en cours (premier contrat non validé), ou nil si tout est terminé.
function Startup.getActive(completed: { [string]: boolean }): StartupContract?
	return Startup.LIST[Startup.getStep(completed) + 1]
end

-- Vrai si tous les contrats sont validés.
function Startup.isCompleted(completed: { [string]: boolean }): boolean
	return Startup.getStep(completed) >= #Startup.LIST
end

return Startup
