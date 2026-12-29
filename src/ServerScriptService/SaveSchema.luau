--!strict
--[[
	SaveSchema (module serveur, pur Luau : aucune API Roblox)
	Schéma de sauvegarde v7, nettoyage des fiches et migration des anciennes versions (v1 à v6).

	Une fiche v7 est rangée dans l'enregistrement DataStore "Player_<UserId>" sous la forme :
	{
		data = { version = 7, money, upgrades, employees, recipes, receipts, daily, quests,
			stats, reviews, prestige }, -- champs compatibles avec l'ancien format v6
		v7 = { schema = 1, constructions, zones, startup }, -- champs propres à la refonte
		lock = { owner, at },
	}

	Pourquoi deux blocs ? L'ancien code (v6) ne connaît que record.data : il remplace
	record.data par une fiche v6 nettoyée (version 6, sans constructions/zones/startup) mais
	conserve les autres clés de premier niveau de l'enregistrement. En rangeant les champs v7
	dans record.v7, une ancienne version du jeu ne peut donc pas les effacer : au retour sur un
	serveur v7, les champs v6 écrits entre-temps (argent, améliorations…) sont repris et
	record.v7 est toujours là. Toute fiche d'un schéma plus récent (data.version > 7 ou
	v7.schema > 1) est refusée (fence) plutôt que rétrogradée.

	Sécurité des sauvegardes :
	- sauvegarde de secours "Player_<UserId>_v6_backup" créée avant la première migration,
	  jamais écrasée et vérifiée par empreinte (checksum) ;
	- toute fiche existante sans bloc v7 valide est traitée comme ancienne, même illisible
	  (la copie de secours conserve la fiche brute) ;
	- les anciennes constructions sont reconstituées depuis les niveaux (parcelle v1 complète) ;
	- une fiche neuve démarre à 0, sans construction, sans recette, dans la zone de base ;
	- une fiche v7 non legacy qui contient déjà une ancienne partie (construction possédée,
	  amélioration au-dessus du niveau 1, employé recruté, recette payante débloquée ou
	  chiffre d'affaires ; ou argent seul pour une fiche antérieure à la PR #2) est réparée :
	  marquée legacy, contrats validés sans récompense, constructions historiques garanties.
]]

local SaveSchema = {}

SaveSchema.DATA_VERSION = 7
SaveSchema.RECORD_SCHEMA = 1
SaveSchema.BACKUP_SCHEMA = 1
SaveSchema.MAX_RECEIPTS = 100
SaveSchema.MAX_PURCHASE_ID_LENGTH = 64
local MAX_REVIEW_ID_LENGTH = 20
local MAX_QUEST_DAY = 1_000_000_000

------------------------------------------------------------------------------
-- Types
------------------------------------------------------------------------------

export type Upgrades = {
	oven: number, -- niveau du four (entier >= 1)
	counter: number, -- niveau du comptoir (entier >= 1)
	display: number, -- niveau du présentoir (entier >= 1)
	ovenSpeed: number,
	terrace: number,
	tips: number,
}

export type Employees = {
	chef: number,
	serveur: number,
}

-- PurchaseId déjà traités -> heure du traitement (pour ne jamais accorder deux fois un achat).
export type Receipts = { [string]: number }

-- Récompense quotidienne : dernier jour réclamé et horodatage UTC (os.time) du jour de la réclamation.
export type DailyData = {
	lastClaimAt: number, -- 0 = jamais réclamée
	day: number, -- dernier jour réclamé (1 à 7), 0 = aucun
}

-- Quêtes du jour : jour UTC des quêtes et progression / réclamations par identifiant de quête.
export type QuestData = {
	day: number, -- jour UTC (math.floor(os.time() / 86400)), 0 = jamais initialisé
	progress: { [string]: number },
	claimed: { [string]: boolean },
}

-- Statistiques de la pizzeria pour le classement du serveur.
export type Stats = {
	revenue: number, -- chiffre d'affaires total (entier >= 0)
	ratingSum: number, -- somme des étoiles reçues
	ratingCount: number, -- nombre d'avis reçus
}

-- Avis récents laissés par le joueur : "UserId" de la pizzeria -> horodatage UTC du dernier avis.
export type ReviewHistory = { [string]: number }

-- Prestige du joueur : conservé à chaque Rebirth (jamais réinitialisé par le prestige).
export type PrestigeData = {
	rebirths: number, -- nombre de Rebirths (0 à Config.Prestige.MAX_REBIRTHS)
	stars: number, -- Jetons Étoile disponibles (non dépensés)
	perks: { [string]: number }, -- niveau de chaque perk permanent (id -> niveau)
}

-- Champs v6 conservés à l'identique dans record.data (version = 7 sur une fiche migrée).
export type BaseData = {
	version: number,
	money: number,
	upgrades: Upgrades,
	employees: Employees,
	recipes: { [string]: boolean },
	receipts: Receipts,
	daily: DailyData,
	quests: QuestData,
	stats: Stats,
	reviews: ReviewHistory,
	prestige: PrestigeData,
}

export type ConstructionsMap = { [string]: boolean }
export type ZonesMap = { [string]: boolean }

export type SpotProgress = { [number]: boolean }
export type StartupSpots = { [string]: SpotProgress }

export type StartupData = {
	completed: { [string]: boolean }, -- contrats de lancement validés (historique)
	legacy: boolean, -- true = ancien joueur (v1 à v6) : contrats déjà validés
	spots: StartupSpots, -- contrat "spots" en cours : index du repère touché -> true (vide sinon)
	slots: boolean?, -- true = démarrage par emplacements : achats possédés sans contrat validé
}

