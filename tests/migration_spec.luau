--!strict
--[[
	Tests de l'orchestration de la migration (SaveMigration) sur un stockage en mémoire qui
	imite DataStore.UpdateAsync :
	- copie de secours créée puis fiche migrée (record.data + record.v7) sous verrou ;
	- copie de secours existante valide : jamais réécrite (aucune écriture) ;
	- copie existante illisible : migration refusée sans écrasement ni écriture v7 ;
	- échec d'écriture (copie ou migration) : refus, fiche ancienne intacte, copie conservée ;
	- réponse perdue puis nouvel essai : la copie créée est conservée, la migration aboutit ;
	- verrou perdu : aucune écriture de la fiche ;
	- donnée brute non-table : conservée telle quelle dans la copie de secours ;
	- fiche ancienne invalide : copie brute intégrale, fiche migrée nettoyée.
]]

local Assert = require("./assert")
local Fixtures = require("./fixtures")
local SaveSchema = Fixtures.SaveSchema
local SaveMigration = require("../src/ServerScriptService/SaveMigration")
local Constructions = Fixtures.Constructions
local Startup = Fixtures.Startup

local clone = Fixtures.clone
local NOW = Fixtures.NOW
local MIGRATION_NOW = NOW + 120

local RECORD_KEY = "Player_42"
local BACKUP_KEY = "Player_42_v6_backup"
local SESSION = "session-1"

-- Fiche ancienne v6 brute (telle qu'écrite par l'ancienne version du jeu).
local function legacyV6(): any
	return {
		version = 6,
		money = 250,
		upgrades = { oven = 4, counter = 2, display = 1, ovenSpeed = 2, terrace = 1, tips = 1 },
		employees = { chef = 1, serveur = 0 },
		recipes = { Margherita = true, Pepperoni = true },
		receipts = { ["achat-1"] = NOW - 500 },
		daily = { lastClaimAt = NOW - 3600, day = 3 },
		quests = { day = 1, progress = { serve_3 = 2 }, claimed = {} },
		stats = { revenue = 1234, ratingSum = 10, ratingCount = 2 },
		reviews = { ["99"] = NOW - 100 },
		prestige = { rebirths = 1, stars = 30, perks = { employeeSpeed = 1 } },
	}
end

-- Stockage en mémoire qui imite DataStore.UpdateAsync :
-- - la fonction reçoit une copie de la valeur stockée et travaille dessus ;
-- - renvoyer nil n'écrit rien ; renvoyer une valeur l'écrit et la renvoie ;
-- - failBefore / failAfterWrite simulent des pannes (avant écriture / réponse perdue).
export type FakeStore = {
	records: { [string]: any },
	updateCounts: { [string]: number },
	writeCounts: { [string]: number },
	failBefore: { [string]: number },
	failAfterWrite: { [string]: number },
	update: (key: string, transform: (old: any) -> any) -> any,
}

local function newFakeStore(initial: { [string]: any }): FakeStore
	local fake: FakeStore
	fake = {
		records = {},
		updateCounts = {},
		writeCounts = {},
		failBefore = {},
		failAfterWrite = {},
		-- Appelé en style point : fake.update(key, transform), comme SaveMigration.Store.
		update = function(key: string, transform: (old: any) -> any): any
			fake.updateCounts[key] = (fake.updateCounts[key] or 0) + 1
			local before = fake.failBefore[key]
			if before ~= nil and before > 0 then
				fake.failBefore[key] = before - 1
				error("panne simulée avant écriture (" .. key .. ")", 0)
			end
			local old = if fake.records[key] == nil then nil else clone(fake.records[key])
			local newValue = transform(old)
			if newValue ~= nil then
				fake.records[key] = clone(newValue)
				fake.writeCounts[key] = (fake.writeCounts[key] or 0) + 1
			end
			local afterWrite = fake.failAfterWrite[key]
			if afterWrite ~= nil and afterWrite > 0 then
				fake.failAfterWrite[key] = afterWrite - 1
				error("réponse perdue simulée après écriture (" .. key .. ")", 0)
			end
			if newValue ~= nil then
				return clone(newValue)
			end
			local stored = fake.records[key]
			return if stored == nil then nil else clone(stored)
		end,
	}
	for key, value in initial do
		fake.records[key] = clone(value)
	end
	return fake
end

type Context = {
	fake: FakeStore,
	options: SaveMigration.Options,
	logs: { string },
	sleeps: { number },
	legacyData: any,
}

