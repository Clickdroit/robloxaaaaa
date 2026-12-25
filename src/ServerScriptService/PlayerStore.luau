--!strict
--[[
	PlayerStore (module serveur)
	Garde l'argent, les améliorations, employés, recettes et reçus d'achat de chaque joueur
	dans le stockage de Roblox (DataStore). Chaque joueur a une seule fiche, toujours rangée sous
	la même clé stable "Player_" .. UserId (jamais le pseudo). Les données sont stockées telles
	quelles : aucune compression manuelle (Roblox compresse déjà chaque valeur automatiquement).

	Pour éviter que deux serveurs écrasent la même fiche (reconnexion rapide, téléportation),
	la fiche porte un verrou de session : quand un serveur charge la fiche, il pose un badge
	(son identifiant de session + l'heure). Lui seul peut ensuite l'écrire, et il retire le
	badge quand le joueur part ou quand la sauvegarde est terminée.

	Règles de fiabilité :
	- Tous les accès DataStore passent par UpdateAsync (aucun GetAsync : la lecture et la pose
	  du verrou se font en une seule opération atomique), toujours dans un pcall avec 3 essais
	  et une attente exponentielle avec hasard entre les essais. Les fonctions passées à
	  UpdateAsync ne cèdent jamais le pas (aucun task.wait ni appel réseau).
	- Si le chargement échoue, aucune session n'est créée : save() refuse de sauvegarder.
	  Les données par défaut ne peuvent donc jamais écraser une vraie fiche.
	- Si la fiche est tenue par une autre session active, le chargement attend jusqu'à 30 s
	  (vérification toutes les 5 s) avant d'abandonner avec le motif "lock" et le temps restant.
	  Une erreur DataStore après 3 essais donne le motif "datastore" (jamais un verrou expiré).
	  Une ancienne session de ce serveur dont la sauvegarde finale a échoué (joueur parti,
	  aucune sauvegarde en cours) est reprise tout de suite (nettoyage protégé par le sessionId).
	- La session locale n'est retirée que si ce serveur n'a plus le verrou : sauvegarde finale
	  réussie (verrou retiré) ou verrou désormais tenu par une autre session. Une erreur
	  DataStore sans perte de verrou conserve la session pour permettre une nouvelle tentative.
	- Les sauvegardes d'un même joueur sont sérialisées (verrou par joueur) et numérotées :
	  une demande ancienne n'écrase jamais une demande plus récente.
	- Le budget DataStore de ce serveur est vérifié avant chaque sauvegarde non critique
	  (auto-save) : si le budget est bas, la sauvegarde est reportée pour garder de la marge
	  aux sauvegardes critiques (départ, achat Robux, Prestige, arrêt du serveur).
	- Sauvegarde automatique toutes les 3 minutes (startAutoSave, 180 s par défaut) et
	  sauvegarde de tous les joueurs à l'arrêt du serveur (bindToClose, limite de 25 s).
	- Le déclenchement (départ, achats, Prestige, arrêt) est fait par SaveService.
]]

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local ServerStorage = game:GetService("ServerStorage")
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))

local STORE_NAME = "PizzeriaTycoon" -- nom du stockage (ne pas changer si des joueurs ont déjà joué)
local DATA_VERSION = 6 -- v6 : ajoute le prestige (rebirths, Jetons Étoile, perks permanents)

--[[
	Prestige : ce qui est réinitialisé et ce qui est conservé (décidé par TycoonServer).
	- Réinitialisé : money, upgrades, employees, recipes (la pizzeria actuelle repart de zéro).
	- Conservé : prestige (rebirths, stars, perks), daily, quests, stats, reviews, receipts.
	Ce module ne fait que stocker et nettoyer les champs : il ne réinitialise jamais rien lui-même.
]]
local LOCK_LEASE_SECONDS = 600 -- durée de vie du verrou (10 min) ; renouvelé à chaque sauvegarde
local MAX_ATTEMPTS = 3 -- nombre d'essais en cas d'erreur réseau
local RETRY_BASE_SECONDS = 1 -- attente exponentielle : 1 s puis 2 s (plus un petit hasard)
local AUTOSAVE_INTERVAL_SECONDS = 180 -- sauvegarde automatique toutes les 3 min
local MIN_AUTOSAVE_SECONDS = 60 -- borne basse (1 min)
local MAX_AUTOSAVE_SECONDS = 300 -- borne haute (5 min)
local SHUTDOWN_TIMEOUT_SECONDS = 25 -- BindToClose dispose de 30 s au total
local MIN_BUDGET_FOR_NON_CRITICAL_SAVE = 5 -- requêtes gardées en réserve pour les sauvegardes critiques
local LOCK_MAX_CLOCK_SKEW_SECONDS = 60 -- au-delà, un horodatage de verrou dans le futur est jugé invalide
local LOAD_LOCK_WAIT_SECONDS = 30 -- attente maximale quand la fiche est tenue par une autre session
local LOAD_LOCK_POLL_SECONDS = 5 -- délai entre deux vérifications du verrou pendant l'attente
local MAX_RECEIPTS = 100 -- nombre de PurchaseId récents gardés par joueur
local MAX_PURCHASE_ID_LENGTH = 64
local MAX_REVIEW_ID_LENGTH = 20 -- un UserId en texte (20 chiffres au maximum)
local MAX_QUEST_DAY = 1_000_000_000