-- Bloc record.v7 : champs propres à la refonte, conservés par une ancienne version du jeu.
export type V7Data = {
	schema: number,
	constructions: ConstructionsMap,
	zones: ZonesMap,
	startup: StartupData,
}

-- Fiche complète utilisée par les services du jeu (champs v6 + champs de la refonte).
export type PlayerData = {
	version: number,
	money: number,
	upgrades: Upgrades,
	employees: Employees,
	recipes: { [string]: boolean },
	receipts: Receipts,
	daily: DailyData,
	quests: QuestData,
	stats: Stats,
	reviews: ReviewHistory,
	prestige: PrestigeData,
	constructions: ConstructionsMap,
	zones: ZonesMap,
	startup: StartupData,
}

-- Ce que le serveur de jeu fournit pour sauvegarder (version et reçus sont gérés par PlayerStore).
export type SaveData = {
	money: number,
	upgrades: Upgrades,
	employees: Employees,
	recipes: { [string]: boolean },
	daily: DailyData,
	quests: QuestData,
	stats: Stats,
	reviews: ReviewHistory,
	prestige: PrestigeData,
	constructions: ConstructionsMap,
	zones: ZonesMap,
	startup: StartupData,
}

-- Copie de secours d'une fiche ancienne (clé "Player_<UserId>_v6_backup"), jamais écrasée.
export type BackupRecord = {
	backupSchema: number,
	createdAt: number,
	sourceVersion: number, -- version de l'ancienne fiche (1 à 6, 0 si absente)
	data: any, -- copie brute de record.data de l'ancienne fiche (tous les champs, même inconnus)
	checksum: string,
}

export type BackupAction = "create" | "keep" | "corrupt"

