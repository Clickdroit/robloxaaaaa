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
local DATA_VERSION = 2 -- version de la fiche (utile pour la modifier plus tard)
local LOCK_LEASE_SECONDS = 600 -- durée de vie du verrou (10 min) ; renouvelé à chaque sauvegarde
local MAX_ATTEMPTS = 3 -- nombre d'essais en cas d'erreur réseau

local store = DataStoreService:GetDataStore(STORE_NAME)

-- Pour chaque joueur connecté : l'identifiant de sa session (le propriétaire du verrou).
local sessionByPlayer: { [Player]: string } = {}

-- Les données d'un joueur.
export type PlayerData = {
	version: number,
	money: number, -- argent du joueur (entier >= 0)
	upgrades: {
		oven: number, -- niveau du four (entier >= 1)
		counter: number, -- niveau du comptoir (entier >= 1)
		display: number, -- niveau du présentoir (entier >= 1)
	},
}

local PlayerStore = {}

------------------------------------------------------------------------------
-- Petites fonctions
------------------------------------------------------------------------------

-- Clé de la fiche d'un joueur (toujours le UserId, jamais le pseudo).
local function getKey(player: Player): string
	return "Player_" .. player.UserId
end

-- Lit un niveau entier borné ; sinon renvoie le défaut.
local function sanitizeLevel(raw: any, default: number, max: number): number
	if type(raw) == "number" and raw >= 1 and raw < math.huge then
		return math.min(math.floor(raw), max)
	end
	return default
end

-- Vérifie les données chargées et renvoie une fiche complète et sûre (version 2).
-- Une fiche version 1 (sans "upgrades") garde son niveau de four dans upgrades.oven,
-- avec counter = 1 et display = 1.
local function sanitize(raw: any): PlayerData
	local money = 0
	local oven = 1
	local counter = 1
	local display = 1

	if type(raw) == "table" then
		-- `v >= 0` est faux pour NaN ; `v < math.huge` écarte l'infini.
		if type(raw.money) == "number" and raw.money >= 0 and raw.money < math.huge then
			money = math.min(math.floor(raw.money), Config.MAX_MONEY)
		end

		if type(raw.upgrades) == "table" and raw.upgrades.oven ~= nil then
			oven = sanitizeLevel(raw.upgrades.oven, 1, Config.MAX_OVEN_LEVEL)
		else
			-- Ancienne fiche version 1 : le niveau du four était dans "level".
			oven = sanitizeLevel(raw.level, 1, Config.MAX_OVEN_LEVEL)
		end

		if type(raw.upgrades) == "table" then
			counter = sanitizeLevel(raw.upgrades.counter, 1, Config.COUNTER_MAX_LEVEL)
			display = sanitizeLevel(raw.upgrades.display, 1, Config.DISPLAY_MAX_LEVEL)
		end
	end

	return {
		version = DATA_VERSION,
		money = money,
		upgrades = { oven = oven, counter = counter, display = display },
	}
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
