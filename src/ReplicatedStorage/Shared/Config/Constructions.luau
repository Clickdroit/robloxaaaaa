--!strict
--[[
	Config.Constructions
	Catalogue central des éléments constructibles de la pizzeria (refonte tycoon).
	Module pur (aucune API Roblox) : partagé serveur + client et testable hors Studio avec Lune.

	Chaque construction s'achète une seule fois (identifiant -> true dans la sauvegarde v7).
	Le catalogue fixe le prix, les prérequis, la zone et le niveau de Prestige minimal.
	Les recettes payantes et les employés gardent leur propre source unique
	(Config.Recipes et Config.Employees) : le catalogue ne les duplique pas.
]]

export type ConstructionKind = "structure" | "equipment" | "furniture" | "decor" | "extension"

export type ConstructionDef = {
	id: string,
	name: string,
	description: string,
	kind: ConstructionKind,
	price: number, -- en euros ; 0 = construction offerte (débloquée par un contrat de lancement)
	prerequisites: { string }, -- identifiants à posséder avant de construire (toujours listés avant)
	zone: string, -- zone de la parcelle où l'élément est construit
	minPrestige: number, -- nombre de Rebirths minimum (0 = disponible sans Prestige)
	unlocksZone: string?, -- zone ouverte par cette extension
	unlocksRecipe: string?, -- recette débloquée par cette construction
}

local BASE_ZONE = "base"

local Constructions = {}

Constructions.BASE_ZONE = BASE_ZONE

-- Zones de la parcelle : la zone de base existe dès le départ, les autres sont des extensions.
Constructions.ZONES = { "base", "terrace", "storage", "proKitchen", "diningRoom" } :: { string }

-- Ordre d'affichage et ordre de construction conseillé : chaque prérequis est placé avant
-- l'élément qui le demande (vérifié par les tests du catalogue).
Constructions.LIST = {
	{
		id = "foundation",
		name = "Fondation",
		description = "Coule la dalle de la pizzeria : premier pas du chantier.",
		kind = "structure",
		price = 0,
		prerequisites = {},
		zone = "base",
		minPrestige = 0,
	},
	{
		id = "walls",
		name = "Murs",
		description = "Monte les murs de la salle.",
		kind = "structure",
		price = 25,
		prerequisites = { "foundation" },
		zone = "base",
		minPrestige = 0,
	},
	{
		id = "windows",
		name = "Fenêtres",
		description = "Ouvre la salle sur la rue.",
		kind = "structure",
		price = 20,
		prerequisites = { "walls" },
		zone = "base",
		minPrestige = 0,
	},
	{
		id = "door",
		name = "Porte",
		description = "Perce l'entrée des clients.",
		kind = "structure",
		price = 20,
		prerequisites = { "walls" },
		zone = "base",
		minPrestige = 0,
	},
	{
		id = "roof",
		name = "Toiture",
		description = "Couvre la salle et protège la cuisine.",
		kind = "structure",
		price = 35,
		prerequisites = { "walls" },
		zone = "base",
		minPrestige = 0,
	},
	{
		id = "oven",
		name = "Four à pizza",
		description = "Installe le four napolitain et débloque la Margherita.",
		kind = "equipment",
		price = 40,
		prerequisites = { "foundation", "walls" },
		zone = "base",
		minPrestige = 0,
		unlocksRecipe = "Margherita",
	},
	{
		id = "counter",
		name = "Comptoir",
		description = "Installe le comptoir de service en libre-service.",
		kind = "equipment",
		price = 25,
		prerequisites = { "foundation", "walls" },
		zone = "base",
		minPrestige = 0,
	},
	{
		id = "display",
		name = "Présentoir",
		description = "Garde les pizzas prêtes à être servies.",
		kind = "equipment",
		price = 20,
		prerequisites = { "counter" },
		zone = "base",
		minPrestige = 0,
	},
	{
		id = "tables",
		name = "Tables et chaises",
		description = "Installe les tables de la terrasse.",
		kind = "furniture",
		price = 30,
		prerequisites = { "foundation", "roof" },
		zone = "base",
		minPrestige = 0,
	},
	{
		id = "lighting",
		name = "Éclairage",
		description = "Éclaire la salle et la terrasse.",
		kind = "decor",
		price = 30,
		prerequisites = { "roof" },
		zone = "base",
		minPrestige = 0,
	},
	{
		id = "decor",
		name = "Décoration",
		description = "Guirlandes, plantes et ambiance italienne.",
		kind = "decor",
		price = 40,
		prerequisites = { "lighting" },
		zone = "base",
		minPrestige = 0,
	},
	{
		id = "terrace",
		name = "Terrasse",
		description = "Ouvre la terrasse repas et ses tables.",
		kind = "extension",
		price = 450,
		prerequisites = { "foundation", "roof", "tables" },
		zone = "terrace",
		minPrestige = 0,
		unlocksZone = "terrace",
	},
	{
		id = "storage",
		name = "Stockage",
		description = "Ouvre un local de stockage pour la réserve.",
		kind = "extension",
		price = 900,
		prerequisites = { "foundation", "walls" },
		zone = "storage",
		minPrestige = 1,
		unlocksZone = "storage",
	},
	{
		id = "proKitchen",
		name = "Cuisine professionnelle",
		description = "Ouvre une cuisine professionnelle pour aller plus vite.",
		kind = "extension",
		price = 2_000,
		prerequisites = { "roof", "oven", "counter", "display" },
		zone = "proKitchen",
		minPrestige = 1,
		unlocksZone = "proKitchen",
	},
	{
		id = "diningRoom",
		name = "Salle supplémentaire",
		description = "Ouvre une seconde salle pour accueillir plus de clients.",
		kind = "extension",
		price = 3_500,
		prerequisites = { "roof", "tables", "lighting", "terrace" },
		zone = "diningRoom",
		minPrestige = 2,
		unlocksZone = "diningRoom",
	},
} :: { ConstructionDef }

