--!strict
--[[
	ConstructionBuilder (module serveur, interface)
	Registre des constructeurs d'éléments de la pizzeria (refonte tycoon).

	Chaque élément du catalogue Config.Constructions devra avoir un constructeur enregistré
	(étapes suivantes de la refonte) : le registre refuse un identifiant inconnu ou un doublon
	et expose la liste des éléments encore sans constructeur. Il ne crée aucune instance :
	les fonctions de construction reçoivent le contexte de la parcelle et renvoient leurs
	instances et leurs repères. Module pur (aucune API Roblox), testable hors Studio avec Lune.
]]

-- Contexte transmis à un constructeur.
export type BuildContext = {
	plot: any, -- Model de la parcelle
	center: any, -- Vector3 : centre de la parcelle
	plotName: string, -- nom de la parcelle (ex. "Plot1")
	ownerName: string, -- nom affiché du propriétaire
}

-- Résultat d'un constructeur : instance principale (optionnelle) et repères nommés
-- (ex. "OvenAnchor", "CounterServiceSpot") réutilisés par les services.
export type BuildResult = {
	instance: any?,
	anchors: { [string]: any }?,
}

export type Builder = (context: BuildContext) -> BuildResult

-- Registre isolé (le serveur en utilise un seul via les fonctions partagées ci-dessous).
export type Registry = {
	knownIds: { [string]: boolean },
	builders: { [string]: Builder },
}

local ConstructionBuilder = {}

-- Crée un registre isolé à partir des identifiants connus du catalogue.
function ConstructionBuilder.new(knownIds: { [string]: boolean }): Registry
	local copy: { [string]: boolean } = {}
	for id, known in knownIds do
		if known == true then
			copy[id] = true
		end
	end
	return { knownIds = copy, builders = {} }
end

-- Enregistre un constructeur dans un registre. Erreur si l'identifiant est inconnu du
-- catalogue ou si un constructeur existe déjà pour cet identifiant.
function ConstructionBuilder.registerIn(registry: Registry, id: string, builder: Builder)
	if registry.knownIds[id] ~= true then
		error(string.format("ConstructionBuilder : identifiant inconnu du catalogue (%s)", tostring(id)), 2)
	end
	if registry.builders[id] ~= nil then
		error(string.format("ConstructionBuilder : constructeur déjà enregistré pour %s", tostring(id)), 2)
	end
	registry.builders[id] = builder
end

-- Construit un élément via son constructeur enregistré.
-- Renvoie (résultat, nil) en cas de succès, ou (nil, raison) avec raison = "unknown_id"
-- (identifiant absent du catalogue) ou "missing_builder" (constructeur pas encore écrit).
function ConstructionBuilder.buildIn(registry: Registry, id: string, context: BuildContext): (BuildResult?, string?)
	if registry.knownIds[id] ~= true then
		return nil, "unknown_id"
	end
	local builder = registry.builders[id]
	if builder == nil then
		return nil, "missing_builder"
	end
	return builder(context), nil
end

-- Vrai si un constructeur est enregistré pour cet identifiant connu.
function ConstructionBuilder.hasBuilderIn(registry: Registry, id: string): boolean
	return registry.knownIds[id] == true and registry.builders[id] ~= nil
end

-- Identifiants du catalogue qui n'ont pas encore de constructeur (ordre alphabétique).
function ConstructionBuilder.getMissingIn(registry: Registry): { string }
	local missing: { string } = {}
	for id in registry.knownIds do
		if registry.builders[id] == nil then
			table.insert(missing, id)
		end
	end
	table.sort(missing)
	return missing
end

------------------------------------------------------------------------------
-- Registre partagé du serveur
------------------------------------------------------------------------------

local shared = ConstructionBuilder.new({})
local configured = false

-- Configure le registre partagé avec les identifiants du catalogue (appelé par PlotBuilder).
-- Repart d'un registre vide : à n'appeler qu'une fois au démarrage.
function ConstructionBuilder.configure(knownIds: { [string]: boolean })
	shared = ConstructionBuilder.new(knownIds)
	configured = true
end

function ConstructionBuilder.isConfigured(): boolean
	return configured
end

-- Enregistre un constructeur dans le registre partagé.
function ConstructionBuilder.register(id: string, builder: Builder)
	assert(configured, "ConstructionBuilder.configure doit être appelé avant register")
	ConstructionBuilder.registerIn(shared, id, builder)
end

-- Construit un élément dans le registre partagé : (résultat, nil) ou (nil, raison).
function ConstructionBuilder.build(id: string, context: BuildContext): (BuildResult?, string?)
	return ConstructionBuilder.buildIn(shared, id, context)
end

function ConstructionBuilder.hasBuilder(id: string): boolean
	return ConstructionBuilder.hasBuilderIn(shared, id)
end

-- Identifiants du catalogue encore sans constructeur dans le registre partagé.
function ConstructionBuilder.getMissing(): { string }
	return ConstructionBuilder.getMissingIn(shared)
end

return ConstructionBuilder