local store = DataStoreService:GetDataStore(STORE_NAME)

-- Les données d'une fiche.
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

export type PlayerData = {
	version: number,
	money: number, -- argent du joueur (entier >= 0)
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

-- Ce que le serveur de jeu fournit pour sauvegarder (version et reçus sont gérés ici).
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
}

export type SnapshotProvider = (Player) -> SaveData?

-- Raison d'un échec de chargement :
-- "lock"      : verrou encore actif après l'attente bornée (secondes restantes renvoyées) ;
-- "datastore" : erreur DataStore après 3 essais ;
-- "cancelled" : le joueur a quitté la partie pendant le chargement (aucun verrou laissé).
export type LoadFailureReason = "lock" | "datastore" | "cancelled"

-- Une session = un joueur chargé par ce serveur (identifiant du verrou + reçus de la session).
type Session = {
	id: string,
	receipts: Receipts,
	startedAt: number,
	finalSaveFailed: boolean?, -- vrai si la sauvegarde finale (départ) a échoué : session abandonnée
}

-- Pour chaque joueur connecté : sa session (le propriétaire du verrou).
local sessionsByPlayer: { [Player]: Session } = {}

-- Nombre de sauvegardes en cours (toutes fiches confondues) : BindToClose les attend.
local activeSaves = 0

-- Verrou par joueur : deux sauvegardes du même joueur ne se chevauchent jamais.
local saveLockedByPlayer: { [Player]: boolean } = {}

-- Numéro de la dernière demande de sauvegarde de chaque joueur : une demande plus ancienne
-- arrivée après une plus récente est ignorée (jamais écraser des données plus récentes).
local nextSaveSequence = 0
local latestSaveSequenceByPlayer: { [Player]: number } = {}

-- Vrai si l'avertissement de budget bas a déjà été affiché (évite de répéter le message).
local lowBudgetWarned = false

local PlayerStore = {}

------------------------------------------------------------------------------
-- Petites fonctions
------------------------------------------------------------------------------

-- Clé de la fiche d'un joueur (toujours le UserId, jamais le pseudo).
local function getKey(player: Player): string
	return "Player_" .. player.UserId
end

-- Attente avant un nouvel essai : 1 s, puis 2 s... avec un petit hasard pour éviter
-- que tous les serveurs réessaient en même temps.
local function getRetryDelay(attempt: number): number
	return RETRY_BASE_SECONDS * 2 ^ (attempt - 1) + math.random() * 0.25
end

-- Le verrou d'une autre session est-il encore actif ? Un horodatage invalide (absent, NaN,
-- infini ou trop loin dans le futur) est traité comme expiré pour ne jamais bloquer une fiche.
local function isSessionLockActive(lock: any, sessionId: string, now: number): boolean
	if type(lock) ~= "table" or lock.owner == sessionId then
		return false
	end
	if type(lock.owner) ~= "string" or lock.owner == "" then
		return false
	end
	local lockedAt = lock.at
	if type(lockedAt) ~= "number" or lockedAt ~= lockedAt or lockedAt <= 0 or lockedAt >= math.huge then
		return false
	end
	if lockedAt > now + LOCK_MAX_CLOCK_SKEW_SECONDS then
		return false
	end
	return now - lockedAt < LOCK_LEASE_SECONDS
end

-- Secondes restantes avant l'expiration d'un verrou actif (arrondi au-dessus, au moins 1 s).
local function getLockRemainingSeconds(lock: any, now: number): number
	local remaining = LOCK_LEASE_SECONDS - (now - lock.at)
	return math.max(1, math.ceil(remaining))
end

-- Budget restant pour une sauvegarde (UpdateAsync consomme une lecture ET une écriture).
-- Renvoie nil si le budget ne peut pas être lu : on ne bloque alors pas la sauvegarde.
local function getUpdateBudget(): number?
	local okRead, readBudget = pcall(function()
		return DataStoreService:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.StandardRead)
	end)
	local okWrite, writeBudget = pcall(function()
		return DataStoreService:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.StandardWrite)
	end)
	if not okRead or not okWrite or type(readBudget) ~= "number" or type(writeBudget) ~= "number" then
		return nil
	end
	return math.min(readBudget, writeBudget)
end

-- Vrai si une sauvegarde non critique peut être faite sans entamer la réserve des sauvegardes
-- critiques (départ, achat Robux, Prestige, arrêt du serveur).
local function canUseNonCriticalSave(): boolean
	local budget = getUpdateBudget()
	if budget == nil or budget >= MIN_BUDGET_FOR_NON_CRITICAL_SAVE then
		lowBudgetWarned = false
		return true
	end
	if not lowBudgetWarned then
		lowBudgetWarned = true
		warn(
			string.format("Sauvegarde automatique reportée : budget DataStore faible (%d requêtes restantes)", budget)
		)
	end
	return false
end