-- Constructions déjà présentes sur une parcelle de l'ancienne version (v1 à v6).
-- Sert uniquement à reconstituer les fiches anciennes lors de la migration v7.
Constructions.LEGACY_V1_OWNED = {
	"foundation",
	"walls",
	"windows",
	"door",
	"roof",
	"oven",
	"counter",
	"display",
	"tables",
	"lighting",
	"decor",
	"terrace",
} :: { string }

local byId: { [string]: ConstructionDef } = {}
local knownIds: { [string]: boolean } = {}
for _, def in Constructions.LIST do
	byId[def.id] = def
	knownIds[def.id] = true
end

Constructions.ById = byId
Constructions.ids = knownIds

-- Renvoie la définition d'une construction, ou nil si l'identifiant est inconnu.
function Constructions.get(id: string): ConstructionDef?
	return byId[id]
end

-- Prix d'une construction (nil si l'identifiant est inconnu).
function Constructions.getPrice(id: string): number?
	local def = byId[id]
	return if def then def.price else nil
end

-- Vrai si tous les prérequis de la construction sont possédés.
function Constructions.prerequisitesMet(id: string, owned: { [string]: boolean }): boolean
	local def = byId[id]
	if not def then
		return false
	end
	for _, prerequisite in def.prerequisites do
		if owned[prerequisite] ~= true then
			return false
		end
	end
	return true
end

-- Table neuve de possession : toutes les constructions du catalogue à false.
function Constructions.createOwned(): { [string]: boolean }
	local owned: { [string]: boolean } = {}
	for _, def in Constructions.LIST do
		owned[def.id] = false
	end
	return owned
end

-- Table neuve des zones : seule la zone de base est ouverte.
function Constructions.createZones(): { [string]: boolean }
	local zones: { [string]: boolean } = {}
	for _, zoneId in Constructions.ZONES do
		zones[zoneId] = zoneId == BASE_ZONE
	end
	return zones
end

return Constructions
