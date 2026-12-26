--!strict
--[[
	PlayerStore (module serveur)
	Garde l'argent, les améliorations, employés, recettes, reçus d'achat, rétention, statistiques,
	avis, prestige et (depuis la v7) constructions, zones et contrats de lancement de chaque joueur
	dans le stockage de Roblox (DataStore). Chaque joueur a une seule fiche, toujours rangée sous
	la clé stable "Player_" .. UserId (jamais le pseudo). Aucune compression manuelle (Roblox
	compresse déjà chaque valeur automatiquement).

	Format de la fiche v7 (voir SaveSchema pour le détail du schéma et du nettoyage) :
	{
		data = { version = 7, money, upgrades, employees, recipes, receipts, daily, quests,
			stats, reviews, prestige }, -- champs compatibles avec l'ancien format v6
		v7 = { schema = 1, constructions, zones, startup }, -- champs de la refonte
		lock = { owner = sessionId, at = os.time() },
	}
	Les champs v7 sont dans une clé de premier niveau (record.v7) : l'ancienne version du jeu
	(v6) ne connaît que record.data et conserve les autres clés de l'enregistrement. Elle ne peut
	donc pas effacer silencieusement les constructions, zones et contrats. Une fiche d'un schéma
	plus récent (data.version > 7 ou v7.schema > 1) est refusée (motif "schema").

	Migration des anciennes fiches (v1 à v6) — priorité absolue :
	1. UpdateAsync pose le verrou de session SANS modifier les anciennes données.
	2. La sauvegarde de secours "Player_<UserId>_v6_backup" est créée sur la clé dédiée si elle
	   n'existe pas, sinon vérifiée. Elle n'est JAMAIS écrasée (UpdateAsync ne réécrit que si la
	   clé est vide) et son intégrité est vérifiée par empreinte (SaveSchema.verifyBackup).
	   Échec de copie ou copie illisible : la migration est refusée (motif "backup"), le verrou
	   est libéré et la fiche ancienne reste intacte.
	3. UpdateAsync (sous notre verrou) écrit record.data (v6 nettoyé, version 7) et record.v7.
	   Échec : le verrou est libéré, la fiche ancienne reste intacte (motif "datastore").
	Toute fiche existante sans bloc v7 valide est traitée comme ancienne, même si ses données
	sont illisibles (la copie de secours conserve alors la fiche brute).

	Règles de fiabilité (inchangées) :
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
local SaveSchema = require(script.Parent:WaitForChild("SaveSchema"))
local SaveMigration = require(script.Parent:WaitForChild("SaveMigration"))

local STORE_NAME = "PizzeriaTycoon" -- nom du stockage (ne pas changer si des joueurs ont déjà joué)
local BACKUP_KEY_SUFFIX = "_v6_backup" -- sauvegarde de secours avant la première migration v7

--[[
	Prestige : ce qui est réinitialisé et ce qui est conservé (décidé par TycoonServer).
	- Réinitialisé : money, upgrades, employees, recipes (la pizzeria actuelle repart de zéro).
	- Conservé : prestige (rebirths, stars, perks), daily, quests, stats, reviews, receipts,
	  et depuis la v7 les constructions, zones et contrats de lancement.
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
local MAX_PURCHASE_ID_LENGTH = SaveSchema.MAX_PURCHASE_ID_LENGTH

local store = DataStoreService:GetDataStore(STORE_NAME)
local deps = SaveSchema.buildDeps(Config, ServerConfig)

-- Les données d'une fiche (types définis par SaveSchema, ré-exportés pour les autres services).
export type Upgrades = SaveSchema.Upgrades
export type Employees = SaveSchema.Employees

-- PurchaseId déjà traités -> heure du traitement (pour ne jamais accorder deux fois un achat).
export type Receipts = SaveSchema.Receipts

-- Récompense quotidienne : dernier jour réclamé et horodatage UTC (os.time) du jour de la réclamation.
export type DailyData = SaveSchema.DailyData

-- Quêtes du jour : jour UTC des quêtes et progression / réclamations par identifiant de quête.
export type QuestData = SaveSchema.QuestData

-- Statistiques de la pizzeria pour le classement du serveur.
export type Stats = SaveSchema.Stats

-- Avis récents laissés par le joueur : "UserId" de la pizzeria -> horodatage UTC du dernier avis.
export type ReviewHistory = SaveSchema.ReviewHistory

-- Prestige du joueur : conservé à chaque Rebirth (jamais réinitialisé par le prestige).
export type PrestigeData = SaveSchema.PrestigeData

-- Fiche complète d'un joueur (champs v6 + constructions, zones et contrats de lancement v7).
export type PlayerData = SaveSchema.PlayerData

-- Ce que le serveur de jeu fournit pour sauvegarder (version et reçus sont gérés ici).
export type SaveData = SaveSchema.SaveData

export type SnapshotProvider = (Player) -> SaveData?

-- Raison d'un échec de chargement :
-- "lock"      : verrou encore actif après l'attente bornée (secondes restantes renvoyées) ;
-- "datastore" : erreur DataStore après 3 essais (ou échec d'écriture de la migration) ;
-- "cancelled" : le joueur a quitté la partie pendant le chargement (aucun verrou laissé) ;
-- "backup"    : sauvegarde de secours absente, illisible ou non vérifiable (fiche intacte) ;
-- "schema"    : fiche créée par une version plus récente du jeu (refusée sans écriture).
export type LoadFailureReason = "lock" | "datastore" | "cancelled" | "backup" | "schema"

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

-- Clé de la sauvegarde de secours créée avant la première migration v7.
local function getBackupKey(player: Player): string
	return getKey(player) .. BACKUP_KEY_SUFFIX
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

-- Adaptateur et options de SaveMigration (sauvegarde de secours + écriture de la migration).
local migrationStore: SaveMigration.Store = {
	update = function(key: string, transform: (any) -> any): any
		return store:UpdateAsync(key, transform)
	end,
}

local function makeMigrationOptions(playerName: string): SaveMigration.Options
	return {
		maxAttempts = MAX_ATTEMPTS,
		sleep = function(attempt: number)
			task.wait(getRetryDelay(attempt))
		end,
		log = function(message: string)
			warn(message)
		end,
		now = function(): number
			return os.time()
		end,
		label = playerName,
	}
end

-- Charge la fiche d'un joueur et pose le verrou de session.
-- Renvoie (true, données) si ça a marché.
-- En cas d'échec, renvoie (false, nil, raison) :
--   "lock"      : la fiche est encore tenue par une autre session après l'attente bornée
--                 (le nombre de secondes restantes est donné en 4e valeur) ;
--   "datastore" : erreur DataStore après 3 essais (ou échec d'écriture de la migration) ;
--   "cancelled" : le joueur a quitté la partie pendant le chargement (aucun verrou laissé) ;
--   "backup"    : la sauvegarde de secours n'a pas pu être créée ou vérifiée avant la migration
--                 (la fiche ancienne reste intacte, aucune donnée n'est modifiée) ;
--   "schema"    : la fiche a été créée par une version plus récente du jeu (refusée, non écrite).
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
			return false, nil, "cancelled", nil
		end

		-- Résultat d'un essai (ou de ses 3 tentatives en cas d'erreur DataStore).
		local loaded: PlayerData? = nil
		local lockRemaining = 0
		local reclaimedPlayer: Player? = nil
		local reclaimedSessionId: string? = nil
		local legacyPending = false
		local legacyData: any = nil
		local legacyVersion = 0
		local refusedFuture = false
		local callSucceeded = false

		for attempt = 1, MAX_ATTEMPTS do
			-- Remis à zéro à chaque tentative : UpdateAsync peut relancer la fonction.
			loaded = nil
			lockRemaining = 0
			reclaimedPlayer = nil
			reclaimedSessionId = nil
			legacyPending = false
			legacyData = nil
			legacyVersion = 0
			refusedFuture = false

			local ok, err = pcall(function()
				store:UpdateAsync(key, function(old: any)
					-- Remis à zéro à chaque appel : UpdateAsync peut relancer la fonction.
					loaded = nil
					lockRemaining = 0
					reclaimedPlayer = nil
					reclaimedSessionId = nil
					legacyPending = false
					legacyData = nil
					legacyVersion = 0
					refusedFuture = false

					-- Joueur parti pendant l'attente : on annule l'écriture (aucun verrou posé).
					if hasLeft() then
						return nil
					end

					local now = os.time()

					-- Fiche normale : { data = ..., v7 = ..., lock = ... }. Une fiche très ancienne
					-- enregistrée sans enveloppe (champs money/level à la racine) ou une valeur
					-- brute inattendue (non-table) est enveloppée dans record.data : la valeur
					-- brute est ainsi conservée dans la sauvegarde de secours.
					local record: any
					if type(old) ~= "table" then
						record = if old ~= nil then { data = old } else {}
					elseif old.data == nil and (old.money ~= nil or old.upgrades ~= nil or old.level ~= nil) then
						record = { data = old }
					else
						record = old
					end

					-- Fiche d'une version plus récente du jeu : refus sans aucune écriture.
					if SaveSchema.isFutureRecord(record.data, record.v7) then
						refusedFuture = true
						return nil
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

					-- Fiche existante sans bloc v7 valide : fiche ancienne à sauvegarder puis migrer.
					-- On pose seulement le verrou ; les anciennes données restent intactes ici.
					if old ~= nil and not SaveSchema.hasValidV7Block(record.v7) then
						record.lock = { owner = sessionId, at = now }
						legacyPending = true
						legacyData = record.data
						legacyVersion = if type(record.data) == "table"
								and type(record.data.version) == "number"
							then record.data.version
							else 0
						return record
					end

					-- Fiche neuve ou fiche v7 : nettoyage et pose du verrou dans le même appel.
					local data = SaveSchema.sanitize(record.data, record.v7, deps, now)
					local base, v7 = SaveSchema.split(data, deps)
					record.data = base
					record.v7 = v7
					record.lock = { owner = sessionId, at = now }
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
			return false, nil, "cancelled", nil
		end
		if not callSucceeded then
			-- Erreur DataStore après 3 essais : jamais traitée comme un verrou expiré.
			return false, nil, "datastore", nil
		end
		if refusedFuture then
			warn(
				string.format(
					"Fiche de %s créée par une version plus récente du jeu : chargement refusé",
					player.Name
				)
			)
			return false, nil, "schema", nil
		end

		local data: PlayerData? = loaded

		if legacyPending then
			-- Fiche ancienne : le verrou est posé, les anciennes données n'ont pas été modifiées.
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
				return false, nil, "cancelled", nil
			end

			-- Étapes 2 et 3 : sauvegarde de secours obligatoire (créée si absente, jamais
			-- écrasée, vérifiée par empreinte) puis migration sous verrou (record.data ancien
			-- devient data + v7). Une copie illisible ou non confirmée refuse la migration
			-- sans toucher à la fiche ancienne.
			local migration = SaveMigration.migrateLegacy({
				store = migrationStore,
				recordKey = key,
				backupKey = getBackupKey(player),
				sessionId = sessionId,
				legacyData = legacyData,
				sourceVersion = legacyVersion,
				schema = SaveSchema,
				deps = deps,
				options = makeMigrationOptions(player.Name),
			})
			if not migration.ok then
				if migration.reason == "backup" then
					if migration.detail == "corrupt" then
						warn(string.format("Sauvegarde de secours de %s illisible : migration refusée", player.Name))
					else
						warn(
							string.format(
								"Sauvegarde de secours de %s non confirmée : migration refusée",
								player.Name
							)
						)
					end
					if not releaseSession(player, sessionId) then
						warn(
							string.format(
								"Verrou de %s non libéré après l'échec de la sauvegarde de secours : il expirera après %d s",
								player.Name,
								LOCK_LEASE_SECONDS
							)
						)
					end
					return false, nil, "backup", nil
				end
				if migration.detail == "lock_lost" then
					warn(
						string.format(
							"Migration de %s interrompue : le verrou de session n'appartient plus à ce serveur",
							player.Name
						)
					)
				elseif not releaseSession(player, sessionId) then
					warn(
						string.format(
							"Verrou de %s non libéré après l'échec de la migration : il expirera après %d s",
							player.Name,
							LOCK_LEASE_SECONDS
						)
					)
				end
				-- La fiche ancienne reste intacte et la sauvegarde de secours est en place.
				return false, nil, "datastore", nil
			end
			data = migration.data :: PlayerData
		end

		if data ~= nil then
			-- Le joueur est-il parti pendant les appels DataStore ? On ne garde pas le verrou :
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
				return false, nil, "cancelled", nil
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
			return true, data, nil, nil
		end

		-- Verrou encore actif : on attend un peu, sans dépasser l'attente maximale.
		if hasLeft() then
			return false, nil, "cancelled", nil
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

	-- Même horodatage pour le nettoyage et la garde « réponse perdue » ci-dessous.
	local now = os.time()
	local newData = SaveSchema.normalizeSaveData(data, deps, now)
	-- Copie des reçus prise au début de la sauvegarde : un achat traité pendant l'attente
	-- réseau ne sera jamais enregistré avec un ancien montant d'argent.
	newData.receipts = table.clone(session.receipts)
	local base, v7 = SaveSchema.split(newData, deps)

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

			-- Fiche d'une version plus récente : on refuse de l'écraser.
			if type(old) == "table" and SaveSchema.isFutureRecord(old.data, old.v7) then
				lockLost = true
				return nil
			end

			-- La fiche doit encore nous appartenir (même verrou de session).
			if type(old) ~= "table" or type(old.lock) ~= "table" or old.lock.owner ~= sessionId then
				-- Réponse perdue : notre sauvegarde précédente est peut-être déjà passée
				-- (données déjà écrites et verrou déjà retiré). Dans ce cas, c'est réussi.
				if
					releaseLock
					and type(old) == "table"
					and old.lock == nil
					and SaveSchema.samePlayerData(old.data, old.v7, newData, deps, now)
				then
					written = true
					return nil
				end
				lockLost = true
				return nil -- on annule l'écriture
			end

			-- On remplace les deux blocs de la fiche sans toucher aux autres clés de l'enregistrement.
			old.data = base
			old.v7 = v7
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
		-- Un autre serveur a repris la fiche (ou version plus récente) : on n'écrit pas par-dessus.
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
		SaveSchema.trimReceipts(session.receipts)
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