-- Encapsule un appel DataStore dans un pcall : 3 essais maximum, backoff exponentiel.
-- shouldRetry (optionnel) est vérifié avant chaque nouvel essai : s'il renvoie false, les
-- essais s'arrêtent (par exemple budget DataStore trop bas pour une sauvegarde non critique).
local function withRetry(label: string, playerName: string, operation: () -> (), shouldRetry: (() -> boolean)?): boolean
	for attempt = 1, MAX_ATTEMPTS do
		local ok, err = pcall(operation)
		if ok then
			return true
		end
		warn(
			string.format(
				"%s impossible pour %s (essai %d/%d) : %s",
				label,
				playerName,
				attempt,
				MAX_ATTEMPTS,
				tostring(err)
			)
		)
		if attempt < MAX_ATTEMPTS then
			if shouldRetry ~= nil and not shouldRetry() then
				warn(
					string.format(
						"%s abandonnée pour %s : budget DataStore insuffisant pour un nouvel essai",
						label,
						playerName
					)
				)
				return false
			end
			task.wait(getRetryDelay(attempt))
		end
	end
	return false
end

-- Lit un entier borné ; sinon renvoie le défaut.
local function sanitizeLevel(raw: any, default: number, min: number, max: number): number
	if type(raw) == "number" and raw >= min and raw < math.huge then
		return math.min(math.floor(raw), max)
	end
	return default
end

local function defaultRecipes(): { [string]: boolean }
	local recipes: { [string]: boolean } = {}
	for _, id in Config.RECIPE_IDS do
		recipes[id] = Config.Recipes[id].unlockCost <= 0
	end
	return recipes
end

-- Garde seulement les MAX_RECEIPTS reçus les plus récents.
local function trimReceipts(receipts: Receipts)
	local count = 0
	for _ in receipts do
		count += 1
	end
	while count > MAX_RECEIPTS do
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
			and #purchaseId <= MAX_PURCHASE_ID_LENGTH
			and type(timestamp) == "number"
			and timestamp >= 0
			and timestamp < math.huge
		then
			receipts[purchaseId] = timestamp
		end
	end
	trimReceipts(receipts)
	return receipts
end

