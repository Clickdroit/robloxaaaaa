--!strict
--[[
	SaveMigration (module serveur, pur Luau : aucune API Roblox)
	Orchestration testable de la migration d'une fiche ancienne (v1 à v6) vers la v7 :
	- étape 2 : sauvegarde de secours dédiée (créée si absente, jamais écrasée, vérifiée
	  par empreinte ; une copie illisible ou une erreur d'écriture refuse la migration) ;
	- étape 3 : écriture de la fiche migrée (record.data + record.v7) sous le verrou de
	  session posé par PlayerStore.

	Le stockage est un adaptateur minimal de DataStore.UpdateAsync :
	  store.update(key, transform) -> valeur stockée après l'appel (une fonction qui renvoie
	  nil n'écrit rien) ; en cas d'erreur réseau, update lève une erreur.
	Ainsi la même orchestration tourne sur le vrai DataStore (PlayerStore) et sur un stockage
	en mémoire dans les tests Lune.
]]

export type Store = {
	update: (key: string, transform: (old: any) -> any) -> any,
}

export type Options = {
	maxAttempts: number, -- nombre d'essais en cas d'erreur de stockage
	sleep: (attempt: number) -> (), -- attente avant un nouvel essai (reçoit le numéro d'essai)
	log: (message: string) -> (), -- avertissement (warn en production)
	now: () -> number, -- horodatage (os.time en production)
	label: string, -- nom du joueur (messages de journal)
}

export type MigrationResult = {
	ok: boolean,
	data: any?, -- fiche v7 migrée et nettoyée (si ok)
	reason: string?, -- "backup" (copie de secours impossible) ou "datastore" (écriture impossible ou verrou perdu)
	detail: string?, -- "corrupt" | "unconfirmed" | "write_failed" | "lock_lost"
}

export type MigrateParams = {
	store: Store,
	recordKey: string,
	backupKey: string,
	sessionId: string,
	legacyData: any, -- copie brute de record.data avant migration (pour la sauvegarde de secours)
	sourceVersion: number, -- version lue dans la fiche ancienne (0 si illisible)
	schema: any, -- module SaveSchema (backupAction, makeBackup, verifyBackup, sanitize, split)
	deps: any, -- limites construites par SaveSchema.buildDeps
	options: Options,
}

local SaveMigration = {}

-- Exécute une opération de stockage avec jusqu'à options.maxAttempts essais.
-- Renvoie true si l'opération a réussi sans lever d'erreur.
local function withRetry(options: Options, operationName: string, operation: () -> ()): boolean
	for attempt = 1, options.maxAttempts do
		local ok, err = pcall(operation)
		if ok then
			return true
		end
		options.log(
			string.format(
				"%s impossible pour %s (essai %d/%d) : %s",
				operationName,
				options.label,
				attempt,
				options.maxAttempts,
				tostring(err)
			)
		)
		if attempt < options.maxAttempts then
			options.sleep(attempt)
		end
	end
	return false
end

-- Vérifie ou crée la sauvegarde de secours (clé dédiée), sans jamais écraser une copie existante.
-- - Aucune copie : elle est créée à partir de la fiche brute, puis vérifiée par son empreinte.
-- - Copie existante valide : elle est conservée telle quelle (aucune écriture) et vérifiée.
-- - Copie existante illisible : la migration est refusée sans l'écraser.
-- Renvoie (true, "ok") si une copie complète et intacte est en place, sinon (false, détail).
function SaveMigration.ensureBackup(
	store: Store,
	backupKey: string,
	schema: any,
	legacyData: any,
	sourceVersion: number,
	options: Options
): (boolean, string)
	local corrupt = false
	local verified = false
	local ok = withRetry(options, "Sauvegarde de secours", function()
		corrupt = false
		verified = false
		local storedBackup: any = nil
		store.update(backupKey, function(old: any)
			-- Remis à zéro à chaque appel : le stockage peut relancer la fonction.
			corrupt = false
			verified = false
			storedBackup = nil
			local action = schema.backupAction(old)
			if action == "corrupt" then
				corrupt = true
				return nil -- copie illisible : on ne l'écrase pas
			elseif action == "keep" then
				storedBackup = old
				return nil -- copie existante : on n'y touche jamais
			end
			local backup = schema.makeBackup(legacyData, sourceVersion, options.now())
			storedBackup = backup
			return backup
		end)
		-- La valeur stockée (créée ou conservée) est vérifiée par son empreinte.
		verified = schema.verifyBackup(storedBackup)
	end)
	if corrupt then
		return false, "corrupt"
	end
	if not ok or not verified then
		return false, "unconfirmed"
	end
	return true, "ok"
end

-- Exécute les étapes 2 et 3 de la migration d'une fiche ancienne. Le verrou de session
-- (sessionId) doit déjà être posé par l'appelant. La fiche n'est jamais touchée si la
-- sauvegarde de secours n'est pas confirmée intacte.
function SaveMigration.migrateLegacy(params: MigrateParams): MigrationResult
	local options = params.options
	local schema = params.schema
	local backupOk, backupDetail = SaveMigration.ensureBackup(
		params.store,
		params.backupKey,
		schema,
		params.legacyData,
		params.sourceVersion,
		options
	)
	if not backupOk then
		return { ok = false, reason = "backup", detail = backupDetail }
	end

	local migrated: any = nil
	local lockLost = false
	local ok = withRetry(options, "Migration de la fiche", function()
		migrated = nil
		lockLost = false
		params.store.update(params.recordKey, function(old: any)
			-- Remis à zéro à chaque appel : le stockage peut relancer la fonction.
			migrated = nil
			lockLost = false
			-- La fiche doit toujours porter notre verrou de session.
			if type(old) ~= "table" or type(old.lock) ~= "table" or old.lock.owner ~= params.sessionId then
				lockLost = true
				return nil
			end
			-- Fiche ancienne : nettoyage en mode legacy (idempotent si l'écriture a réussi
			-- mais que la réponse s'est perdue).
			local migratedData = schema.sanitize(old.data, nil, params.deps, options.now())
			local base, v7 = schema.split(migratedData, params.deps)
			old.data = base
			old.v7 = v7
			old.lock = { owner = params.sessionId, at = options.now() }
			migrated = migratedData
			return old
		end)
	end)
	if lockLost then
		return { ok = false, reason = "datastore", detail = "lock_lost" }
	end
	if not ok or migrated == nil then
		return { ok = false, reason = "datastore", detail = "write_failed" }
	end
	return { ok = true, data = migrated }
end

return SaveMigration
