--!strict
--[[
	PlayerStore (module serveur)
	Garde l'argent et les trois niveaux d'amélioration de chaque joueur dans le stockage
	de Roblox (DataStore). Chaque joueur a sa propre fiche, rangée sous la clé
	"Player_" .. UserId.

	Pour éviter que deux serveurs écrasent la même fiche (reconnexion rapide, téléportation),
	la fiche porte un verrou de session : quand un serveur charge la fiche, il pose un badge
	(son identifiant de session + l'heure). Lui seul peut ensuite l'écrire, et il retire le
	badge quand le joueur part ou quand la sauvegarde est terminée.
]]

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local STORE_NAME = "PizzeriaTycoon" -- nom du stockage (ne pas changer si des joueurs ont déjà joué)
local DATA_VERSION = 3 -- version de la fiche (utile pour la modifier plus tard)
local LOCK_LEASE_SECONDS = 600 -- durée de vie du verrou (10 min) ; renouvelé à chaque sauvegarde
local MAX_ATTEMPTS = 3 -- nombre d'essais en cas d'erreur réseau
local MAX_TIMESTAMP = 10_000_000_000 -- plafond de sécurité pour un horodatage (os.time())
local MAX_QUEST_DAY = 1_000_000_000

local store = DataStoreService:GetDataStore(STORE_NAME)

-- Pour chaque joueur connecté : l'identifiant de sa session (le propriétaire du verrou).
local sessionByPlayer: { [Player]: string } = {}

-- Récompense quotidienne et boosts temporaires.
export type DailyData = {
	lastClaimAt: number, -- horodatage UTC de la dernière réclamation (0 = jamais)
	streak: number, -- jour de la série (1 à 7, 0 = aucune série)
	cookBoost: number, -- multiplicateur de cuisson actif (1 = aucun)
	cookBoostUntil: number, -- fin du boost de cuisson (horodatage UTC)
	tipBoost: number, -- multiplicateur de pourboires actif (1 = aucun)
	tipBoostUntil: number, -- fin du bonus de pourboires (horodatage UTC)
}

-- Une quête quotidienne (progression et récompense réclamée).
export type QuestEntry = {
	progress: number,
	claimed: boolean,
}

export type QuestsData = {
	day: number, -- jour UTC des quêtes (0 = jamais générées)
	entries: { QuestEntry }, -- toujours 3 entrées
}

-- Note moyenne d'une parcelle.
export type RatingData = {
	sum: number,
	count: number,
}

-- Les données d'un joueur (version 3).
export type PlayerData = {
	version: number,
	money: number, -- argent du joueur (entier >= 0)
	upgrades: {
		oven: number, -- niveau du four (entier >= 1)
		counter: number, -- niveau du comptoir (entier >= 1)
		display: number, -- niveau du présentoir (entier >= 1)
	},
	revenue: number, -- chiffre d'affaires total (ventes + pourboires)
	rating: RatingData, -- somme des étoiles et nombre d'avis
	daily: DailyData,
	quests: QuestsData,
	reviewsGiven: { [string]: number }, -- UserId du propriétaire -> horodatage du dernier avis
}

local PlayerStore = {}

------------------------------------------------------------------------------
-- Petites fonctions
------------------------------------------------------------------------------

-- Clé de la fiche d'un joueur (toujours le UserId, jamais le pseudo).
local function getKey(player: Player): string
	return "Player_" .. player.UserId
end

-- Lit un entier borné ; sinon renvoie le défaut.
local function sanitizeInt(raw: any, default: number, min: number, max: number): number
	if type(raw) == "number" and raw >= min and raw < math.huge then
		return math.min(math.floor(raw), max)
	end
	return default
end

-- Lit un nombre borné (sans arrondi) ; sinon renvoie le défaut.
local function sanitizeNumber(raw: any, default: number, min: number, max: number): number
	if type(raw) == "number" and raw >= min and raw < math.huge then
		return math.min(raw, max)
	end
	return default
end

local function sanitizeDaily(raw: any): DailyData
	local lastClaimAt = 0
	local streak = 0
	local cookBoost = 1
	local cookBoostUntil = 0
	local tipBoost = 1
	local tipBoostUntil = 0
	if type(raw) == "table" then
		lastClaimAt = sanitizeInt(raw.lastClaimAt, 0, 0, MAX_TIMESTAMP)
		streak = sanitizeInt(raw.streak, 0, 0, #Config.DAILY_REWARDS)
		cookBoost = sanitizeNumber(raw.cookBoost, 1, 1, Config.DAILY_BOOST_MAX)
		cookBoostUntil = sanitizeInt(raw.cookBoostUntil, 0, 0, MAX_TIMESTAMP)
		tipBoost = sanitizeNumber(raw.tipBoost, 1, 1, Config.DAILY_BOOST_MAX)
		tipBoostUntil = sanitizeInt(raw.tipBoostUntil, 0, 0, MAX_TIMESTAMP)
	end
	if cookBoostUntil <= 0 then
		cookBoost = 1
	end
	if tipBoostUntil <= 0 then
		tipBoost = 1
	end
	return {
		lastClaimAt = lastClaimAt,
		streak = streak,
		cookBoost = cookBoost,
		cookBoostUntil = cookBoostUntil,
		tipBoost = tipBoost,
		tipBoostUntil = tipBoostUntil,
	}
end

local function sanitizeQuests(raw: any): QuestsData
	local day = 0
	local rawEntries: any = nil
	if type(raw) == "table" then
		day = sanitizeInt(raw.day, 0, 0, MAX_QUEST_DAY)
		rawEntries = if type(raw.entries) == "table" then raw.entries else nil
	end
	local entries: { QuestEntry } = {}
	for index = 1, Config.DAILY_QUEST_COUNT do
		local entry: QuestEntry = { progress = 0, claimed = false }
		if rawEntries then
			local rawEntry = rawEntries[index]
			if type(rawEntry) == "table" then
				entry.progress = sanitizeInt(rawEntry.progress, 0, 0, Config.DAILY_QUEST_MAX_PROGRESS)
				entry.claimed = rawEntry.claimed == true
			end
		end
		entries[index] = entry
	end
	return { day = day, entries = entries }
end

local function sanitizeRating(raw: any): RatingData
	local count = 0
	local sum = 0
	if type(raw) == "table" then
		count = sanitizeInt(raw.count, 0, 0, Config.REVIEW_MAX_COUNT)
		sum = sanitizeInt(raw.sum, 0, 0, Config.REVIEW_MAX_STARS * Config.REVIEW_MAX_COUNT)
		if count <= 0 then
			sum = 0
		else
			sum = math.min(sum, count * Config.REVIEW_MAX_STARS)
		end
	end
	return { sum = sum, count = count }
end

local function sanitizeReviewsGiven(raw: any): { [string]: number }
	local result: { [string]: number } = {}
	if type(raw) ~= "table" then
		return result
	end
	type ReviewItem = { key: string, at: number }
	local items: { ReviewItem } = {}
	for key, value in pairs(raw) do
		local keyText: any = key
		local entryValue: any = value
		if type(keyText) == "string" and #keyText > 0 and #keyText <= 20 and string.match(keyText, "^%d+$") ~= nil then
			local ownerId: any = tonumber(keyText)
			if
				ownerId ~= nil
				and ownerId >= 1
				and ownerId < math.huge
				and ownerId == math.floor(ownerId)
				and type(entryValue) == "number"
				and entryValue >= 0
				and entryValue < math.huge
			then
				table.insert(items, {
					key = tostring(math.floor(ownerId)),
					at = sanitizeInt(entryValue, 0, 0, MAX_TIMESTAMP),
				})
			end
		end
	end
	table.sort(items, function(a: ReviewItem, b: ReviewItem): boolean
		if a.at ~= b.at then
			return a.at > b.at
		end
		return a.key < b.key
	end)
	for index, item in items do
		if index > Config.REVIEW_GIVEN_MAX_ENTRIES then
			break
		end
		if result[item.key] == nil then
			result[item.key] = item.at
		end
	end
	return result
end

-- Vérifie les données chargées et renvoie une fiche complète et sûre (version 3).
-- Une fiche version 1 (sans "upgrades") garde son niveau de four dans upgrades.oven,
-- avec counter = 1 et display = 1. Une fiche version 2 reçoit les valeurs par défaut
-- des nouveaux champs (revenus, note, récompense quotidienne, quêtes, avis donnés).
local function sanitize(raw: any): PlayerData
	local money = 0
	local oven = 1
	local counter = 1
	local display = 1
	local revenue = 0
	local ratingRaw: any = nil
	local dailyRaw: any = nil
	local questsRaw: any = nil
	local reviewsRaw: any = nil

	if type(raw) == "table" then
		money = sanitizeInt(raw.money, 0, 0, Config.MAX_MONEY)

		if type(raw.upgrades) == "table" and raw.upgrades.oven ~= nil then
			oven = sanitizeInt(raw.upgrades.oven, 1, 1, Config.MAX_OVEN_LEVEL)
		else
			-- Ancienne fiche version 1 : le niveau du four était dans "level".
			oven = sanitizeInt(raw.level, 1, 1, Config.MAX_OVEN_LEVEL)
		end

		if type(raw.upgrades) == "table" then
			counter = sanitizeInt(raw.upgrades.counter, 1, 1, Config.COUNTER_MAX_LEVEL)
			display = sanitizeInt(raw.upgrades.display, 1, 1, Config.DISPLAY_MAX_LEVEL)
		end

		revenue = sanitizeInt(raw.revenue, 0, 0, Config.MAX_MONEY)
		ratingRaw = raw.rating
		dailyRaw = raw.daily
		questsRaw = raw.quests
		reviewsRaw = raw.reviewsGiven
	end

	return {
		version = DATA_VERSION,
		money = money,
		upgrades = { oven = oven, counter = counter, display = display },
		revenue = revenue,
		rating = sanitizeRating(ratingRaw),
		daily = sanitizeDaily(dailyRaw),
		quests = sanitizeQuests(questsRaw),
		reviewsGiven = sanitizeReviewsGiven(reviewsRaw),
	}
end

local function sameQuests(a: any, b: QuestsData): boolean
	if type(a) ~= "table" or a.day ~= b.day or type(a.entries) ~= "table" then
		return false
	end
	for index = 1, Config.DAILY_QUEST_COUNT do
		local entryA = a.entries[index]
		local entryB = b.entries[index]
		if type(entryA) ~= "table" or entryA.progress ~= entryB.progress or entryA.claimed ~= entryB.claimed then
			return false
		end
	end
	return true
end

local function sameReviewsGiven(a: any, b: { [string]: number }): boolean
	if type(a) ~= "table" then
		return false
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

-- Les données d'une fiche sont-elles déjà exactement celles qu'on veut écrire ?
local function sameData(a: any, b: PlayerData): boolean
	return type(a) == "table"
		and a.version == b.version
		and a.money == b.money
		and type(a.upgrades) == "table"
		and a.upgrades.oven == b.upgrades.oven
		and a.upgrades.counter == b.upgrades.counter
		and a.upgrades.display == b.upgrades.display
		and a.revenue == b.revenue
		and type(a.rating) == "table"
		and a.rating.sum == b.rating.sum
		and a.rating.count == b.rating.count
		and type(a.daily) == "table"
		and a.daily.lastClaimAt == b.daily.lastClaimAt
		and a.daily.streak == b.daily.streak
		and a.daily.cookBoost == b.daily.cookBoost
		and a.daily.cookBoostUntil == b.daily.cookBoostUntil
		and a.daily.tipBoost == b.daily.tipBoost
		and a.daily.tipBoostUntil == b.daily.tipBoostUntil
		and sameQuests(a.quests, b.quests)
		and sameReviewsGiven(a.reviewsGiven, b.reviewsGiven)
end

-- Attend un peu avant de réessayer (1 s après l'essai 1, 2 s après l'essai 2).
local function waitBeforeRetry(attempt: number)
	if attempt < MAX_ATTEMPTS then
		task.wait(attempt)
	end
end

------------------------------------------------------------------------------
-- Charger et sauvegarder
------------------------------------------------------------------------------

-- Charge la fiche d'un joueur et pose le verrou de session.
-- Renvoie (true, données) si ça a marché, (false, nil) sinon.
-- En cas d'échec, l'appelant ne doit PAS sauvegarder (pour ne pas écraser les vraies données).
function PlayerStore.load(player: Player): (boolean, PlayerData?)
	local key = getKey(player)
	local sessionId = HttpService:GenerateGUID(false)

	for attempt = 1, MAX_ATTEMPTS do
		local claimed = false
		local loaded: PlayerData? = nil

		local ok, err = pcall(function()
			store:UpdateAsync(key, function(old: any)
				-- Remis à zéro à chaque appel : UpdateAsync peut relancer la fonction.
				claimed = false
				loaded = nil
				local now = os.time()

				local record = if type(old) == "table" then old else {}
				local lock = record.lock

				-- Un autre serveur (ou une ancienne session) tient-il la fiche ?
				if
					type(lock) == "table"
					and lock.owner ~= sessionId
					and type(lock.at) == "number"
					and now - lock.at < LOCK_LEASE_SECONDS
				then
					return nil -- on annule l'écriture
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

		if ok and claimed then
			sessionByPlayer[player] = sessionId
			return true, loaded
		end

		if not ok then
			warn(
				string.format(
					"Chargement impossible pour %s (essai %d/%d) : %s",
					player.Name,
					attempt,
					MAX_ATTEMPTS,
					tostring(err)
				)
			)
		else
			warn(
				string.format(
					"Fiche de %s déjà utilisée par un autre serveur (essai %d/%d)",
					player.Name,
					attempt,
					MAX_ATTEMPTS
				)
			)
		end

		waitBeforeRetry(attempt)
	end

	return false, nil
end

-- Sauvegarde les données d'un joueur (argent et trois niveaux).
-- releaseLock = true quand le joueur part : on retire aussi le verrou de session.
-- Renvoie true si la sauvegarde a réussi.
function PlayerStore.save(player: Player, data: PlayerData, releaseLock: boolean): boolean
	local sessionId = sessionByPlayer[player]
	if not sessionId then
		-- Aucune fiche chargée par ce serveur : on ne sauvegarde rien.
		return false
	end

	local key = getKey(player)
	local newData = sanitize(data)
	local saved = false

	for attempt = 1, MAX_ATTEMPTS do
		local written = false
		local lockLost = false

		local ok, err = pcall(function()
			store:UpdateAsync(key, function(old: any)
				-- Remis à zéro à chaque appel : UpdateAsync peut relancer la fonction.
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
		end)

		if ok and written then
			saved = true
			break
		end

		if ok and lockLost then
			-- Un autre serveur a repris la fiche : on n'écrit pas par-dessus.
			warn(string.format("Sauvegarde annulée pour %s : la fiche n'appartient plus à ce serveur", player.Name))
			break
		end

		if not ok then
			warn(
				string.format(
					"Sauvegarde impossible pour %s (essai %d/%d) : %s",
					player.Name,
					attempt,
					MAX_ATTEMPTS,
					tostring(err)
				)
			)
			waitBeforeRetry(attempt)
		end
	end

	if releaseLock then
		sessionByPlayer[player] = nil
	end

	return saved
end

-- Retire le verrou de session sans changer les données.
-- Utile si le joueur part pendant le chargement de sa fiche.
function PlayerStore.release(player: Player)
	local sessionId = sessionByPlayer[player]
	if not sessionId then
		return
	end
	sessionByPlayer[player] = nil

	local key = getKey(player)
	local ok, err = pcall(function()
		store:UpdateAsync(key, function(old: any)
			if type(old) ~= "table" or type(old.lock) ~= "table" or old.lock.owner ~= sessionId then
				return nil
			end
			old.lock = nil
			return old
		end)
	end)

	if not ok then
		warn(string.format("Libération du verrou impossible pour %s : %s", player.Name, tostring(err)))
	end
end

return PlayerStore