-- Prépare une fiche ancienne sous verrou (verrou déjà posé par l'étape 1 de PlayerStore).
local function makeContext(recordOverride: any?): Context
	local record = recordOverride
	if record == nil then
		record = {
			data = legacyV6(),
			lock = { owner = SESSION, at = NOW },
		}
	end
	local fake = newFakeStore({ [RECORD_KEY] = record })
	local logs: { string } = {}
	local sleeps: { number } = {}
	local options: SaveMigration.Options = {
		maxAttempts = 3,
		sleep = function(attempt: number)
			table.insert(sleeps, attempt)
		end,
		log = function(message: string)
			table.insert(logs, message)
		end,
		now = function(): number
			return MIGRATION_NOW
		end,
		label = "Joueur42",
	}
	return { fake = fake, options = options, logs = logs, sleeps = sleeps, legacyData = record.data }
end

local function migrate(ctx: Context): SaveMigration.MigrationResult
	local legacyData = ctx.legacyData
	local sourceVersion = 0
	if type(legacyData) == "table" and type(legacyData.version) == "number" then
		sourceVersion = legacyData.version
	end
	return SaveMigration.migrateLegacy({
		store = ctx.fake,
		recordKey = RECORD_KEY,
		backupKey = BACKUP_KEY,
		sessionId = SESSION,
		legacyData = legacyData,
		sourceVersion = sourceVersion,
		schema = SaveSchema,
		deps = Fixtures.deps,
		options = ctx.options,
	})
end

local function isLegacyOwned(id: string): boolean
	for _, legacyId in Constructions.LEGACY_V1_OWNED do
		if legacyId == id then
			return true
		end
	end
	return false
end

return function(h)
	h:add("copie absente : créée et vérifiée, puis fiche migrée sous verrou", function()
		local ctx = makeContext()
		local result = migrate(ctx)
		Assert.equal(result.ok, true)
		local data = result.data
		Assert.equal(data.version, 7)
		Assert.equal(data.money, 250)
		Assert.equal(data.employees.chef, 1)
		Assert.equal(data.prestige.rebirths, 1)
		Assert.equal(data.startup.legacy, true)
		for _, def in Constructions.LIST do
			Assert.equal(data.constructions[def.id], isLegacyOwned(def.id), "construction " .. def.id)
		end
		for _, contract in Startup.LIST do
			Assert.equal(data.startup.completed[contract.id], true, "contrat " .. contract.id)
		end

		-- Copie de secours : fiche brute v6 intacte, empreinte vérifiée, horodatée par options.now.
		local backup = ctx.fake.records[BACKUP_KEY]
		Assert.truthy(SaveSchema.verifyBackup(backup), "copie vérifiée")
		Assert.equal(backup.backupSchema, SaveSchema.BACKUP_SCHEMA)
		Assert.equal(backup.sourceVersion, 6)
		Assert.equal(backup.createdAt, MIGRATION_NOW)
		Assert.deepEqual(backup.data, legacyV6())

		-- Fiche stockée : record.data (v6 nettoyé, sans bloc v7) + record.v7 + verrou de session.
		local record = ctx.fake.records[RECORD_KEY]
		Assert.equal(record.data.version, 7)
		Assert.equal(record.data.money, 250)
		Assert.isNil(record.data.constructions, "pas de constructions dans record.data")
		Assert.equal(record.v7.schema, SaveSchema.RECORD_SCHEMA)
		Assert.equal(record.v7.startup.legacy, true)
		Assert.equal(record.v7.zones.terrace, true)
		Assert.equal(record.v7.constructions.foundation, true)
		Assert.equal(record.v7.constructions.walls, true)
		Assert.equal(record.v7.constructions.oven, true)
		Assert.equal(record.lock.owner, SESSION)
		Assert.equal(record.lock.at, MIGRATION_NOW)

		-- Une seule écriture par clé, aucun avertissement, aucune attente.
		Assert.equal(ctx.fake.writeCounts[BACKUP_KEY], 1)
		Assert.equal(ctx.fake.writeCounts[RECORD_KEY], 1)
		Assert.equal(#ctx.logs, 0)
		Assert.equal(#ctx.sleeps, 0)
	end)

	h:add("copie existante valide : jamais réécrite (aucune écriture), migration effectuée", function()
		local ctx = makeContext()
		local existing = SaveSchema.makeBackup({ version = 5, money = 111 }, 5, NOW - 5000)
		ctx.fake.records[BACKUP_KEY] = clone(existing)
		local result = migrate(ctx)
		Assert.equal(result.ok, true)
		Assert.equal(ctx.fake.updateCounts[BACKUP_KEY], 1) -- consultation unique
		Assert.isNil(ctx.fake.writeCounts[BACKUP_KEY], "aucune écriture sur la copie existante")
		Assert.deepEqual(ctx.fake.records[BACKUP_KEY], existing)
		Assert.equal(ctx.fake.writeCounts[RECORD_KEY], 1)
		Assert.equal(result.data.money, 250)
		Assert.equal(ctx.fake.records[RECORD_KEY].v7.startup.legacy, true)
		Assert.equal(#ctx.logs, 0)
	end)

	h:add("copie existante illisible (empreinte modifiée) : refus sans écrasement ni écriture v7", function()
		local ctx = makeContext()
		local tampered = SaveSchema.makeBackup(legacyV6(), 6, NOW - 100)
		tampered.data.money = 999999 -- l'empreinte ne correspond plus
		ctx.fake.records[BACKUP_KEY] = clone(tampered)
		local result = migrate(ctx)
		Assert.equal(result.ok, false)
		Assert.equal(result.reason, "backup")
		Assert.equal(result.detail, "corrupt")
		Assert.isNil(result.data)
		Assert.isNil(ctx.fake.writeCounts[BACKUP_KEY], "copie illisible non écrasée")
		Assert.isNil(ctx.fake.writeCounts[RECORD_KEY], "aucune écriture de la fiche")
		Assert.deepEqual(ctx.fake.records[BACKUP_KEY], tampered)
		local record = ctx.fake.records[RECORD_KEY]
		Assert.equal(record.data.version, 6)
		Assert.isNil(record.v7)
		Assert.equal(record.lock.owner, SESSION) -- le verrou reste à PlayerStore
		Assert.equal(#ctx.logs, 0)
	end)

	h:add("copie existante illisible (valeur texte) : refus sans écrasement", function()
		local ctx = makeContext()
		ctx.fake.records[BACKUP_KEY] = "illisible"
		local result = migrate(ctx)
		Assert.equal(result.ok, false)
		Assert.equal(result.reason, "backup")
		Assert.equal(result.detail, "corrupt")
		Assert.isNil(ctx.fake.writeCounts[BACKUP_KEY])
		Assert.isNil(ctx.fake.writeCounts[RECORD_KEY])
		Assert.equal(ctx.fake.records[BACKUP_KEY], "illisible")
		Assert.equal(ctx.fake.records[RECORD_KEY].data.version, 6)
		Assert.isNil(ctx.fake.records[RECORD_KEY].v7)
	end)

	h:add("échec d'écriture de la copie : 3 essais, refus backup, fiche ancienne intacte", function()
		local ctx = makeContext()
		ctx.fake.failBefore[BACKUP_KEY] = 10
		local result = migrate(ctx)
		Assert.equal(result.ok, false)
		Assert.equal(result.reason, "backup")
		Assert.equal(result.detail, "unconfirmed")
		Assert.equal(ctx.fake.updateCounts[BACKUP_KEY], 3)
		Assert.isNil(ctx.fake.writeCounts[BACKUP_KEY])
		Assert.isNil(ctx.fake.writeCounts[RECORD_KEY])
		Assert.equal(#ctx.logs, 3)
		Assert.deepEqual(ctx.sleeps, { 1, 2 })
		local record = ctx.fake.records[RECORD_KEY]
		Assert.equal(record.data.version, 6)
		Assert.isNil(record.v7)
		Assert.isNil(ctx.fake.records[BACKUP_KEY])
	end)

	h:add("réponse perdue sur la copie : le nouvel essai conserve la copie créée et migre", function()
		local ctx = makeContext()
		ctx.fake.failAfterWrite[BACKUP_KEY] = 1
		local result = migrate(ctx)
		Assert.equal(result.ok, true)
		Assert.equal(ctx.fake.updateCounts[BACKUP_KEY], 2) -- 1re écriture perdue, 2e consultation
		Assert.equal(ctx.fake.writeCounts[BACKUP_KEY], 1) -- jamais réécrite
		local backup = ctx.fake.records[BACKUP_KEY]
		Assert.truthy(SaveSchema.verifyBackup(backup))
		Assert.equal(backup.createdAt, MIGRATION_NOW)
		Assert.equal(ctx.fake.writeCounts[RECORD_KEY], 1)
		Assert.equal(#ctx.logs, 1)
		Assert.deepEqual(ctx.sleeps, { 1 })
	end)

	h:add(
		"échec d'écriture de la migration : copie conservée, fiche intacte, nouvel essai sans réécrire la copie",
		function()
			local ctx = makeContext()
			ctx.fake.failBefore[RECORD_KEY] = 10
			local result = migrate(ctx)
			Assert.equal(result.ok, false)
			Assert.equal(result.reason, "datastore")
			Assert.equal(result.detail, "write_failed")
			Assert.equal(ctx.fake.updateCounts[RECORD_KEY], 3)
			Assert.isNil(ctx.fake.writeCounts[RECORD_KEY])
			local record = ctx.fake.records[RECORD_KEY]
			Assert.equal(record.data.version, 6)
			Assert.isNil(record.v7)
			Assert.equal(record.lock.owner, SESSION)
			local backup = ctx.fake.records[BACKUP_KEY]
			Assert.truthy(SaveSchema.verifyBackup(backup))
			Assert.deepEqual(backup.data, legacyV6())
			Assert.equal(ctx.fake.writeCounts[BACKUP_KEY], 1)
			Assert.equal(#ctx.logs, 3)

			-- Nouvel essai (reconnexion du joueur) : la copie existante est conservée, la migration aboutit.
			ctx.fake.failBefore[RECORD_KEY] = 0
			local retry = migrate(ctx)
			Assert.equal(retry.ok, true)
			Assert.equal(ctx.fake.writeCounts[BACKUP_KEY], 1)
			Assert.equal(ctx.fake.records[RECORD_KEY].v7.schema, SaveSchema.RECORD_SCHEMA)
			Assert.equal(ctx.fake.records[RECORD_KEY].data.version, 7)
			Assert.equal(#ctx.logs, 3)
		end
	)

	h:add("réponse perdue sur la migration : le nouvel essai aboutit (legacy idempotent)", function()
		local ctx = makeContext()
		ctx.fake.failAfterWrite[RECORD_KEY] = 1
		local result = migrate(ctx)
		Assert.equal(result.ok, true)
		Assert.equal(ctx.fake.writeCounts[RECORD_KEY], 2)
		local record = ctx.fake.records[RECORD_KEY]
		Assert.equal(record.data.version, 7)
		Assert.equal(record.v7.startup.legacy, true)
		Assert.equal(record.v7.constructions.oven, true)
		Assert.equal(record.lock.owner, SESSION)
		Assert.equal(ctx.fake.writeCounts[BACKUP_KEY], 1)
		Assert.equal(#ctx.logs, 1)
		Assert.deepEqual(ctx.sleeps, { 1 })
	end)

	h:add("verrou perdu : aucune écriture de la fiche", function()
		local ctx = makeContext()
		ctx.fake.records[RECORD_KEY].lock.owner = "session-autre"
		local result = migrate(ctx)
		Assert.equal(result.ok, false)
		Assert.equal(result.reason, "datastore")
		Assert.equal(result.detail, "lock_lost")
		Assert.isNil(ctx.fake.writeCounts[RECORD_KEY])
		local record = ctx.fake.records[RECORD_KEY]
		Assert.equal(record.data.version, 6)
		Assert.isNil(record.v7)
		Assert.equal(record.lock.owner, "session-autre")
		Assert.equal(#ctx.logs, 0)
	end)

	h:add("donnée brute non-table : conservée dans la copie de secours, fiche neuve migrée", function()
		local ctx = makeContext({ data = "corrompu", lock = { owner = SESSION, at = NOW } })
		local result = migrate(ctx)
		Assert.equal(result.ok, true)
		Assert.equal(result.data.version, 7)
		Assert.equal(result.data.money, 0)
		Assert.equal(result.data.startup.legacy, false)
		Assert.equal(result.data.constructions.walls, false)
		local backup = ctx.fake.records[BACKUP_KEY]
		Assert.truthy(SaveSchema.verifyBackup(backup))
		Assert.equal(backup.data, "corrompu")
		Assert.equal(backup.sourceVersion, 0)
		local record = ctx.fake.records[RECORD_KEY]
		Assert.equal(record.data.version, 7)
		Assert.equal(record.data.money, 0)
		Assert.equal(record.v7.startup.legacy, false)
		Assert.equal(record.v7.constructions.foundation, false)
	end)

	h:add("fiche ancienne invalide : copie brute intégrale, fiche migrée nettoyée", function()
		local raw = legacyV6()
		raw.money = -50
		raw.upgrades.oven = 9999
		raw.champInconnu = { garde = true }
		local ctx = makeContext({ data = clone(raw), lock = { owner = SESSION, at = NOW } })
		local result = migrate(ctx)
		Assert.equal(result.ok, true)

		-- La copie de secours garde tout, y compris le champ inconnu et les valeurs hors bornes.
		local backup = ctx.fake.records[BACKUP_KEY]
		Assert.truthy(SaveSchema.verifyBackup(backup))
		Assert.deepEqual(backup.data, raw)
		Assert.equal(backup.data.champInconnu.garde, true)
		Assert.equal(backup.data.upgrades.oven, 9999)
		Assert.equal(backup.data.money, -50)

		-- La fiche migrée est nettoyée (champ inconnu retiré, valeurs ramenées dans les bornes).
		local migrated = ctx.fake.records[RECORD_KEY]
		Assert.isNil(migrated.data.champInconnu)
		Assert.equal(migrated.data.money, 0)
		Assert.equal(migrated.data.upgrades.oven, Fixtures.config.MAX_OVEN_LEVEL)
		Assert.equal(migrated.data.version, 7)
		Assert.equal(migrated.v7.startup.legacy, true)
	end)
end