-- Garde les avis encore utiles (moins de Reviews.cooldownSeconds) : au-delà, le joueur peut noter à nouveau.
local function sanitizeReviews(raw: any): ReviewHistory
	local reviews: ReviewHistory = {}
	if type(raw) ~= "table" then
		return reviews
	end
	local now = os.time()
	local kept: { { key: string, at: number } } = {}
	for key, timestamp in raw do
		if
			type(key) == "string"
			and #key > 0
			and #key <= MAX_REVIEW_ID_LENGTH
			and string.match(key, "^%d+$") ~= nil
			and type(timestamp) == "number"
			and timestamp >= 0
			and timestamp < math.huge
		then
			local at = math.floor(timestamp)
			-- On ignore un horodatage dans le futur (il bloquerait les avis trop longtemps).
			if at <= now + 60 and now - at < Config.Reviews.cooldownSeconds then
				table.insert(kept, { key = key, at = at })
			end
		end
	end
	table.sort(kept, function(a: { key: string, at: number }, b: { key: string, at: number })
		return a.at > b.at
	end)
	for index = 1, math.min(#kept, ServerConfig.REVIEW_MAX_HISTORY) do
		reviews[kept[index].key] = kept[index].at
	end
	return reviews
end

-- Vérifie les anciennes et actuelles fiches, puis renvoie une structure version 6.
local function sanitize(raw: any): PlayerData
	local money = 0
	local oven = 1
	local counter = 1
	local display = 1
	local ovenSpeed = 1
	local terrace = 1
	local tips = 1
	local chef = 0
	local serveur = 0
	local recipes = defaultRecipes()
	local receipts: Receipts = {}
	local daily: DailyData = { lastClaimAt = 0, day = 0 }
	local quests: QuestData = { day = 0, progress = {}, claimed = {} }
	local stats: Stats = { revenue = 0, ratingSum = 0, ratingCount = 0 }
	local reviews: ReviewHistory = {}
	local prestige: PrestigeData = { rebirths = 0, stars = 0, perks = {} }

	if type(raw) == "table" then
		-- `v >= 0` est faux pour NaN ; `v < math.huge` écarte l'infini.
		if type(raw.money) == "number" and raw.money >= 0 and raw.money < math.huge then
			money = math.min(math.floor(raw.money), Config.MAX_MONEY)
		end

		if type(raw.upgrades) == "table" and raw.upgrades.oven ~= nil then
			oven = sanitizeLevel(raw.upgrades.oven, 1, 1, Config.MAX_OVEN_LEVEL)
		else
			-- Ancienne fiche version 1 : le niveau du four était dans "level".
			oven = sanitizeLevel(raw.level, 1, 1, Config.MAX_OVEN_LEVEL)
		end

		if type(raw.upgrades) == "table" then
			counter = sanitizeLevel(raw.upgrades.counter, 1, 1, Config.COUNTER_MAX_LEVEL)
			display = sanitizeLevel(raw.upgrades.display, 1, 1, Config.DISPLAY_MAX_LEVEL)
			ovenSpeed = sanitizeLevel(raw.upgrades.ovenSpeed, 1, 1, Config.Upgrades.ovenSpeed.maxLevel)
			terrace = sanitizeLevel(raw.upgrades.terrace, 1, 1, Config.Upgrades.terrace.maxLevel)
			tips = sanitizeLevel(raw.upgrades.tips, 1, 1, Config.Upgrades.tips.maxLevel)
		end

		if type(raw.employees) == "table" then
			chef = sanitizeLevel(raw.employees.chef, 0, 0, Config.Employees.chef.maxLevel)
			serveur = sanitizeLevel(raw.employees.serveur, 0, 0, Config.Employees.serveur.maxLevel)
		end

		if type(raw.recipes) == "table" then
			for _, id in Config.RECIPE_IDS do
				if raw.recipes[id] == true then
					recipes[id] = true
				end
			end
		end

		receipts = sanitizeReceipts(raw.receipts)

		-- Récompense quotidienne : horodatage UTC toujours ramené au présent s'il est dans le futur.
		if type(raw.daily) == "table" then
			local lastClaimAt = 0
			if
				type(raw.daily.lastClaimAt) == "number"
				and raw.daily.lastClaimAt > 0
				and raw.daily.lastClaimAt < math.huge
			then
				lastClaimAt = math.min(math.floor(raw.daily.lastClaimAt), os.time())
			end
			if lastClaimAt > 0 then
				daily.lastClaimAt = lastClaimAt
				daily.day = sanitizeLevel(raw.daily.day, 1, 1, #Config.DAILY_REWARDS)
			end
		end

		-- Quêtes du jour : uniquement des identifiants connus de ServerConfig.QUESTS, bornés à leur objectif.
		if type(raw.quests) == "table" then
			quests.day = sanitizeLevel(raw.quests.day, 0, 0, MAX_QUEST_DAY)
			if type(raw.quests.progress) == "table" then
				for id, value in raw.quests.progress do
					local quest = if type(id) == "string" then ServerConfig.getQuest(id) else nil
					if quest then
						quests.progress[id] = sanitizeLevel(value, 0, 0, quest.target)
					end
				end
			end
			if type(raw.quests.claimed) == "table" then
				for id, value in raw.quests.claimed do
					if value == true and type(id) == "string" and ServerConfig.getQuest(id) ~= nil then
						quests.claimed[id] = true
					end
				end
			end
		end

		-- Statistiques de la pizzeria (classement du serveur).
		if type(raw.stats) == "table" then
			local count = sanitizeLevel(raw.stats.ratingCount, 0, 0, Config.Reviews.maxRatings)
			local sum = sanitizeLevel(raw.stats.ratingSum, 0, 0, Config.Reviews.maxRatings * 5)
			stats.revenue = sanitizeLevel(raw.stats.revenue, 0, 0, Config.MAX_MONEY)
			stats.ratingCount = count
			stats.ratingSum = math.min(sum, count * 5)
		end

		reviews = sanitizeReviews(raw.reviews)

		-- Prestige : Rebirths, Jetons Étoile et perks permanents.
		if type(raw.prestige) == "table" then
			prestige.rebirths = sanitizeLevel(raw.prestige.rebirths, 0, 0, Config.Prestige.MAX_REBIRTHS)
			prestige.stars = sanitizeLevel(raw.prestige.stars, 0, 0, ServerConfig.PRESTIGE_MAX_STARS)
			if type(raw.prestige.perks) == "table" then
				for _, perkId in Config.PRESTIGE_PERK_IDS do
					local def = Config.getPrestigePerk(perkId)
					if def then
						local level = sanitizeLevel(raw.prestige.perks[perkId], 0, 0, def.maxLevel)
						if level > 0 then
							prestige.perks[perkId] = level
						end
					end
				end
			end
		end
	end

	return {
		version = DATA_VERSION,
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

local function sameReceipts(a: any, b: Receipts): boolean
	if type(a) ~= "table" then
		return next(b) == nil
	end
	for purchaseId, timestamp in b do
		if a[purchaseId] ~= timestamp then
			return false
		end
	end
	for purchaseId in a do
		if b[purchaseId] == nil then
			return false
		end
	end
	return true
end

local function sameRecipes(a: any, b: { [string]: boolean }): boolean
	for _, id in Config.RECIPE_IDS do
		if (a[id] == true) ~= (b[id] == true) then
			return false
		end
	end
	return true
end

-- Deux tables "texte -> nombre" sont-elles identiques ?
local function sameNumberMap(a: any, b: { [string]: number }): boolean
	if type(a) ~= "table" then
		return next(b) == nil
	end
	for key, value in b do
		if a[key] ~= value then
			return false
		end
	end
	for key in a do
		if b[key] == nil then
			return false
		end
	end
	return true
end

-- Deux tables "texte -> booléen" sont-elles identiques ?
local function sameBooleanMap(a: any, b: { [string]: boolean }): boolean
	if type(a) ~= "table" then
		return next(b) == nil
	end
	for key, value in b do
		if (a[key] == true) ~= (value == true) then
			return false
		end
	end
	for key, value in a do
		if value == true and b[key] ~= true then
			return false
		end
	end
	return true
end

-- Les données d'une fiche sont-elles déjà exactement celles qu'on veut écrire ?
local function sameData(a: any, b: PlayerData): boolean
	return type(a) == "table"
		and a.version == b.version
		and a.money == b.money
		and type(a.upgrades) == "table"
		and a.upgrades.oven == b.upgrades.oven
		and a.upgrades.counter == b.upgrades.counter
		and a.upgrades.display == b.upgrades.display
		and a.upgrades.ovenSpeed == b.upgrades.ovenSpeed
		and a.upgrades.terrace == b.upgrades.terrace
		and a.upgrades.tips == b.upgrades.tips
		and type(a.employees) == "table"
		and a.employees.chef == b.employees.chef
		and a.employees.serveur == b.employees.serveur
		and type(a.recipes) == "table"
		and sameRecipes(a.recipes, b.recipes)
		and sameReceipts(a.receipts, b.receipts)
		and type(a.daily) == "table"
		and a.daily.lastClaimAt == b.daily.lastClaimAt
		and a.daily.day == b.daily.day
		and type(a.quests) == "table"
		and a.quests.day == b.quests.day
		and sameNumberMap(a.quests.progress, b.quests.progress)
		and sameBooleanMap(a.quests.claimed, b.quests.claimed)
		and type(a.stats) == "table"
		and a.stats.revenue == b.stats.revenue
		and a.stats.ratingSum == b.stats.ratingSum
		and a.stats.ratingCount == b.stats.ratingCount
		and sameNumberMap(a.reviews, b.reviews)
		and type(a.prestige) == "table"
		and a.prestige.rebirths == b.prestige.rebirths
		and a.prestige.stars == b.prestige.stars
		and type(a.prestige.perks) == "table"
		and sameNumberMap(a.prestige.perks, b.prestige.perks)
end

------------------------------------------------------------------------------
-- Verrou de sauvegarde par joueur
------------------------------------------------------------------------------

-- Attend que la sauvegarde en cours du joueur soit finie, puis bloque sa place.
-- (Un seul fil Roblox tourne à la fois : le test et la pose sont atomiques.)
local function lockPlayerSave(player: Player)
	while saveLockedByPlayer[player] do
		task.wait(0.05)
	end
	saveLockedByPlayer[player] = true
end

local function unlockPlayerSave(player: Player)
	saveLockedByPlayer[player] = nil
end

-- Cherche l'ancienne session de CE serveur qui tient encore ce verrou (même UserId).
-- Elle n'est reprise que si sa sauvegarde finale a échoué (donc terminée), que l'ancien
-- joueur a bien quitté la partie et qu'aucune sauvegarde n'est en cours pour lui.
-- Une sauvegarde finale encore en attente ou en cours n'est jamais reprise.
local function findResumableSession(player: Player, lockOwner: any): (Player?, string?)
	if type(lockOwner) ~= "string" then
		return nil, nil
	end
	for otherPlayer, session in sessionsByPlayer do
		if
			otherPlayer ~= player
			and otherPlayer.UserId == player.UserId
			and session.id == lockOwner
			and session.finalSaveFailed == true
			and not saveLockedByPlayer[otherPlayer]
			and not otherPlayer:IsDescendantOf(game)
		then
			return otherPlayer, session.id
		end
	end
	return nil, nil
end

------------------------------------------------------------------------------
-- Charger et sauvegarder
------------------------------------------------------------------------------

-- Retire le verrou de session dans le stockage, sans modifier les données.
-- Protégé par sessionId : seul le verrou posé par cette session est retiré.
-- Renvoie true si la libération a été confirmée par le stockage.
local function releaseSession(player: Player, sessionId: string): boolean
	local key = getKey(player)
	return withRetry("Libération du verrou", player.Name, function()
		store:UpdateAsync(key, function(old: any)
			if type(old) ~= "table" or type(old.lock) ~= "table" or old.lock.owner ~= sessionId then
				return nil
			end
			old.lock = nil
			return old
		end)
	end)
end

-- Charge la fiche d'un joueur et pose le verrou de session.
-- Renvoie (true, données) si ça a marché.
-- En cas d'échec, renvoie (false, nil, raison) :
--   "lock"      : la fiche est encore tenue par une autre session après l'attente bornée
--                 (le nombre de secondes restantes est donné en 4e valeur) ;
--   "datastore" : erreur DataStore après 3 essais (comportement inchangé) ;
--   "cancelled" : le joueur a quitté la partie pendant le chargement (aucun verrou laissé).
-- isCancelled (optionnel) est appelé pour savoir si le joueur est parti pendant l'attente.
-- En cas d'échec, aucune session n'est créée : l'appelant ne doit PAS sauvegarder
-- (pour ne pas écraser les vraies données avec les valeurs par défaut).
function PlayerStore.load(
	player: Player,
	isCancelled: (() -> boolean)?
): (boolean, PlayerData?, LoadFailureReason?, number?)
	local key = getKey(player)
	local sessionId = HttpService:GenerateGUID(false)
	local waitDeadline = os.clock() + LOAD_LOCK_WAIT_SECONDS
	local lockWaitWarned = false

	-- Vrai si le joueur a quitté la partie (EconomyService vide son état au départ).
	local function hasLeft(): boolean
		return isCancelled ~= nil and isCancelled()
	end

	-- Boucle d'attente bornée : on réessaie tant que le verrou est actif et que le délai
	-- d'attente n'est pas dépassé. Chaque essai DataStore garde ses 3 tentatives.
	while true do
		if hasLeft() then
			return false, nil, "cancelled"
		end

		-- Résultat d'un essai (ou de ses 3 tentatives en cas d'erreur DataStore).
		local claimed = false
		local loaded: PlayerData? = nil
		local lockRemaining = 0
		local reclaimedPlayer: Player? = nil
		local reclaimedSessionId: string? = nil
		local callSucceeded = false

		for attempt = 1, MAX_ATTEMPTS do
			-- Remis à zéro à chaque tentative : UpdateAsync peut relancer la fonction.
			claimed = false
			loaded = nil
			lockRemaining = 0
			reclaimedPlayer = nil
			reclaimedSessionId = nil

			local ok, err = pcall(function()
				store:UpdateAsync(key, function(old: any)
					-- Remis à zéro à chaque appel : UpdateAsync peut relancer la fonction.
					claimed = false
					loaded = nil
					lockRemaining = 0
					reclaimedPlayer = nil
					reclaimedSessionId = nil

					-- Joueur parti pendant l'attente : on annule l'écriture (aucun verrou posé).
					if hasLeft() then
						return nil
					end

					local now = os.time()

					-- Fiche normale : { data = ..., lock = ... }. Une fiche très ancienne
					-- enregistrée sans enveloppe (champs money/level à la racine) est migrée.
					local record: any
					if
						type(old) == "table"
						and old.data == nil
						and (old.money ~= nil or old.upgrades ~= nil or old.level ~= nil)
					then
						record = { data = old }
					elseif type(old) == "table" then
						record = old
					else
						record = {}
					end

					-- Un autre serveur (ou une ancienne session) tient-il la fiche ?
					-- (La fonction passée à UpdateAsync ne cède jamais le pas : aucun task.wait ici.)
					if isSessionLockActive(record.lock, sessionId, now) then
						-- Ancienne session de CE serveur dont le joueur est parti et sans
						-- sauvegarde en cours : on peut reprendre le verrou immédiatement.
						local oldPlayer, oldSessionId = findResumableSession(player, record.lock.owner)
						if oldPlayer ~= nil and oldSessionId ~= nil then
							reclaimedPlayer = oldPlayer
							reclaimedSessionId = oldSessionId
						else
							-- Verrou actif d'une autre session : on note le temps restant et on annule.
							lockRemaining = getLockRemainingSeconds(record.lock, now)
							return nil
						end
					end

					-- On nettoie les données (migration incluse), on pose notre verrou et on garde les données lues.
					local data = sanitize(record.data)
					record.data = data
					record.lock = { owner = sessionId, at = now }
					claimed = true
					loaded = data
					return record
				end)
			end)

			if ok then
				callSucceeded = true
				break
			end

			warn(
				string.format(
					"Chargement impossible pour %s (essai %d/%d) : %s",
					player.Name,
					attempt,
					MAX_ATTEMPTS,
					tostring(err)
				)
			)
			if attempt < MAX_ATTEMPTS then
				task.wait(getRetryDelay(attempt))
			end
		end

		if hasLeft() then
			return false, nil, "cancelled"
		end
		if not callSucceeded then
			-- Erreur DataStore après 3 essais : jamais traitée comme un verrou expiré.
			return false, nil, "datastore"
		end

		local data = loaded
		if claimed and data ~= nil then
			-- Le joueur est-il parti pendant l'appel DataStore ? On ne garde pas le verrou :
			-- on retire tout de suite celui qu'on vient de poser (protégé par notre sessionId).
			if hasLeft() then
				if not releaseSession(player, sessionId) then
					warn(
						string.format(
							"Verrou de %s non libéré après son départ : il expirera après %d s",
							player.Name,
							LOCK_LEASE_SECONDS
						)
					)
				end
				return false, nil, "cancelled"
			end
			-- Reprise d'une ancienne session de ce serveur : on retire l'ancienne entrée locale
			-- seulement si c'est encore exactement la même session (jamais une nouvelle créée entre-temps).
			if reclaimedPlayer ~= nil and reclaimedSessionId ~= nil then
				local oldSession = sessionsByPlayer[reclaimedPlayer]
				if oldSession ~= nil and oldSession.id == reclaimedSessionId then
					sessionsByPlayer[reclaimedPlayer] = nil
					latestSaveSequenceByPlayer[reclaimedPlayer] = nil
				end
			end
			sessionsByPlayer[player] = {
				id = sessionId,
				receipts = data.receipts,
				startedAt = os.time(),
			}
			return true, data
		end

		-- Verrou encore actif : on attend un peu, sans dépasser l'attente maximale.
		if hasLeft() then
			return false, nil, "cancelled"
		end
		local remainingWait = waitDeadline - os.clock()
		if remainingWait <= 0 then
			warn(
				string.format(
					"Fiche de %s toujours verrouillée par une autre session après %d s (%d s restantes)",
					player.Name,
					LOAD_LOCK_WAIT_SECONDS,
					lockRemaining
				)
			)
			return false, nil, "lock", lockRemaining
		end
		if not lockWaitWarned then
			lockWaitWarned = true
			warn(
				string.format(
					"Fiche de %s déjà utilisée par une autre session : attente (jusqu'à %d s)",
					player.Name,
					LOAD_LOCK_WAIT_SECONDS
				)
			)
		end
		task.wait(math.min(LOAD_LOCK_POLL_SECONDS, remainingWait))
	end
end

-- Écrit la fiche (verrou de session déjà tenu par l'appelant).
-- releaseLock = true quand le joueur part : on retire aussi le verrou de session.
-- critical = false : une sauvegarde non critique ne relance pas d'essai si le budget est bas.
local function runSave(player: Player, data: SaveData, releaseLock: boolean, critical: boolean): boolean
	local session = sessionsByPlayer[player]
	if not session then
		return false
	end
	local sessionId = session.id
	local key = getKey(player)

	local newData = sanitize(data)
	-- Copie des reçus prise au début de la sauvegarde : un achat traité pendant l'attente
	-- réseau ne sera jamais enregistré avec un ancien montant d'argent.
	newData.receipts = table.clone(session.receipts)

	local shouldRetry: (() -> boolean)? = nil
	if not critical then
		shouldRetry = canUseNonCriticalSave
	end

	local written = false
	local lockLost = false
	local ok = withRetry("Sauvegarde", player.Name, function()
		-- Remis à zéro à chaque essai : UpdateAsync peut relancer la fonction.
		written = false
		lockLost = false

		-- Callback UpdateAsync : ne doit jamais céder le pas (pas de task.wait, pas d'appel réseau).
		store:UpdateAsync(key, function(old: any)
			written = false
			lockLost = false

			-- La fiche doit encore nous appartenir (même verrou de session).
			if type(old) ~= "table" or type(old.lock) ~= "table" or old.lock.owner ~= sessionId then
				-- Réponse perdue : notre sauvegarde précédente est peut-être déjà passée
				-- (données déjà écrites et verrou déjà retiré). Dans ce cas, c'est réussi.
				if releaseLock and type(old) == "table" and old.lock == nil and sameData(old.data, newData) then
					written = true
					return nil
				end
				lockLost = true
				return nil -- on annule l'écriture
			end

			old.data = newData
			old.lock = if releaseLock then nil else { owner = sessionId, at = os.time() }
			written = true
			return old
		end)
	end, shouldRetry)

	local saved = ok and written
	-- Perte de verrou uniquement quand UpdateAsync a répondu sans erreur et que son callback
	-- a constaté que la fiche ne porte plus notre verrou. Une simple erreur DataStore
	-- (ok = false) n'est pas une perte de verrou.
	local ownershipLost = ok and lockLost
	if ownershipLost and not written then
		-- Un autre serveur a repris la fiche : on n'écrit pas par-dessus.
		warn(string.format("Sauvegarde annulée pour %s : la fiche n'appartient plus à ce serveur", player.Name))
	end
	-- La session n'est retirée que si ce serveur n'a plus le verrou : sauvegarde finale réussie
	-- (verrou retiré dans le stockage) ou propriété perdue. Après un échec DataStore sans
	-- perte de verrou, la session reste en place pour permettre une nouvelle tentative.
	if (releaseLock and saved) or ownershipLost then
		sessionsByPlayer[player] = nil
	elseif releaseLock then
		-- Échec DataStore de la sauvegarde finale : la session reste en place et devient
		-- reprenable par ce même serveur (jamais par un autre serveur avant expiration).
		session.finalSaveFailed = true
	end
	return saved
end

-- Exécute une sauvegarde pour un joueur en tenant son verrou de sauvegarde.
-- L'instantané (getData) est pris APRÈS avoir obtenu le verrou : il ne peut donc
-- jamais écraser une sauvegarde plus récente avec des données périmées.
-- Les demandes sont numérotées : si une demande plus récente existe déjà (en attente ou
-- traitée), une demande périmée est ignorée. Seule la sauvegarde finale (releaseLock) s'écrit
-- toujours. critical = true (achat, Prestige, départ, arrêt) ignore le contrôle de budget.
local function runExclusiveSave(
	player: Player,
	releaseLock: boolean,
	critical: boolean,
	getData: () -> SaveData?
): boolean
	if not sessionsByPlayer[player] then
		return false
	end
	local isCritical = critical or releaseLock
	if not isCritical and not canUseNonCriticalSave() then
		return false
	end

	nextSaveSequence += 1
	local requestSeq = nextSaveSequence
	latestSaveSequenceByPlayer[player] = requestSeq

	activeSaves += 1
	lockPlayerSave(player)
	local ok, saved = pcall(function()
		if not sessionsByPlayer[player] then
			return false
		end
		if not releaseLock and latestSaveSequenceByPlayer[player] ~= requestSeq then
			return false -- une demande plus récente va écrire (ou a déjà écrit) des données plus fraîches
		end
		local data = getData()
		if data == nil then
			if releaseLock then
				local session = sessionsByPlayer[player]
				sessionsByPlayer[player] = nil
				if session then
					releaseSession(player, session.id) -- pas de données à écrire : on libère seulement le verrou
				end
			end
			return false
		end
		return runSave(player, data, releaseLock, isCritical)
	end)
	unlockPlayerSave(player)
	activeSaves -= 1
	if not ok then
		warn(string.format("Sauvegarde impossible pour %s : %s", player.Name, tostring(saved)))
		return false
	end
	if sessionsByPlayer[player] == nil and latestSaveSequenceByPlayer[player] == requestSeq then
		latestSaveSequenceByPlayer[player] = nil
	end
	return saved == true
end

-- Sauvegarde les données d'un joueur.
-- releaseLock = true quand le joueur part : on retire aussi le verrou de session.
-- critical = true pour les sauvegardes qui ne doivent jamais être reportées (argent dépensé,
-- achat Robux, Prestige, départ) : elles ignorent le contrôle de budget non critique.
-- Renvoie true si la sauvegarde a réussi. Sans fiche chargée, ne sauvegarde rien.
function PlayerStore.save(player: Player, data: SaveData, releaseLock: boolean, critical: boolean?): boolean
	return runExclusiveSave(player, releaseLock, critical == true, function()
		return data
	end)
end

-- Retire le verrou de session sans changer les données.
-- Utile si le joueur part pendant le chargement de sa fiche.
function PlayerStore.release(player: Player)
	local session = sessionsByPlayer[player]
	if not session then
		return
	end
	sessionsByPlayer[player] = nil
	latestSaveSequenceByPlayer[player] = nil
	releaseSession(player, session.id)
end

------------------------------------------------------------------------------
-- Reçus d'achat (Developer Products)
------------------------------------------------------------------------------

-- Vrai si ce joueur a une fiche chargée par ce serveur.
function PlayerStore.hasSession(player: Player): boolean
	return sessionsByPlayer[player] ~= nil
end

-- Vrai si ce PurchaseId a déjà été traité pour ce joueur.
function PlayerStore.hasProcessedPurchase(player: Player, purchaseId: string): boolean
	local session = sessionsByPlayer[player]
	if not session then
		return false
	end
	return session.receipts[purchaseId] ~= nil
end

-- Note un PurchaseId déjà accordé dans la session du joueur (sauvegardé avec la fiche).
-- Renvoie false si le joueur n'a pas de fiche chargée ou si l'identifiant est invalide.
function PlayerStore.markPurchaseProcessed(player: Player, purchaseId: string): boolean
	if typeof(purchaseId) ~= "string" or purchaseId == "" or #purchaseId > MAX_PURCHASE_ID_LENGTH then
		return false
	end
	local session = sessionsByPlayer[player]
	if not session then
		return false
	end
	if session.receipts[purchaseId] == nil then
		session.receipts[purchaseId] = os.time()
		trimReceipts(session.receipts)
	end
	return true
end

------------------------------------------------------------------------------
-- Sauvegarde automatique et arrêt du serveur
------------------------------------------------------------------------------

-- Lance la sauvegarde automatique périodique (3 minutes par défaut ; 180 s).
-- getSnapshot(player) doit renvoyer les données du joueur, ou nil s'il ne faut pas sauvegarder.
-- Les sauvegardes automatiques sont non critiques : elles sont reportées si le budget DataStore
-- du serveur est bas. L'instantané est pris sous le verrou du joueur (données fraîches).
function PlayerStore.startAutoSave(getSnapshot: SnapshotProvider, intervalSeconds: number?): ()
	local interval =
		math.clamp(intervalSeconds or AUTOSAVE_INTERVAL_SECONDS, MIN_AUTOSAVE_SECONDS, MAX_AUTOSAVE_SECONDS)
	task.spawn(function()
		while true do
			task.wait(interval)

			-- 1. Copier la liste des joueurs chargés (elle peut changer pendant les attentes).
			local players: { Player } = {}
			for player in sessionsByPlayer do
				table.insert(players, player)
			end

			-- 2. Sauvegarder chaque joueur ; l'instantané est pris sous son verrou.
			for _, player in players do
				runExclusiveSave(player, false, false, function()
					return getSnapshot(player)
				end)
			end
		end
	end)
end

-- Sauvegarde tous les joueurs encore présents quand le serveur s'arrête, puis attend
-- la fin des sauvegardes (celles lancées ici et celles d'un départ en cours).
-- Les instantanés sont pris tout de suite, avant toute attente, pour que l'état du jeu
-- ne soit pas perdu si les services se vident pendant l'arrêt.
function PlayerStore.bindToClose(getSnapshot: SnapshotProvider): ()
	game:BindToClose(function()
		-- 1. Copier la liste des joueurs et prendre leur instantané avant toute attente.
		-- Un instantané nil (profil déjà déchargé) libère seulement le verrou de session.
		local toSave: { { player: Player, data: SaveData? } } = {}
		for player in sessionsByPlayer do
			table.insert(toSave, { player = player, data = getSnapshot(player) })
		end

		-- 2. Sauvegarder chaque joueur en parallèle (libère aussi son verrou de session).
		local remaining = #toSave
		for _, item in toSave do
			task.spawn(function()
				runExclusiveSave(item.player, true, true, function()
					return item.data
				end)
				remaining -= 1
			end)
		end

		-- 3. Attendre la fin, sans dépasser la limite de Roblox (30 secondes au total).
		local deadline = os.clock() + SHUTDOWN_TIMEOUT_SECONDS
		while (remaining > 0 or activeSaves > 0) and os.clock() < deadline do
			task.wait(0.05)
		end
		if remaining > 0 or activeSaves > 0 then
			warn(
				string.format(
					"Arrêt du serveur : %d sauvegarde(s) encore en cours à la limite de %d s",
					remaining,
					SHUTDOWN_TIMEOUT_SECONDS
				)
			)
		end
	end)
end

return PlayerStore