-- Limites et identifiants connus, lus une fois dans Config et ServerConfig.
export type Deps = {
	maxMoney: number,
	maxOvenLevel: number,
	counterMaxLevel: number,
	displayMaxLevel: number,
	ovenSpeedMaxLevel: number,
	terraceMaxLevel: number,
	tipsMaxLevel: number,
	chefMaxLevel: number,
	serveurMaxLevel: number,
	recipeIds: { string },
	defaultRecipeIds: { [string]: boolean }, -- recettes à 0 (débloquées d'office pour les anciennes fiches)
	dailyRewardCount: number,
	maxRebirths: number,
	prestigeMaxStars: number,
	prestigePerkIds: { string },
	prestigePerkMaxLevels: { [string]: number },
	maxRatings: number,
	reviewCooldownSeconds: number,
	reviewMaxHistory: number,
	questIds: { string },
	questTargets: { [string]: number },
	maxQuestDay: number,
	constructionIds: { string },
	legacyConstructions: { string },
	constructionZoneUnlocks: { [string]: string },
	zoneIds: { string },
	baseZone: string,
	startupContractIds: { string },
	startupSpotCounts: { [string]: number }, -- contrat "spots" -> nombre de repères à toucher
}

------------------------------------------------------------------------------
-- Petites fonctions
------------------------------------------------------------------------------

-- Vrai pour un nombre fini (écarte NaN, +infini et -infini).
local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- Lit un entier borné ; sinon renvoie le défaut.
local function sanitizeLevel(raw: any, default: number, min: number, max: number): number
	if isFiniteNumber(raw) and raw >= min then
		return math.min(math.floor(raw), max)
	end
	return default
end

local function copyNumberMap(source: any): { [string]: number }
	local copy: { [string]: number } = {}
	if type(source) == "table" then
		for key, value in source do
			if type(key) == "string" and isFiniteNumber(value) then
				copy[key :: string] = value
			end
		end
	end
	return copy
end

local function copyBooleanMap(source: any, ids: { string }): { [string]: boolean }
	local copy: { [string]: boolean } = {}
	local isTable = type(source) == "table"
	for _, id in ids do
		copy[id] = isTable and source[id] == true
	end
	return copy
end

------------------------------------------------------------------------------
-- Lecture des limites (Config + ServerConfig)
------------------------------------------------------------------------------

-- Construit les limites et identifiants connus à partir de Config et ServerConfig.
function SaveSchema.buildDeps(config: any, serverConfig: any): Deps
	local constructionIds: { string } = {}
	local constructionZoneUnlocks: { [string]: string } = {}
	for _, def in config.Constructions.LIST do
		table.insert(constructionIds, def.id)
		if def.unlocksZone ~= nil then
			constructionZoneUnlocks[def.id] = def.unlocksZone
		end
	end

	local startupContractIds: { string } = {}
	local startupSpotCounts: { [string]: number } = {}
	for _, contract in config.Startup.LIST do
		table.insert(startupContractIds, contract.id)
		if contract.kind == "spots" and contract.spotsCount ~= nil then
			startupSpotCounts[contract.id] = contract.spotsCount
		end
	end

	local defaultRecipeIds: { [string]: boolean } = {}
	for _, id in config.RECIPE_IDS do
		defaultRecipeIds[id] = config.Recipes[id].unlockCost <= 0
	end

	local questIds: { string } = {}
	local questTargets: { [string]: number } = {}
	for _, quest in serverConfig.QUESTS do
		table.insert(questIds, quest.id)
		questTargets[quest.id] = quest.target
	end

	local prestigePerkMaxLevels: { [string]: number } = {}
	for _, perkId in config.PRESTIGE_PERK_IDS do
		local def = config.getPrestigePerk(perkId)
		prestigePerkMaxLevels[perkId] = if def ~= nil then def.maxLevel else 0
	end

	return {
		maxMoney = config.MAX_MONEY,
		maxOvenLevel = config.MAX_OVEN_LEVEL,
		counterMaxLevel = config.COUNTER_MAX_LEVEL,
		displayMaxLevel = config.DISPLAY_MAX_LEVEL,
		ovenSpeedMaxLevel = config.Upgrades.ovenSpeed.maxLevel,
		terraceMaxLevel = config.Upgrades.terrace.maxLevel,
		tipsMaxLevel = config.Upgrades.tips.maxLevel,
		chefMaxLevel = config.Employees.chef.maxLevel,
		serveurMaxLevel = config.Employees.serveur.maxLevel,
		recipeIds = config.RECIPE_IDS,
		defaultRecipeIds = defaultRecipeIds,
		dailyRewardCount = #config.DAILY_REWARDS,
		maxRebirths = config.Prestige.MAX_REBIRTHS,
		prestigeMaxStars = serverConfig.PRESTIGE_MAX_STARS,
		prestigePerkIds = config.PRESTIGE_PERK_IDS,
		prestigePerkMaxLevels = prestigePerkMaxLevels,
		maxRatings = config.Reviews.maxRatings,
		reviewCooldownSeconds = config.Reviews.cooldownSeconds,
		reviewMaxHistory = serverConfig.REVIEW_MAX_HISTORY,
		questIds = questIds,
		questTargets = questTargets,
		maxQuestDay = MAX_QUEST_DAY,
		constructionIds = constructionIds,
		legacyConstructions = config.Constructions.LEGACY_V1_OWNED,
		constructionZoneUnlocks = constructionZoneUnlocks,
		zoneIds = config.Constructions.ZONES,
		baseZone = config.Constructions.BASE_ZONE,
		startupContractIds = startupContractIds,
		startupSpotCounts = startupSpotCounts,
	}
end

------------------------------------------------------------------------------
-- Nettoyage des champs v6 (argent, améliorations, employés, recettes, rétention…)
------------------------------------------------------------------------------

-- Garde seulement les MAX_RECEIPTS reçus les plus récents.
function SaveSchema.trimReceipts(receipts: Receipts)
	local count = 0
	for _ in receipts do
		count += 1
	end
	while count > SaveSchema.MAX_RECEIPTS do
		local oldestId: string? = nil
		local oldestAt = math.huge
		for purchaseId, timestamp in receipts do
			if timestamp < oldestAt then
				oldestAt = timestamp
				oldestId = purchaseId
			end
		end
		if oldestId == nil then
			break
		end
		receipts[oldestId :: string] = nil
		count -= 1
	end
end

-- Vérifie les reçus chargés : uniquement des PurchaseId (texte court) -> horodatage valide.
local function sanitizeReceipts(raw: any): Receipts
	local receipts: Receipts = {}
	if type(raw) ~= "table" then
		return receipts
	end
	for purchaseId, timestamp in raw do
		if
			type(purchaseId) == "string"
			and #purchaseId > 0
			and #purchaseId <= SaveSchema.MAX_PURCHASE_ID_LENGTH
			and isFiniteNumber(timestamp)
			and timestamp >= 0
		then
			receipts[purchaseId :: string] = timestamp
		end
	end
	SaveSchema.trimReceipts(receipts)
	return receipts
end

-- Garde les avis encore utiles (moins de Reviews.cooldownSeconds) : au-delà, le joueur peut noter à nouveau.
local function sanitizeReviews(raw: any, deps: Deps, now: number): ReviewHistory
	local reviews: ReviewHistory = {}
	if type(raw) ~= "table" then
		return reviews
	end
	local kept: { { key: string, at: number } } = {}
	for key, timestamp in raw do
		if
			type(key) == "string"
			and #key > 0
			and #key <= MAX_REVIEW_ID_LENGTH
			and string.match(key, "^%d+$") ~= nil
			and isFiniteNumber(timestamp)
			and timestamp >= 0
		then
			local at = math.floor(timestamp)
			-- On ignore un horodatage dans le futur (il bloquerait les avis trop longtemps).
			if at <= now + 60 and now - at < deps.reviewCooldownSeconds then
				table.insert(kept, { key = key :: string, at = at })
			end
		end
	end
	table.sort(kept, function(a: { key: string, at: number }, b: { key: string, at: number })
		return a.at > b.at
	end)
	for index = 1, math.min(#kept, deps.reviewMaxHistory) do
		reviews[kept[index].key] = kept[index].at
	end
	return reviews
end

-- Nettoie les champs du format v6 (mêmes règles que l'ancien PlayerStore, limites via Deps).
-- recipesDefault : recettes considérées comme débloquées avant lecture de raw.recipes.
local function sanitizeBase(raw: any, deps: Deps, now: number, recipesDefault: { [string]: boolean }): BaseData
	local money = 0
	local oven = 1
	local counter = 1
	local display = 1
	local ovenSpeed = 1
	local terrace = 1
	local tips = 1
	local chef = 0
	local serveur = 0
	local recipes: { [string]: boolean } = {}
	for _, id in deps.recipeIds do
		recipes[id] = recipesDefault[id] == true
	end
	local receipts: Receipts = {}
	local daily: DailyData = { lastClaimAt = 0, day = 0 }
	local quests: QuestData = { day = 0, progress = {}, claimed = {} }
	local stats: Stats = { revenue = 0, ratingSum = 0, ratingCount = 0 }
	local reviews: ReviewHistory = {}
	local prestige: PrestigeData = { rebirths = 0, stars = 0, perks = {} }

	if type(raw) == "table" then
		if isFiniteNumber(raw.money) and raw.money >= 0 then
			money = math.min(math.floor(raw.money), deps.maxMoney)
		end

		-- Ancienne fiche version 1 : le niveau du four était dans "level".
		if type(raw.upgrades) == "table" and raw.upgrades.oven ~= nil then
			oven = sanitizeLevel(raw.upgrades.oven, 1, 1, deps.maxOvenLevel)
		else
			oven = sanitizeLevel(raw.level, 1, 1, deps.maxOvenLevel)
		end

		if type(raw.upgrades) == "table" then
			counter = sanitizeLevel(raw.upgrades.counter, 1, 1, deps.counterMaxLevel)
			display = sanitizeLevel(raw.upgrades.display, 1, 1, deps.displayMaxLevel)
			ovenSpeed = sanitizeLevel(raw.upgrades.ovenSpeed, 1, 1, deps.ovenSpeedMaxLevel)
			terrace = sanitizeLevel(raw.upgrades.terrace, 1, 1, deps.terraceMaxLevel)
			tips = sanitizeLevel(raw.upgrades.tips, 1, 1, deps.tipsMaxLevel)
		end

		if type(raw.employees) == "table" then
			chef = sanitizeLevel(raw.employees.chef, 0, 0, deps.chefMaxLevel)
			serveur = sanitizeLevel(raw.employees.serveur, 0, 0, deps.serveurMaxLevel)
		end

		if type(raw.recipes) == "table" then
			for _, id in deps.recipeIds do
				if raw.recipes[id] == true then
					recipes[id] = true
				end
			end
		end

		receipts = sanitizeReceipts(raw.receipts)

		-- Récompense quotidienne : horodatage UTC toujours ramené au présent s'il est dans le futur.
		if type(raw.daily) == "table" then
			local lastClaimAt = 0
			if isFiniteNumber(raw.daily.lastClaimAt) and raw.daily.lastClaimAt > 0 then
				lastClaimAt = math.min(math.floor(raw.daily.lastClaimAt), math.floor(now))
			end
			if lastClaimAt > 0 then
				daily.lastClaimAt = lastClaimAt
				daily.day = sanitizeLevel(raw.daily.day, 1, 1, deps.dailyRewardCount)
			end
		end

		-- Quêtes du jour : uniquement des identifiants connus, bornés à leur objectif.
		if type(raw.quests) == "table" then
			quests.day = sanitizeLevel(raw.quests.day, 0, 0, deps.maxQuestDay)
			if type(raw.quests.progress) == "table" then
				for id, value in raw.quests.progress do
					local key: string? = if type(id) == "string" then id :: string else nil
					if key ~= nil then
						local target = deps.questTargets[key :: string]
						if target ~= nil then
							quests.progress[key :: string] = sanitizeLevel(value, 0, 0, target)
						end
					end
				end
			end
			if type(raw.quests.claimed) == "table" then
				for id, value in raw.quests.claimed do
					local key: string? = if type(id) == "string" then id :: string else nil
					if value == true and key ~= nil and deps.questTargets[key :: string] ~= nil then
						quests.claimed[key :: string] = true
					end
				end
			end
		end

		-- Statistiques de la pizzeria (classement du serveur).
		if type(raw.stats) == "table" then
			local count = sanitizeLevel(raw.stats.ratingCount, 0, 0, deps.maxRatings)
			local sum = sanitizeLevel(raw.stats.ratingSum, 0, 0, deps.maxRatings * 5)
			stats.revenue = sanitizeLevel(raw.stats.revenue, 0, 0, deps.maxMoney)
			stats.ratingCount = count
			stats.ratingSum = math.min(sum, count * 5)
		end

		reviews = sanitizeReviews(raw.reviews, deps, now)

		-- Prestige : Rebirths, Jetons Étoile et perks permanents.
		if type(raw.prestige) == "table" then
			prestige.rebirths = sanitizeLevel(raw.prestige.rebirths, 0, 0, deps.maxRebirths)
			prestige.stars = sanitizeLevel(raw.prestige.stars, 0, 0, deps.prestigeMaxStars)
			if type(raw.prestige.perks) == "table" then
				for _, perkId in deps.prestigePerkIds do
					local maxLevel = deps.prestigePerkMaxLevels[perkId]
					if maxLevel ~= nil and maxLevel > 0 then
						local level = sanitizeLevel(raw.prestige.perks[perkId], 0, 0, maxLevel)
						if level > 0 then
							prestige.perks[perkId] = level
						end
					end
				end
			end
		end
	end

	return {
		version = SaveSchema.DATA_VERSION,
		money = money,
		upgrades = {
			oven = oven,
			counter = counter,
			display = display,
			ovenSpeed = ovenSpeed,
			terrace = terrace,
			tips = tips,
		},
		employees = { chef = chef, serveur = serveur },
		recipes = recipes,
		receipts = receipts,
		daily = daily,
		quests = quests,
		stats = stats,
		reviews = reviews,
		prestige = prestige,
	}
end

------------------------------------------------------------------------------
-- Bloc v7 (constructions, zones, contrats de lancement)
------------------------------------------------------------------------------

-- Une fiche v7 est valide si son schéma est le nôtre et si ses constructions et son état de
-- lancement sont lisibles. Sinon on la traite comme une ancienne fiche (repli prudent).
function SaveSchema.hasValidV7Block(rawV7: any): boolean
	return type(rawV7) == "table"
		and rawV7.schema == SaveSchema.RECORD_SCHEMA
		and type(rawV7.constructions) == "table"
		and type(rawV7.startup) == "table"
end

-- Vrai si la fiche vient d'une version plus récente du jeu (à ne jamais rétrograder).
function SaveSchema.isFutureRecord(rawData: any, rawV7: any): boolean
	if type(rawV7) == "table" and isFiniteNumber(rawV7.schema) and rawV7.schema > SaveSchema.RECORD_SCHEMA then
		return true
	end
	if type(rawData) == "table" and isFiniteNumber(rawData.version) and rawData.version > SaveSchema.DATA_VERSION then
		return true
	end
	return false
end

-- Zones ouvertes : la zone de base, plus toute zone ouverte par une construction possédée.
local function deriveZones(constructions: ConstructionsMap, deps: Deps): ZonesMap
	local zones: ZonesMap = {}
	for _, zoneId in deps.zoneIds do
		zones[zoneId] = zoneId == deps.baseZone
	end
	for id, zoneId in deps.constructionZoneUnlocks do
		if constructions[id] == true and zones[zoneId] ~= nil then
			zones[zoneId] = true
		end
	end
	return zones
end

-- Reconstitue les constructions d'une ancienne fiche (v1 à v6) : la parcelle v1 était
-- complète (tous les éléments de base construits) et la terrasse existait dès le niveau 1
-- de l'amélioration « Terrasse ». Renvoie (constructions, zones).
function SaveSchema.deriveLegacyConstructions(upgrades: Upgrades, deps: Deps): (ConstructionsMap, ZonesMap)
	local constructions: ConstructionsMap = {}
	for _, id in deps.constructionIds do
		constructions[id] = false
	end
	local hasTerrace = isFiniteNumber(upgrades.terrace) and upgrades.terrace >= 1
	for _, id in deps.legacyConstructions do
		if constructions[id] ~= nil and (id ~= "terrace" or hasTerrace) then
			constructions[id] = true
		end
	end
	return constructions, deriveZones(constructions, deps)
end

-- Repères déjà touchés d'un contrat "spots" en cours : uniquement des index valides
-- (entiers de 1 à spotsCount) à true, pour un contrat non encore validé.
-- Une fiche v7 d'avant la PR #2 (sans champ spots) donne une table vide : compatible.
local function sanitizeStartupSpots(rawSpots: any, completed: { [string]: boolean }, deps: Deps): StartupSpots
	local spots: StartupSpots = {}
	if type(rawSpots) ~= "table" then
		return spots
	end
	for contractId, spotsCount in deps.startupSpotCounts do
		if completed[contractId] ~= true and type(rawSpots[contractId]) == "table" then
			local touched: SpotProgress = {}
			for index, value in rawSpots[contractId] do
				if
					type(index) == "number"
					and index == math.floor(index)
					and index >= 1
					and index <= spotsCount
					and value == true
				then
					touched[index] = true
				end
			end
			if next(touched) ~= nil then
				spots[contractId] = touched
			end
		end
	end
	return spots
end

-- Vrai si la fiche contient au moins un signe fort d'une ancienne partie (jeu v1 à v6) :
-- construction possédée, amélioration au-dessus du niveau de départ, employé recruté,
-- recette payante débloquée, chiffre d'affaires encaissé ou Prestige (Rebirths, Jetons
-- Étoile, perk). Ces signes sont impossibles sur un chantier neuf tant qu'aucun contrat
-- n'est validé (achats et Prestige refusés, aucun client).
local function hasOldGameSigns(base: BaseData, constructions: ConstructionsMap, deps: Deps): boolean
	if base.stats.revenue > 0 then
		return true
	end
	if base.prestige.rebirths > 0 or base.prestige.stars > 0 or next(base.prestige.perks) ~= nil then
		return true
	end
	if base.employees.chef > 0 or base.employees.serveur > 0 then
		return true
	end
	local upgrades = base.upgrades
	if
		upgrades.oven > 1
		or upgrades.counter > 1
		or upgrades.display > 1
		or upgrades.ovenSpeed > 1
		or upgrades.terrace > 1
		or upgrades.tips > 1
	then
		return true
	end
	for _, id in deps.constructionIds do
		if constructions[id] == true then
			return true
		end
	end
	for _, id in deps.recipeIds do
		if base.recipes[id] == true and deps.defaultRecipeIds[id] ~= true then
			return true
		end
	end
	return false
end

-- Vrai si le bloc startup vient d'une fiche v7 écrite avant la PR #2 (chantier) : l'ancien
-- code n'écrivait pas le champ spots. Une fiche écrite par le chantier possède toujours
-- startup.spots (table, même vide).
local function isPreStartupV7(rawStartup: any): boolean
	return type(rawStartup) == "table" and type(rawStartup.spots) ~= "table"
end

-- Vrai si une fiche v7 non legacy contient déjà une ancienne partie : aucun contrat validé,
-- aucun repère touché, et au moins un signe d'ancien jeu. L'argent seul n'est retenu que
-- pour une fiche antérieure à la PR #2 (sans startup.spots) : un nouveau joueur peut recevoir
-- de l'argent (récompense quotidienne, achat Robux) avant de toucher son premier gravat.
local function isOldV7Save(
	base: BaseData,
	constructions: ConstructionsMap,
	completed: { [string]: boolean },
	spots: StartupSpots,
	rawStartup: any,
	deps: Deps
): boolean
	-- Marqueur du démarrage par emplacements (refonte holographique) : un achat d'emplacement
	-- sans contrat validé est un état normal, jamais une ancienne partie.
	if type(rawStartup) == "table" and rawStartup.slots == true then
		return false
	end
	for _, id in deps.startupContractIds do
		if completed[id] == true then
			return false
		end
	end
	if next(spots) ~= nil then
		return false
	end
	if hasOldGameSigns(base, constructions, deps) then
		return true
	end
	return base.money > 0 and isPreStartupV7(rawStartup)
end

-- Nettoie (ou reconstitue) le bloc v7 : constructions, zones et contrats de lancement.
local function sanitizeExtensions(rawData: any, rawV7: any, base: BaseData, deps: Deps): V7Data
	local constructions: ConstructionsMap = {}
	for _, id in deps.constructionIds do
		constructions[id] = false
	end
	local completed: { [string]: boolean } = {}
	for _, id in deps.startupContractIds do
		completed[id] = false
	end
	local spots: StartupSpots = {}
	local zones: ZonesMap = {}
	local legacy = false

	if SaveSchema.hasValidV7Block(rawV7) then
		for _, id in deps.constructionIds do
			constructions[id] = rawV7.constructions[id] == true
		end
		if type(rawV7.startup.completed) == "table" then
			for _, id in deps.startupContractIds do
				completed[id] = rawV7.startup.completed[id] == true
			end
		end
		legacy = rawV7.startup.legacy == true
		local touchedSpots: StartupSpots = {}
		if not legacy then
			touchedSpots = sanitizeStartupSpots(rawV7.startup.spots, completed, deps)
			-- Correctif : une fiche v7 non legacy qui contient déjà une ancienne partie est
			-- traitée comme un ancien joueur. Elle est marquée legacy sans aucune récompense :
			-- contrats validés, constructions historiques garanties et repères vidés.
			if isOldV7Save(base, constructions, completed, touchedSpots, rawV7.startup, deps) then
				legacy = true
			end
		end
		if legacy then
			-- Ancien joueur migré : ses constructions historiques sont garanties, même si ses
			-- améliorations ont évolué sur un ancien serveur, et il ne rejoue pas les contrats.
			local derivedConstructions = SaveSchema.deriveLegacyConstructions(base.upgrades, deps)
			for _, id in deps.constructionIds do
				if derivedConstructions[id] == true then
					constructions[id] = true
				end
			end
			for _, id in deps.startupContractIds do
				completed[id] = true
			end
		else
			spots = touchedSpots
		end
		zones = deriveZones(constructions, deps)
		if type(rawV7.zones) == "table" then
			for _, zoneId in deps.zoneIds do
				if rawV7.zones[zoneId] == true then
					zones[zoneId] = true
				end
			end
		end
	elseif type(rawData) == "table" then
		-- Ancienne fiche (v1 à v6) sans bloc v7 valide : parcelle v1 complète, contrats validés.
		local derivedConstructions, derivedZones = SaveSchema.deriveLegacyConstructions(base.upgrades, deps)
		for _, id in deps.constructionIds do
			constructions[id] = derivedConstructions[id] == true
		end
		for _, zoneId in deps.zoneIds do
			zones[zoneId] = derivedZones[zoneId] == true
		end
		for _, id in deps.startupContractIds do
			completed[id] = true
		end
		legacy = true
	else
		-- Fiche neuve : aucune construction, zone de base, aucun contrat validé.
		zones = deriveZones(constructions, deps)
	end

	return {
		schema = SaveSchema.RECORD_SCHEMA,
		constructions = constructions,
		zones = zones,
		-- Un joueur non legacy est toujours sur le démarrage par emplacements : le marqueur
		-- est réécrit à chaque sauvegarde pour stabiliser les fiches déjà converties.
		startup = { completed = completed, legacy = legacy, spots = spots, slots = not legacy },
	}
end

-- Nettoie une fiche (v1 à v7) et renvoie une fiche v7 canonique.
-- rawData : contenu de record.data (nil pour une fiche neuve) ;
-- rawV7 : contenu de record.v7 (nil pour une fiche neuve ou ancienne).
function SaveSchema.sanitize(rawData: any, rawV7: any, deps: Deps, now: number): PlayerData
	local hasRecord = type(rawData) == "table"
	local validV7 = SaveSchema.hasValidV7Block(rawV7)
	-- Ancienne fiche (existante sans bloc v7 valide) : les recettes à 0 (Margherita) sont
	-- considérées comme débloquées, comme dans l'ancien nettoyage. Fiche neuve ou v7 : seules
	-- les recettes explicitement débloquées le restent.
	local isLegacy = hasRecord and not validV7
	local recipesDefault: { [string]: boolean } = {}
	if isLegacy then
		for id, unlocked in deps.defaultRecipeIds do
			recipesDefault[id] = unlocked == true
		end
	end
	local base = sanitizeBase(rawData, deps, now, recipesDefault)
	local v7 = sanitizeExtensions(rawData, rawV7, base, deps)
	return {
		version = SaveSchema.DATA_VERSION,
		money = base.money,
		upgrades = base.upgrades,
		employees = base.employees,
		recipes = base.recipes,
		receipts = base.receipts,
		daily = base.daily,
		quests = base.quests,
		stats = base.stats,
		reviews = base.reviews,
		prestige = base.prestige,
		constructions = v7.constructions,
		zones = v7.zones,
		startup = v7.startup,
	}
end

-- Nettoie une sauvegarde fournie par le jeu (déjà au format v7, sans migration).
function SaveSchema.normalizeSaveData(saveData: SaveData, deps: Deps, now: number): PlayerData
	local startup = saveData.startup
	local rawV7: any = {
		schema = SaveSchema.RECORD_SCHEMA,
		constructions = if type(saveData.constructions) == "table" then saveData.constructions else {},
		zones = if type(saveData.zones) == "table" then saveData.zones else {},
		startup = if type(startup) == "table"
			then startup
			else { completed = {}, legacy = false, spots = {}, slots = true },
	}
	return SaveSchema.sanitize(saveData, rawV7, deps, now)
end

-- Découpe une fiche canonique en (record.data, record.v7) pour l'écriture DataStore.
function SaveSchema.split(data: PlayerData, deps: Deps): (BaseData, V7Data)
	local base: BaseData = {
		version = SaveSchema.DATA_VERSION,
		money = data.money,
		upgrades = {
			oven = data.upgrades.oven,
			counter = data.upgrades.counter,
			display = data.upgrades.display,
			ovenSpeed = data.upgrades.ovenSpeed,
			terrace = data.upgrades.terrace,
			tips = data.upgrades.tips,
		},
		employees = { chef = data.employees.chef, serveur = data.employees.serveur },
		recipes = copyBooleanMap(data.recipes, deps.recipeIds),
		receipts = copyNumberMap(data.receipts),
		daily = { lastClaimAt = data.daily.lastClaimAt, day = data.daily.day },
		quests = {
			day = data.quests.day,
			progress = copyNumberMap(data.quests.progress),
			claimed = copyBooleanMap(data.quests.claimed, deps.questIds),
		},
		stats = {
			revenue = data.stats.revenue,
			ratingSum = data.stats.ratingSum,
			ratingCount = data.stats.ratingCount,
		},
		reviews = copyNumberMap(data.reviews),
		prestige = {
			rebirths = data.prestige.rebirths,
			stars = data.prestige.stars,
			perks = copyNumberMap(data.prestige.perks),
		},
	}
	local zones = copyBooleanMap(data.zones, deps.zoneIds)
	zones[deps.baseZone] = true
	local completed = copyBooleanMap(data.startup.completed, deps.startupContractIds)
	local legacy = data.startup.legacy == true
	local v7: V7Data = {
		schema = SaveSchema.RECORD_SCHEMA,
		constructions = copyBooleanMap(data.constructions, deps.constructionIds),
		zones = zones,
		startup = {
			completed = completed,
			legacy = legacy,
			-- Mêmes règles de nettoyage qu'au chargement (legacy ou contrat validé : aucun repère).
			spots = if legacy then {} else sanitizeStartupSpots(data.startup.spots, completed, deps),
			slots = not legacy,
		},
	}
	return base, v7
end

------------------------------------------------------------------------------
-- Comparaison (garde « réponse perdue » de la sauvegarde)
------------------------------------------------------------------------------

local function sameNumberMaps(a: { [string]: number }, b: { [string]: number }): boolean
	for key, value in a do
		if b[key] ~= value then
			return false
		end
	end
	for key in b do
		if a[key] == nil then
			return false
		end
	end
	return true
end

local function sameBooleanMaps(a: { [string]: boolean }, b: { [string]: boolean }): boolean
	for key, value in a do
		if b[key] ~= value then
			return false
		end
	end
	for key in b do
		if a[key] == nil then
			return false
		end
	end
	return true
end

local function sameSpotMaps(a: StartupSpots, b: StartupSpots): boolean
	for contractId, touched in a do
		local other = b[contractId]
		if other == nil then
			return false
		end
		for index, value in touched do
			if other[index] ~= value then
				return false
			end
		end
		for index in other do
			if touched[index] == nil then
				return false
			end
		end
	end
	for contractId in b do
		if a[contractId] == nil then
			return false
		end
	end
	return true
end

-- Les deux fiches canoniques sont-elles identiques sur tous les champs (v6 + v7) ?
local function sameCanonical(a: PlayerData, b: PlayerData): boolean
	return a.version == b.version
		and a.money == b.money
		and a.upgrades.oven == b.upgrades.oven
		and a.upgrades.counter == b.upgrades.counter
		and a.upgrades.display == b.upgrades.display
		and a.upgrades.ovenSpeed == b.upgrades.ovenSpeed
		and a.upgrades.terrace == b.upgrades.terrace
		and a.upgrades.tips == b.upgrades.tips
		and a.employees.chef == b.employees.chef
		and a.employees.serveur == b.employees.serveur
		and sameBooleanMaps(a.recipes, b.recipes)
		and sameNumberMaps(a.receipts, b.receipts)
		and a.daily.lastClaimAt == b.daily.lastClaimAt
		and a.daily.day == b.daily.day
		and a.quests.day == b.quests.day
		and sameNumberMaps(a.quests.progress, b.quests.progress)
		and sameBooleanMaps(a.quests.claimed, b.quests.claimed)
		and a.stats.revenue == b.stats.revenue
		and a.stats.ratingSum == b.stats.ratingSum
		and a.stats.ratingCount == b.stats.ratingCount
		and sameNumberMaps(a.reviews, b.reviews)
		and a.prestige.rebirths == b.prestige.rebirths
		and a.prestige.stars == b.prestige.stars
		and sameNumberMaps(a.prestige.perks, b.prestige.perks)
		and sameBooleanMaps(a.constructions, b.constructions)
		and sameBooleanMaps(a.zones, b.zones)
		and a.startup.legacy == b.startup.legacy
		and a.startup.slots == b.startup.slots
		and sameBooleanMaps(a.startup.completed, b.startup.completed)
		and sameSpotMaps(a.startup.spots, b.startup.spots)
end

-- La fiche stockée (record.data + record.v7) est-elle déjà exactement celle qu'on veut écrire ?
-- Sert quand la réponse d'une sauvegarde finale est perdue : on vérifie que le stockage
-- contient bien nos données avant de considérer la sauvegarde comme réussie.
function SaveSchema.samePlayerData(
	storedData: any,
	storedV7: any,
	newData: PlayerData,
	deps: Deps,
	now: number
): boolean
	if SaveSchema.isFutureRecord(storedData, storedV7) then
		return false
	end
	local stored = SaveSchema.sanitize(storedData, storedV7, deps, now)
	return sameCanonical(stored, newData)
end

------------------------------------------------------------------------------
-- Sauvegarde de secours (clé Player_<UserId>_v6_backup)
------------------------------------------------------------------------------

type CanonicalEntry = { keySort: string, key: any, value: any }

-- Sérialisation canonique (clés triées) pour calculer une empreinte stable.
local function appendCanonical(value: any, out: { string }): boolean
	local valueType = type(value)
	if valueType == "nil" then
		table.insert(out, "z")
	elseif valueType == "boolean" then
		table.insert(out, if value :: boolean then "T" else "F")
	elseif valueType == "number" then
		table.insert(out, string.format("D%.17g;", value :: number))
	elseif valueType == "string" then
		local text = value :: string
		table.insert(out, string.format("S%d:%s", #text, text))
	elseif valueType == "table" then
		local entries: { CanonicalEntry } = {}
		for key, item in value :: { [any]: any } do
			local keyType = type(key)
			local keySort: string
			if keyType == "string" then
				keySort = "s" .. (key :: string)
			elseif keyType == "number" then
				keySort = string.format("d%.17g", key :: number)
			else
				return false
			end
			table.insert(entries, { keySort = keySort, key = key, value = item })
		end
		table.sort(entries, function(a: CanonicalEntry, b: CanonicalEntry): boolean
			return a.keySort < b.keySort
		end)
		table.insert(out, string.format("M%d{", #entries))
		for _, entry in entries do
			if not appendCanonical(entry.key, out) then
				return false
			end
			table.insert(out, "=")
			if not appendCanonical(entry.value, out) then
				return false
			end
			table.insert(out, ";")
		end
		table.insert(out, "}")
	else
		return false
	end
	return true
end

-- Empreinte d'intégrité d'une valeur DataStore (valeurs booléennes, nombres, textes, tables).
-- Renvoie nil si la valeur contient un type non pris en charge. Ce n'est pas une signature
-- cryptographique : elle détecte une sauvegarde tronquée, modifiée ou corrompue.
function SaveSchema.checksum(value: any): string?
	local out: { string } = {}
	if not appendCanonical(value, out) then
		return nil
	end
	local payload = table.concat(out)
	local hash = 5381
	for index = 1, #payload do
		hash = bit32.band(bit32.lshift(hash, 5) + hash + string.byte(payload, index), 0xFFFFFFFF)
	end
	return string.format("v1:%08x:%d", hash, #payload)
end

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy: { [any]: any } = {}
	for key, item in value :: { [any]: any } do
		copy[deepCopy(key)] = deepCopy(item)
	end
	return copy
end

local function backupPayload(backup: any): { [string]: any }
	return {
		backupSchema = backup.backupSchema,
		createdAt = backup.createdAt,
		sourceVersion = backup.sourceVersion,
		data = backup.data,
	}
end

-- Fabrique la copie de secours d'une fiche ancienne (data copiée intégralement, y compris
-- les champs inconnus ou invalides, avec son empreinte d'intégrité).
function SaveSchema.makeBackup(rawData: any, sourceVersion: number, now: number): BackupRecord
	local backup: BackupRecord = {
		backupSchema = SaveSchema.BACKUP_SCHEMA,
		createdAt = math.floor(now),
		sourceVersion = if isFiniteNumber(sourceVersion) then math.floor(sourceVersion) else 0,
		data = deepCopy(rawData),
		checksum = "",
	}
	backup.checksum = SaveSchema.checksum(backupPayload(backup)) or ""
	return backup
end

-- Vrai si la valeur est une copie de secours complète et intacte (schéma + empreinte).
function SaveSchema.verifyBackup(value: any): boolean
	if type(value) ~= "table" then
		return false
	end
	if value.backupSchema ~= SaveSchema.BACKUP_SCHEMA then
		return false
	end
	if not isFiniteNumber(value.createdAt) or not isFiniteNumber(value.sourceVersion) then
		return false
	end
	if type(value.checksum) ~= "string" or value.checksum == "" then
		return false
	end
	local expected = SaveSchema.checksum(backupPayload(value))
	return expected ~= nil and expected == value.checksum
end

-- Que faire de la sauvegarde de secours déjà stockée ?
-- "create" : aucune copie n'existe, il faut la créer ; "keep" : copie valide, ne jamais y
-- toucher ; "corrupt" : copie illisible, la migration doit être refusée sans l'écraser.
function SaveSchema.backupAction(existing: any): BackupAction
	if existing == nil then
		return "create"
	end
	if SaveSchema.verifyBackup(existing) then
		return "keep"
	end
	return "corrupt"
end

return SaveSchema
