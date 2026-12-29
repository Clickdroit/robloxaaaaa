--!strict
--[[
	Tests du schéma de sauvegarde v7 (SaveSchema) :
	- fiche neuve : 0 €, terrain vide, aucune recette, zone de base, aucun contrat ;
	- migration v1 à v6 : tous les champs préservés, anciennes constructions reconstituées ;
	- fiche v7 : champs conservés, identifiants inconnus retirés, ancien joueur (legacy) garanti ;
	- correctif des fiches v7 non legacy d'une ancienne partie : signes détectés, legacy forcé
	  sans récompense, constructions historiques garanties, nouveaux joueurs et chantiers en
	  cours non affectés, schéma v7 conservé ;
	- données invalides, cas ambigus et blocs v7 illisibles : repli prudent, jamais de plantage ;
	- fence des versions futures, découpage data/v7, comparaison samePlayerData ;
	- ancienne version (v6) qui réécrit une fiche v7 : aucune perte du bloc v7 ni des gains v6 ;
	- sauvegarde de secours : création, empreinte, intégrité, jamais écrasée.
]]

local Assert = require("./assert")
local Fixtures = require("./fixtures")
local SaveSchema = Fixtures.SaveSchema
local Constructions = Fixtures.Constructions
local Startup = Fixtures.Startup
local Economy = Fixtures.Economy
local deps = Fixtures.deps
local NOW = Fixtures.NOW

local clone = Fixtures.clone
local countKeys = Fixtures.countKeys

local function defaultUpgrades(): any
	return { oven = 1, counter = 1, display = 1, ovenSpeed = 1, terrace = 1, tips = 1 }
end

-- Fiche data v7 minimale (champs v6) pour les tests de réparation des fiches v7.
local function makeBaseData(overrides: any?): any
	local raw: any = {
		version = 7,
		money = 0,
		upgrades = defaultUpgrades(),
		employees = { chef = 0, serveur = 0 },
		recipes = {},
		receipts = {},
		daily = { lastClaimAt = 0, day = 0 },
		quests = { day = 0, progress = {}, claimed = {} },
		stats = { revenue = 0, ratingSum = 0, ratingCount = 0 },
		reviews = {},
		prestige = { rebirths = 0, stars = 0, perks = {} },
	}
	if overrides ~= nil then
		for key, value in overrides do
			raw[key] = value
		end
	end
	return raw
end

local function isLegacyOwned(id: string): boolean
	for _, legacyId in Constructions.LEGACY_V1_OWNED do
		if legacyId == id then
			return true
		end
	end
	return false
end

-- Vérifie qu'une fiche issue d'une ancienne sauvegarde (v1 à v6) a bien la parcelle v1
-- complète, les zones de base + terrasse et tous les contrats de lancement validés.
local function assertLegacyExtensions(data: any, label: string)
	for _, def in Constructions.LIST do
		Assert.equal(data.constructions[def.id], isLegacyOwned(def.id), label .. " : construction " .. def.id)
	end
	Assert.equal(countKeys(data.constructions), #Constructions.LIST, label .. " : nombre de constructions")
	Assert.equal(data.zones.base, true, label .. " : zone de base")
	Assert.equal(data.zones.terrace, true, label .. " : terrasse")
	Assert.equal(data.zones.storage, false, label .. " : stockage")
	Assert.equal(data.zones.proKitchen, false, label .. " : cuisine pro")
	Assert.equal(data.zones.diningRoom, false, label .. " : salle supplémentaire")
	Assert.equal(countKeys(data.zones), #Constructions.ZONES, label .. " : nombre de zones")
	for _, contract in Startup.LIST do
		Assert.equal(data.startup.completed[contract.id], true, label .. " : contrat " .. contract.id)
	end
	Assert.equal(countKeys(data.startup.completed), #Startup.LIST, label .. " : nombre de contrats")
	Assert.equal(data.startup.legacy, true, label .. " : legacy")
end

-- Vérifie qu'une fiche neuve n'a aucune construction, que la zone de base et aucun contrat.
local function assertNewExtensions(data: any, label: string)
	for _, def in Constructions.LIST do
		Assert.equal(data.constructions[def.id], false, label .. " : construction " .. def.id)
	end
	Assert.equal(countKeys(data.constructions), #Constructions.LIST, label .. " : nombre de constructions")
	for _, zoneId in Constructions.ZONES do
		Assert.equal(data.zones[zoneId], zoneId == "base", label .. " : zone " .. zoneId)
	end
	Assert.equal(countKeys(data.zones), #Constructions.ZONES, label .. " : nombre de zones")
	for _, contract in Startup.LIST do
		Assert.equal(data.startup.completed[contract.id], false, label .. " : contrat " .. contract.id)
	end
	Assert.equal(countKeys(data.startup.completed), #Startup.LIST, label .. " : nombre de contrats")
	Assert.equal(data.startup.legacy, false, label .. " : legacy")
end

-- Simule l'ancienne version du jeu (v6) qui charge puis sauvegarde une fiche :
-- elle ne connaît que record.data, le nettoie en version 6 (champs v6 uniquement, Margherita
-- débloquée par défaut) et laisse intactes les autres clés de l'enregistrement (dont record.v7).
local function v6Sanitize(raw: any): any
	local recipes: { [string]: boolean } = {}
	for _, id in Economy.RECIPE_IDS do
		recipes[id] = Economy.Recipes[id].unlockCost <= 0
	end
	if type(raw.recipes) == "table" then
		for _, id in Economy.RECIPE_IDS do
			if raw.recipes[id] == true then
				recipes[id] = true
			end
		end
	end
	return {
		version = 6,
		money = if type(raw.money) == "number" then raw.money else 0,
		upgrades = {
			oven = raw.upgrades.oven,
			counter = raw.upgrades.counter,
			display = raw.upgrades.display,
			ovenSpeed = raw.upgrades.ovenSpeed,
			terrace = raw.upgrades.terrace,
			tips = raw.upgrades.tips,
		},
		employees = { chef = raw.employees.chef, serveur = raw.employees.serveur },
		recipes = recipes,
		receipts = raw.receipts or {},
		daily = raw.daily or { lastClaimAt = 0, day = 0 },
		quests = raw.quests or { day = 0, progress = {}, claimed = {} },
		stats = raw.stats or { revenue = 0, ratingSum = 0, ratingCount = 0 },
		reviews = raw.reviews or {},
		prestige = raw.prestige or { rebirths = 0, stars = 0, perks = {} },
	}
end

return function(h)
	h:add("fiche neuve : 0 €, terrain vide, aucune recette", function()
		local data = SaveSchema.sanitize(nil, nil, deps, NOW)
		Assert.equal(data.version, 7)
		Assert.equal(data.money, 0)
		Assert.deepEqual(data.upgrades, defaultUpgrades())
		Assert.deepEqual(data.employees, { chef = 0, serveur = 0 })
		Assert.deepEqual(data.receipts, {})
		Assert.deepEqual(data.daily, { lastClaimAt = 0, day = 0 })
		Assert.deepEqual(data.quests, { day = 0, progress = {}, claimed = {} })
		Assert.deepEqual(data.stats, { revenue = 0, ratingSum = 0, ratingCount = 0 })
		Assert.deepEqual(data.reviews, {})
		Assert.deepEqual(data.prestige, { rebirths = 0, stars = 0, perks = {} })
		for _, id in Economy.RECIPE_IDS do
			Assert.equal(data.recipes[id], false, "recette " .. id)
		end
		Assert.equal(countKeys(data.recipes), #Economy.RECIPE_IDS)
		assertNewExtensions(data, "neuve")
	end)

	h:add("migration v1 : ancien niveau du four et argent conservés", function()
		local data = SaveSchema.sanitize({ money = 123.9, level = 7 }, nil, deps, NOW)
		Assert.equal(data.version, 7)
		Assert.equal(data.money, 123)
		Assert.deepEqual(data.upgrades, { oven = 7, counter = 1, display = 1, ovenSpeed = 1, terrace = 1, tips = 1 })
		Assert.deepEqual(data.employees, { chef = 0, serveur = 0 })
		Assert.equal(data.recipes.Margherita, true)
		Assert.equal(data.recipes.Pepperoni, false)
		assertLegacyExtensions(data, "v1")
	end)

	h:add("migration v2 : améliorations, employés et recettes conservés", function()
		local raw = {
			version = 2,
			money = 200,
			upgrades = { oven = 5, counter = 3, display = 2 },
			employees = { chef = 1, serveur = 0 },
			recipes = { Margherita = true, Pepperoni = true, Inconnue = true },
		}
		local data = SaveSchema.sanitize(raw, nil, deps, NOW)
		Assert.equal(data.money, 200)
		Assert.deepEqual(data.upgrades, { oven = 5, counter = 3, display = 2, ovenSpeed = 1, terrace = 1, tips = 1 })
		Assert.deepEqual(data.employees, { chef = 1, serveur = 0 })
		Assert.equal(data.recipes.Margherita, true)
		Assert.equal(data.recipes.Pepperoni, true)
		Assert.equal(data.recipes.Diavola, false)
		Assert.isNil(data.recipes.Inconnue)
		Assert.equal(countKeys(data.recipes), #Economy.RECIPE_IDS)
		assertLegacyExtensions(data, "v2")
	end)

	h:add("migration v3 : reçus conservés et filtrés", function()
		local raw = {
			version = 3,
			money = 300,
			upgrades = { oven = 3, counter = 2, display = 1 },
			employees = { chef = 0, serveur = 0 },
			recipes = { Diavola = true },
			receipts = {
				["123456789"] = NOW - 50,
				["reçu-invalide"] = "hier",
				[string.rep("x", 70)] = 5,
				["999"] = -1,
			},
		}
		local data = SaveSchema.sanitize(raw, nil, deps, NOW)
		Assert.deepEqual(data.receipts, { ["123456789"] = NOW - 50 })
		Assert.equal(data.recipes.Diavola, true)
		Assert.equal(data.recipes.Margherita, true)
		assertLegacyExtensions(data, "v3")
	end)

	h:add("migration v3 : plus de 100 reçus → seuls les 100 plus récents", function()
		local receipts: { [string]: number } = {}
		for index = 1, 120 do
			receipts["achat" .. index] = index
		end
		local data = SaveSchema.sanitize({ version = 3, money = 0, receipts = receipts }, nil, deps, NOW)
		local count = 0
		local oldest = math.huge
		local newest = 0
		for _, timestamp in data.receipts do
			count += 1
			oldest = math.min(oldest, timestamp)
			newest = math.max(newest, timestamp)
		end
		Assert.equal(count, 100)
		Assert.equal(oldest, 21)
		Assert.equal(newest, 120)
		Assert.isNil(data.receipts.achat20)
		Assert.truthy(data.receipts.achat21 ~= nil)
		Assert.truthy(data.receipts.achat120 ~= nil)
	end)

	h:add("migration v4 : rétention, statistiques et avis conservés", function()
		local raw = {
			version = 4,
			money = 750,
			upgrades = { oven = 8, counter = 4, display = 3 },
			employees = { chef = 2, serveur = 1 },
			recipes = { Pepperoni = true, QuattroFormaggi = true },
			daily = { lastClaimAt = NOW - 3600, day = 3 },
			quests = {
				day = 20600,
				progress = { serve_3 = 2, earn_300 = 999, inconnue = 5 },
				claimed = { serve_3 = true, earn_300 = "oui", inconnue = true },
			},
			stats = { revenue = 5000, ratingSum = 18, ratingCount = 4 },
			reviews = {
				["98765"] = NOW - 60,
				["11111"] = NOW - 10_000,
				["abc"] = NOW - 30,
				["22222"] = NOW + 5000,
			},
		}
		local data = SaveSchema.sanitize(raw, nil, deps, NOW)
		Assert.deepEqual(data.upgrades, { oven = 8, counter = 4, display = 3, ovenSpeed = 1, terrace = 1, tips = 1 })
		Assert.deepEqual(data.employees, { chef = 2, serveur = 1 })
		Assert.equal(data.recipes.Pepperoni, true)
		Assert.equal(data.recipes.QuattroFormaggi, true)
		Assert.equal(data.recipes.Margherita, true)
		Assert.deepEqual(data.daily, { lastClaimAt = NOW - 3600, day = 3 })
		Assert.deepEqual(data.quests, {
			day = 20600,
			progress = { serve_3 = 2, earn_300 = 300 },
			claimed = { serve_3 = true },
		})
		Assert.deepEqual(data.stats, { revenue = 5000, ratingSum = 18, ratingCount = 4 })
		Assert.deepEqual(data.reviews, { ["98765"] = NOW - 60 })
		assertLegacyExtensions(data, "v4")
	end)

	h:add("migration v5 : améliorations récentes, employés et rétention", function()
		local raw = {
			version = 5,
			money = 900,
			upgrades = { oven = 12, counter = 5, display = 4, ovenSpeed = 2, terrace = 2, tips = 3 },
			employees = { chef = 3, serveur = 2 },
			recipes = { Calzone = true },
			receipts = {},
			daily = { lastClaimAt = 0, day = 5 },
			quests = {},
			stats = {},
			reviews = {},
		}
		local data = SaveSchema.sanitize(raw, nil, deps, NOW)
		Assert.deepEqual(data.upgrades, { oven = 12, counter = 5, display = 4, ovenSpeed = 2, terrace = 2, tips = 3 })
		Assert.deepEqual(data.employees, { chef = 3, serveur = 2 })
		-- Jour sans horodatage valide : la récompense quotidienne repart de zéro.
		Assert.deepEqual(data.daily, { lastClaimAt = 0, day = 0 })
		Assert.equal(data.recipes.Calzone, true)
		assertLegacyExtensions(data, "v5")
	end)

	h:add("migration v6 : fiche complète et prestige préservés", function()
		local raw = {
			version = 6,
			money = 4321,
			upgrades = { oven = 20, counter = 8, display = 5, ovenSpeed = 5, terrace = 3, tips = 5 },
			employees = { chef = 5, serveur = 5 },
			recipes = {
				Margherita = true,
				Pepperoni = true,
				Diavola = true,
				QuattroFormaggi = true,
				Calzone = true,
				Tiramisu = true,
			},
			receipts = { ["abc123"] = NOW - 4000 },
			daily = { lastClaimAt = NOW - 3600, day = 4 },
			quests = { day = 20600, progress = { serve_3 = 3, cook_8 = 5 }, claimed = { serve_3 = true } },
			stats = { revenue = 123_456, ratingSum = 47, ratingCount = 10 },
			reviews = { ["98765"] = NOW - 120 },
			prestige = { rebirths = 3, stars = 5, perks = { cookSpeed = 2, inconnu = 4, headStart = 99 } },
			champInconnu = { garde = true },
		}
		local data = SaveSchema.sanitize(raw, nil, deps, NOW)
		Assert.equal(data.version, 7)
		Assert.equal(data.money, 4321)
		Assert.deepEqual(data.upgrades, raw.upgrades)
		Assert.deepEqual(data.employees, raw.employees)
		for _, id in Economy.RECIPE_IDS do
			Assert.equal(data.recipes[id], true, "recette " .. id)
		end
		Assert.deepEqual(data.receipts, { ["abc123"] = NOW - 4000 })
		Assert.deepEqual(data.daily, { lastClaimAt = NOW - 3600, day = 4 })
		Assert.deepEqual(data.quests, {
			day = 20600,
			progress = { serve_3 = 3, cook_8 = 5 },
			claimed = { serve_3 = true },
		})
		Assert.deepEqual(data.stats, { revenue = 123_456, ratingSum = 47, ratingCount = 10 })
		Assert.deepEqual(data.reviews, { ["98765"] = NOW - 120 })
		-- headStart = 99 est borné au niveau maximal (3) ; les perks inconnus sont retirés.
		Assert.deepEqual(data.prestige, { rebirths = 3, stars = 5, perks = { cookSpeed = 2, headStart = 3 } })
		assertLegacyExtensions(data, "v6")
		Assert.isNil(data.champInconnu)
	end)

	h:add("v7 : constructions, zones et contrats conservés sans altération", function()
		local rawData = {
			version = 7,
			money = 777,
			upgrades = { oven = 3, counter = 2, display = 2, ovenSpeed = 1, terrace = 1, tips = 1 },
			employees = { chef = 1, serveur = 0 },
			recipes = { Pepperoni = true },
			receipts = {},
			daily = { lastClaimAt = 0, day = 0 },
			quests = { day = 0, progress = {}, claimed = {} },
			stats = { revenue = 0, ratingSum = 0, ratingCount = 0 },
			reviews = {},
			prestige = { rebirths = 0, stars = 0, perks = {} },
		}
		local rawV7 = {
			schema = 1,
			constructions = {
				foundation = true,
				walls = true,
				oven = true,
				proKitchen = true,
				inconnue = true,
				windows = "oui",
			},
			zones = { base = false, storage = true, inconnue = true },
			startup = {
				completed = { clear_lot = true, trace_slab = true, kitchen = true, inconnu = true, first_stone = "oui" },
				legacy = false,
			},
		}
		local data = SaveSchema.sanitize(rawData, rawV7, deps, NOW)
		Assert.equal(data.version, 7)
		Assert.equal(data.money, 777)
		Assert.equal(data.constructions.foundation, true)
		Assert.equal(data.constructions.walls, true)
		Assert.equal(data.constructions.oven, true)
		Assert.equal(data.constructions.proKitchen, true)
		Assert.equal(data.constructions.windows, false)
		Assert.isNil(data.constructions.inconnue)
		Assert.equal(countKeys(data.constructions), #Constructions.LIST)
		-- La zone de base reste toujours ouverte ; le stockage est conservé ; la cuisine pro est
		-- ouverte par la construction proKitchen ; les zones inconnues sont retirées.
		Assert.equal(data.zones.base, true)
		Assert.equal(data.zones.storage, true)
		Assert.equal(data.zones.proKitchen, true)
		Assert.equal(data.zones.terrace, false)
		Assert.equal(data.zones.diningRoom, false)
		Assert.isNil(data.zones.inconnue)
		Assert.equal(countKeys(data.zones), #Constructions.ZONES)
		Assert.equal(data.startup.completed.clear_lot, true)
		Assert.equal(data.startup.completed.trace_slab, true)
		Assert.equal(data.startup.completed.kitchen, true)
		Assert.equal(data.startup.completed.first_stone, false)
		Assert.isNil(data.startup.completed.inconnu)
		Assert.equal(countKeys(data.startup.completed), #Startup.LIST)
		Assert.equal(data.startup.legacy, false)
		-- Fiche v7 valide : seules les recettes explicitement débloquées restent acquises.
		Assert.equal(data.recipes.Pepperoni, true)
		Assert.equal(data.recipes.Margherita, false)
		Assert.equal(countKeys(data.recipes), #Economy.RECIPE_IDS)
	end)

	h:add("v7 ancien joueur : constructions historiques garanties et contrats déjà validés", function()
		local rawData = {
			version = 7,
			money = 50,
			upgrades = { oven = 2, counter = 2, display = 2, ovenSpeed = 1, terrace = 3, tips = 1 },
			employees = { chef = 1, serveur = 0 },
			recipes = { Pepperoni = true },
			receipts = {},
			daily = { lastClaimAt = 0, day = 0 },
			quests = { day = 0, progress = {}, claimed = {} },
			stats = { revenue = 0, ratingSum = 0, ratingCount = 0 },
			reviews = {},
			prestige = { rebirths = 0, stars = 0, perks = {} },
		}
		local rawV7 = {
			schema = 1,
			constructions = { walls = true, oven = true, proKitchen = true },
			zones = {},
			startup = { completed = { clear_lot = true }, legacy = true },
		}
		local data = SaveSchema.sanitize(rawData, rawV7, deps, NOW)
		for _, id in Constructions.LEGACY_V1_OWNED do
			Assert.equal(data.constructions[id], true, "construction héritée garantie : " .. id)
		end
		Assert.equal(data.constructions.proKitchen, true)
		Assert.equal(data.constructions.diningRoom, false)
		Assert.equal(data.zones.terrace, true)
		Assert.equal(data.zones.base, true)
		Assert.equal(data.zones.diningRoom, false)
		for _, contract in Startup.LIST do
			Assert.equal(data.startup.completed[contract.id], true, "contrat déjà validé : " .. contract.id)
		end
		Assert.equal(data.startup.legacy, true)
		Assert.equal(data.recipes.Pepperoni, true)
		Assert.equal(data.recipes.Margherita, false)
	end)

	h:add("v7 : bloc d'extensions illisible → repli prudent ancien joueur", function()
		local rawData = {
			version = 7,
			money = 900,
			upgrades = { oven = 4, counter = 1, display = 1 },
			employees = { chef = 1, serveur = 0 },
			recipes = { Pepperoni = true },
		}
		-- Bloc v7 sans constructions exploitables : traité comme une ancienne fiche.
		local data = SaveSchema.sanitize(rawData, { schema = 1 }, deps, NOW)
		Assert.equal(data.money, 900)
		Assert.equal(data.recipes.Margherita, true)
		Assert.equal(data.recipes.Pepperoni, true)
		assertLegacyExtensions(data, "bloc v7 illisible")
		-- Schéma inconnu (0) : repli ancien également.
		local data0 = SaveSchema.sanitize(
			rawData,
			{ schema = 0, constructions = {}, zones = {}, startup = { completed = {}, legacy = false } },
			deps,
			NOW
		)
		assertLegacyExtensions(data0, "schéma 0")
		-- Constructions présentes mais startup illisible : repli ancien.
		local dataStartup = SaveSchema.sanitize(
			rawData,
			{ schema = 1, constructions = { walls = true }, zones = {}, startup = "illisible" },
			deps,
			NOW
		)
		assertLegacyExtensions(dataStartup, "startup illisible")
	end)

	h:add("fiche existante ambiguë ou invalide : traitée comme ancienne, jamais de plantage", function()
		-- Fiche existante vide : considérée comme ancienne (parcelle v1, contrats validés).
		local empty = SaveSchema.sanitize({}, nil, deps, NOW)
		Assert.equal(empty.money, 0)
		Assert.equal(empty.recipes.Margherita, true)
		assertLegacyExtensions(empty, "fiche vide")

		-- Données non exploitables (texte) : fiche neuve, aucun héritage inventé.
		local garbage = SaveSchema.sanitize("corrompu", nil, deps, NOW)
		Assert.equal(garbage.money, 0)
		assertNewExtensions(garbage, "data texte")

		-- Valeurs invalides dans une fiche v6 : nettoyées, jamais NaN ni infini.
		local bad = SaveSchema.sanitize({
			version = 6,
			money = math.huge,
			upgrades = { oven = -5, counter = "x", display = 0 / 0, ovenSpeed = math.huge, terrace = 0, tips = 1e300 },
			employees = { chef = 99, serveur = -1 },
			recipes = "non",
			receipts = "non",
			daily = { lastClaimAt = math.huge, day = 999 },
			quests = { day = -3, progress = "non", claimed = { serve_3 = true, earn_300 = "oui" } },
			stats = { revenue = -10, ratingCount = 3, ratingSum = 500 },
			reviews = {},
			prestige = { rebirths = 999, stars = -4, perks = { cookSpeed = 99, headStart = "x" } },
		}, nil, deps, NOW)
		Assert.finite(bad.money)
		Assert.equal(bad.money, 0)
		Assert.equal(bad.upgrades.oven, 1)
		Assert.equal(bad.upgrades.counter, 1)
		Assert.equal(bad.upgrades.display, 1)
		Assert.equal(bad.upgrades.ovenSpeed, 1)
		Assert.finite(bad.upgrades.tips)
		Assert.equal(bad.upgrades.tips, 5)
		Assert.equal(bad.upgrades.terrace, 1)
		Assert.equal(bad.employees.chef, 5)
		Assert.equal(bad.employees.serveur, 0)
		Assert.equal(bad.recipes.Margherita, true)
		Assert.equal(bad.recipes.Pepperoni, false)
		Assert.deepEqual(bad.receipts, {})
		Assert.deepEqual(bad.daily, { lastClaimAt = 0, day = 0 })
		Assert.equal(bad.quests.day, 0)
		Assert.deepEqual(bad.quests.progress, {})
		Assert.deepEqual(bad.quests.claimed, { serve_3 = true })
		Assert.deepEqual(bad.stats, { revenue = 0, ratingSum = 15, ratingCount = 3 })
		Assert.equal(bad.prestige.rebirths, 20)
		Assert.equal(bad.prestige.stars, 0)
		Assert.deepEqual(bad.prestige.perks, { cookSpeed = 4 })
		assertLegacyExtensions(bad, "valeurs invalides")

		-- Tous les nombres d'une fiche nettoyée restent finis.
		local function checkFiniteNumbers(value: any, path: string)
			if type(value) == "number" then
				Assert.finite(value, path)
			elseif type(value) == "table" then
				for key, item in value do
					checkFiniteNumbers(item, path .. "." .. tostring(key))
				end
			end
		end
		checkFiniteNumbers(bad, "bad")
		checkFiniteNumbers(empty, "empty")
	end)

	h:add("fence : fiche d'une version plus récente refusée", function()
		Assert.truthy(SaveSchema.isFutureRecord({ version = 8 }, nil))
		Assert.truthy(SaveSchema.isFutureRecord({ version = 7 }, { schema = 2 }))
		Assert.truthy(SaveSchema.isFutureRecord({ version = 8 }, { schema = 1 }))
		Assert.falsy(SaveSchema.isFutureRecord({ version = 7 }, { schema = 1 }))
		Assert.falsy(SaveSchema.isFutureRecord({ version = 6 }, nil))
		Assert.falsy(SaveSchema.isFutureRecord(nil, nil))
		Assert.falsy(SaveSchema.isFutureRecord({ version = 0 / 0 }, nil))
		Assert.falsy(SaveSchema.isFutureRecord({ version = "8" }, nil))
		Assert.falsy(SaveSchema.isFutureRecord({ version = 7 }, "bloc"))
	end)

	h:add("découpage v7 : data sans extensions, bloc v7 séparé, aller-retour", function()
		local data = SaveSchema.sanitize(nil, nil, deps, NOW)
		local base, v7 = SaveSchema.split(data, deps)
		Assert.equal(base.version, 7)
		Assert.isNil(base.constructions)
		Assert.isNil(base.zones)
		Assert.isNil(base.startup)
		Assert.equal(v7.schema, 1)
		Assert.isNil(v7.constructions.inconnue)
		Assert.equal(countKeys(v7.constructions), #Constructions.LIST)
		Assert.equal(countKeys(v7.zones), #Constructions.ZONES)
		Assert.equal(v7.zones.base, true)
		Assert.equal(v7.startup.legacy, false)
		Assert.equal(countKeys(v7.startup.completed), #Startup.LIST)
		-- Aller-retour : sanitize(base, v7) redonne la même fiche canonique.
		local back = SaveSchema.sanitize(base, v7, deps, NOW)
		Assert.truthy(SaveSchema.samePlayerData(base, v7, back, deps, NOW))
		Assert.deepEqual(back.constructions, data.constructions)
		Assert.deepEqual(back.zones, data.zones)
		Assert.deepEqual(back.startup, data.startup)
		-- Le découpage force toujours la zone de base ouverte.
		local tweaked = SaveSchema.sanitize(nil, nil, deps, NOW)
		tweaked.zones.base = false
		local _, tweakedV7 = SaveSchema.split(tweaked, deps)
		Assert.equal(tweakedV7.zones.base, true)
	end)

	h:add("normalizeSaveData : sauvegarde v7 nettoyée sans migration", function()
		local save = Fixtures.newProfile()
		save.money = 123
		save.constructions.walls = true
		save.constructions.oven = "oui"
		save.zones.storage = true
		save.startup.completed.clear_lot = true
		save.recipes.Pepperoni = true
		local normalized = SaveSchema.normalizeSaveData(save, deps, NOW)
		Assert.equal(normalized.money, 123)
		Assert.equal(normalized.constructions.walls, true)
		Assert.equal(normalized.constructions.oven, false)
		Assert.equal(normalized.constructions.proKitchen, false)
		Assert.equal(normalized.zones.storage, true)
		Assert.equal(normalized.startup.completed.clear_lot, true)
		Assert.equal(normalized.startup.legacy, false)
		Assert.equal(normalized.recipes.Pepperoni, true)
		Assert.equal(normalized.recipes.Margherita, false)

		-- Un ancien joueur (legacy = true) garde ses constructions historiques à la sauvegarde.
		local legacySave = Fixtures.newProfile()
		legacySave.startup.legacy = true
		local migrated = SaveSchema.normalizeSaveData(legacySave, deps, NOW)
		for _, id in Constructions.LEGACY_V1_OWNED do
			Assert.equal(migrated.constructions[id], true, "legacy " .. id)
		end
		Assert.equal(migrated.startup.legacy, true)
		for _, contract in Startup.LIST do
			Assert.equal(migrated.startup.completed[contract.id], true, "legacy contrat " .. contract.id)
		end

		-- Extensions absentes ou invalides : nettoyées sans plantage ni repli ancien.
		local incomplete: any = Fixtures.newProfile()
		incomplete.constructions = nil
		incomplete.zones = nil
		incomplete.startup = nil
		local cleaned = SaveSchema.normalizeSaveData(incomplete, deps, NOW)
		assertNewExtensions(cleaned, "sauvegarde incomplète")
	end)

	h:add("samePlayerData : détecte toute différence (v6 + v7)", function()
		local profile = SaveSchema.sanitize(nil, nil, deps, NOW)
		profile.money = 500
		profile.constructions.foundation = true
		profile.constructions.walls = true
		profile.zones.storage = true
		profile.startup.completed.clear_lot = true
		local base, v7 = SaveSchema.split(profile, deps)
		local newData = SaveSchema.normalizeSaveData(profile, deps, NOW)
		Assert.truthy(SaveSchema.samePlayerData(base, v7, newData, deps, NOW))
		-- Même contenu sans bloc v7 valide : traité comme ancien → différent.
		Assert.falsy(SaveSchema.samePlayerData(profile, nil, newData, deps, NOW))

		local function expectDiff(label: string, mutate: (any) -> ())
			local copy = clone(profile)
			mutate(copy)
			local b, v = SaveSchema.split(SaveSchema.normalizeSaveData(copy, deps, NOW), deps)
			Assert.truthy(not SaveSchema.samePlayerData(b, v, newData, deps, NOW), label)
		end
		expectDiff("money", function(p: any)
			p.money += 1
		end)
		expectDiff("oven", function(p: any)
			p.upgrades.oven += 1
		end)
		expectDiff("tips", function(p: any)
			p.upgrades.tips += 1
		end)
		expectDiff("chef", function(p: any)
			p.employees.chef = 1
		end)
		expectDiff("recipes", function(p: any)
			p.recipes.Pepperoni = true
		end)
		expectDiff("receipts", function(p: any)
			p.receipts["abc"] = NOW
		end)
		expectDiff("daily", function(p: any)
			p.daily.lastClaimAt = NOW - 5
		end)
		expectDiff("quests.progress", function(p: any)
			p.quests.progress.serve_3 = 1
		end)
		expectDiff("quests.claimed", function(p: any)
			p.quests.claimed.serve_3 = true
		end)
		expectDiff("stats", function(p: any)
			p.stats.ratingCount = 1
		end)
		expectDiff("reviews", function(p: any)
			p.reviews["98765"] = NOW - 10
		end)
		expectDiff("prestige", function(p: any)
			p.prestige.stars = 1
		end)
		expectDiff("constructions", function(p: any)
			p.constructions.oven = true
		end)
		expectDiff("zones", function(p: any)
			p.zones.proKitchen = true
		end)
		expectDiff("startup.completed", function(p: any)
			p.startup.completed.trace_slab = true
		end)
		expectDiff("startup.legacy", function(p: any)
			p.startup.legacy = true
		end)

		-- Différence sur le bloc v7 stocké lui-même (sans passer par normalizeSaveData).
		local b2 = clone(base)
		local v2 = clone(v7)
		v2.constructions.oven = true
		Assert.falsy(SaveSchema.samePlayerData(b2, v2, newData, deps, NOW))
		-- Bloc v7 absent côté stockage, fiche future : jamais égales.
		Assert.falsy(SaveSchema.samePlayerData(base, nil, newData, deps, NOW))
		Assert.falsy(SaveSchema.samePlayerData({ version = 8 }, nil, newData, deps, NOW))
	end)

	h:add("ancienne version (v6) : réécriture sans perte du bloc v7 ni des gains v6", function()
		-- 1. Fiche d'un ancien joueur migrée en v7, puis jouée sur un serveur resté en v6.
		local legacyRaw = {
			version = 6,
			money = 250,
			upgrades = { oven = 4, counter = 2, display = 1, ovenSpeed = 1, terrace = 1, tips = 1 },
			employees = { chef = 1, serveur = 0 },
			recipes = { Margherita = true },
			receipts = {},
			daily = { lastClaimAt = 0, day = 0 },
			quests = { day = 0, progress = {}, claimed = {} },
			stats = { revenue = 0, ratingSum = 0, ratingCount = 0 },
			reviews = {},
			prestige = { rebirths = 0, stars = 0, perks = {} },
		}
		local migrated = SaveSchema.sanitize(legacyRaw, nil, deps, NOW)
		Assert.equal(migrated.startup.legacy, true)
		local base, v7 = SaveSchema.split(SaveSchema.normalizeSaveData(migrated, deps, NOW), deps)
		local record: any = { data = base, v7 = v7, lock = { owner = "serveur-v7", at = NOW } }

		-- L'ancien serveur (v6) charge la fiche : il nettoie record.data en version 6 et ignore record.v7.
		record.data = v6Sanitize(record.data)
		-- Le joueur joue sur l'ancien serveur (gains et amélioration), puis l'ancien serveur sauvegarde.
		record.data.money += 100
		record.data.upgrades.oven = 5
		record.lock = { owner = "serveur-v6", at = NOW + 30 }
		Assert.equal(record.data.version, 6)
		Assert.isNil(record.data.constructions)
		Assert.isNil(record.data.zones)
		Assert.isNil(record.data.startup)
		Assert.truthy(type(record.v7) == "table")

		-- Retour sur un serveur v7 : les gains de l'ancien serveur ET le bloc v7 sont préservés.
		local reloaded = SaveSchema.sanitize(record.data, record.v7, deps, NOW + 60)
		Assert.equal(reloaded.version, 7)
		Assert.equal(reloaded.money, migrated.money + 100)
		Assert.equal(reloaded.upgrades.oven, 5)
		for _, id in Constructions.LEGACY_V1_OWNED do
			Assert.equal(reloaded.constructions[id], true, "construction préservée : " .. id)
		end
		Assert.equal(reloaded.zones.terrace, true)
		Assert.equal(reloaded.startup.legacy, true)
		Assert.equal(reloaded.recipes.Margherita, true)

		-- 2. Fiche d'un joueur v7 (non ancien) : ses constructions personnalisées survivent aussi.
		local fresh = SaveSchema.sanitize(nil, nil, deps, NOW)
		fresh.money = 10
		fresh.constructions.foundation = true
		fresh.constructions.walls = true
		fresh.zones.storage = true
		fresh.startup.completed.clear_lot = true
		fresh.startup.completed.trace_slab = true
		local fBase, fV7 = SaveSchema.split(SaveSchema.normalizeSaveData(fresh, deps, NOW), deps)
		local fRecord: any = { data = fBase, v7 = fV7, lock = { owner = "v7", at = NOW } }
		fRecord.data = v6Sanitize(fRecord.data)
		fRecord.data.money = 40
		local fReloaded = SaveSchema.sanitize(fRecord.data, fRecord.v7, deps, NOW + 60)
		Assert.equal(fReloaded.money, 40)
		Assert.equal(fReloaded.constructions.foundation, true)
		Assert.equal(fReloaded.constructions.walls, true)
		Assert.equal(fReloaded.constructions.oven, false)
		Assert.equal(fReloaded.zones.storage, true)
		Assert.equal(fReloaded.zones.base, true)
		Assert.equal(fReloaded.startup.completed.clear_lot, true)
		Assert.equal(fReloaded.startup.completed.trace_slab, true)
		Assert.equal(fReloaded.startup.completed.kitchen, false)
		Assert.equal(fReloaded.startup.legacy, false)
		Assert.equal(countKeys(fReloaded.constructions), #Constructions.LIST)
	end)

	h:add("v7 non legacy d'ancienne partie : chaque signe fort force legacy sans récompense", function()
		local function startupV7(constructions: any, withSpots: boolean): any
			return {
				schema = 1,
				constructions = constructions,
				zones = {},
				startup = if withSpots
					then { completed = {}, legacy = false, spots = {} }
					else { completed = {}, legacy = false },
			}
		end
		local cases: { { label: string, rawData: any, rawV7: any, money: number } } = {
			{
				label = "construction possédée",
				rawData = makeBaseData(),
				rawV7 = startupV7({ walls = true }, true),
				money = 0,
			},
			{
				label = "amélioration au-dessus du niveau 1",
				rawData = makeBaseData({ upgrades = { oven = 2 } }),
				rawV7 = startupV7({}, true),
				money = 0,
			},
			{
				label = "employé recruté",
				rawData = makeBaseData({ employees = { chef = 1, serveur = 0 } }),
				rawV7 = startupV7({}, true),
				money = 0,
			},
			{
				label = "recette payante débloquée",
				rawData = makeBaseData({ recipes = { Pepperoni = true } }),
				rawV7 = startupV7({}, true),
				money = 0,
			},
			{
				label = "chiffre d'affaires",
				rawData = makeBaseData({ stats = { revenue = 10, ratingSum = 0, ratingCount = 0 } }),
				rawV7 = startupV7({}, true),
				money = 0,
			},
			{
				label = "prestige (Rebirths)",
				rawData = makeBaseData({ prestige = { rebirths = 1, stars = 0, perks = {} } }),
				rawV7 = startupV7({}, true),
				money = 0,
			},
			{
				label = "prestige (Jetons Étoile)",
				rawData = makeBaseData({ prestige = { rebirths = 0, stars = 2, perks = {} } }),
				rawV7 = startupV7({}, true),
				money = 0,
			},
			{
				label = "prestige (perk)",
				rawData = makeBaseData({ prestige = { rebirths = 0, stars = 0, perks = { cookSpeed = 1 } } }),
				rawV7 = startupV7({}, true),
				money = 0,
			},
			{
				label = "argent seul sur une fiche d'avant la PR #2 (sans spots)",
				rawData = makeBaseData({ money = 150 }),
				rawV7 = startupV7({}, false),
				money = 150,
			},
		}
		for _, case in cases do
			local data = SaveSchema.sanitize(case.rawData, case.rawV7, deps, NOW)
			assertLegacyExtensions(data, case.label)
			Assert.equal(data.money, case.money, case.label .. " : argent inchangé")
			Assert.deepEqual(data.startup.spots, {}, case.label .. " : repères vidés")
			-- Fiche v7 valide : Margherita reste non débloquée par défaut après réparation.
			Assert.equal(data.recipes.Margherita, false, case.label .. " : pas de recette offerte")
		end
	end)

	h:add("v7 non legacy avec restaurant complet : legacy, constructions garanties, zéro euro ajouté", function()
		local rawData = makeBaseData({
			money = 777,
			upgrades = { oven = 6, counter = 3, display = 2, ovenSpeed = 2, terrace = 2, tips = 1 },
			employees = { chef = 2, serveur = 1 },
			recipes = { Pepperoni = true, Diavola = true },
			stats = { revenue = 4200, ratingSum = 18, ratingCount = 4 },
		})
		local rawV7 = {
			schema = 1,
			constructions = { foundation = true, walls = true, oven = true, proKitchen = true },
			zones = { storage = true },
			startup = { completed = {}, legacy = false },
		}
		local data = SaveSchema.sanitize(rawData, rawV7, deps, NOW)
		Assert.equal(data.startup.legacy, true)
		for _, contract in Startup.LIST do
			Assert.equal(data.startup.completed[contract.id], true, "contrat " .. contract.id)
		end
		Assert.equal(countKeys(data.startup.completed), #Startup.LIST)
		Assert.equal(countKeys(data.constructions), #Constructions.LIST)
		Assert.equal(data.money, 777, "aucune récompense de contrat ajoutée")
		Assert.deepEqual(data.startup.spots, {})
		Assert.equal(data.upgrades.oven, 6)
		Assert.deepEqual(data.employees, { chef = 2, serveur = 1 })
		-- Constructions historiques garanties + construction hors héritage conservée.
		for _, id in Constructions.LEGACY_V1_OWNED do
			Assert.equal(data.constructions[id], true, "construction historique " .. id)
		end
		Assert.equal(data.constructions.proKitchen, true)
		Assert.equal(data.constructions.storage, false)
		Assert.equal(data.zones.base, true)
		Assert.equal(data.zones.terrace, true)
		Assert.equal(data.zones.storage, true)
		Assert.equal(data.zones.proKitchen, true)
		Assert.equal(data.zones.diningRoom, false)

		-- Aller-retour v7 : schéma 1 conservé, réparation stable, aucune autre modification.
		local base, v7 = SaveSchema.split(SaveSchema.normalizeSaveData(data, deps, NOW), deps)
		Assert.equal(v7.schema, 1)
		Assert.equal(v7.startup.legacy, true)
		Assert.deepEqual(v7.startup.spots, {})
		for _, contract in Startup.LIST do
			Assert.equal(v7.startup.completed[contract.id], true, "split contrat " .. contract.id)
		end
		Assert.equal(base.version, 7)
		local reloaded = SaveSchema.sanitize(clone(base), clone(v7), deps, NOW)
		Assert.truthy(SaveSchema.samePlayerData(clone(base), clone(v7), reloaded, deps, NOW))
		Assert.equal(reloaded.money, 777)
		Assert.equal(reloaded.startup.legacy, true)
	end)

	h:add("v7 non legacy : nouveaux joueurs et chantiers en cours non affectés", function()
		local function checkNew(data: any, label: string)
			Assert.equal(data.startup.legacy, false, label .. " : legacy")
			Assert.deepEqual(data.startup.spots, {}, label .. " : repères")
			Assert.equal(data.startup.completed.clear_lot, false, label .. " : clear_lot")
			Assert.equal(data.startup.completed.first_stone, false, label .. " : first_stone")
			Assert.equal(data.startup.completed.open_service, false, label .. " : open_service")
			Assert.equal(countKeys(data.startup.completed), #Startup.LIST, label .. " : nombre de contrats")
			Assert.equal(data.constructions.foundation, false, label .. " : fondation")
			Assert.equal(data.constructions.walls, false, label .. " : murs")
		end

		-- Fiche neuve (aucun historique).
		checkNew(SaveSchema.sanitize(nil, nil, deps, NOW), "fiche neuve")

		-- Nouveau joueur au format PR #2 : 0 €, aucun contrat, aucun repère.
		local newV7 = {
			schema = 1,
			constructions = {},
			zones = { base = true },
			startup = { completed = {}, legacy = false, spots = {} },
		}
		checkNew(SaveSchema.sanitize(makeBaseData(), newV7, deps, NOW), "nouveau joueur")

		-- Récompense quotidienne réclamée avant le premier gravat (150 €) : l'argent seul ne
		-- suffit pas, le joueur reste sur son chantier.
		local daily = SaveSchema.sanitize(makeBaseData({ money = 150 }), newV7, deps, NOW)
		checkNew(daily, "récompense quotidienne")
		Assert.equal(daily.money, 150)

		-- Pack de cash Robux acheté avant le premier gravat : même règle.
		local pack = SaveSchema.sanitize(makeBaseData({ money = 800 }), newV7, deps, NOW)
		checkNew(pack, "pack Robux")
		Assert.equal(pack.money, 800)

		-- Chantier en cours : un gravat touché et de l'argent reçu → toujours joueur du chantier.
		local inProgressV7 = {
			schema = 1,
			constructions = {},
			zones = { base = true },
			startup = { completed = {}, legacy = false, spots = { clear_lot = { [2] = true } } },
		}
		local inProgress = SaveSchema.sanitize(makeBaseData({ money = 150 }), inProgressV7, deps, NOW)
		Assert.equal(inProgress.startup.legacy, false)
		Assert.deepEqual(inProgress.startup.spots, { clear_lot = { [2] = true } })
		Assert.equal(inProgress.startup.completed.clear_lot, false)
		Assert.equal(inProgress.money, 150)

		-- Contrat clear_lot validé (+30 €) : pas de rétrogradation, même avec de l'argent.
		local completedV7 = {
			schema = 1,
			constructions = {},
			zones = { base = true },
			startup = { completed = { clear_lot = true }, legacy = false, spots = {} },
		}
		local afterClear = SaveSchema.sanitize(makeBaseData({ money = 30 }), completedV7, deps, NOW)
		Assert.equal(afterClear.startup.legacy, false)
		Assert.equal(afterClear.startup.completed.clear_lot, true)
		Assert.equal(afterClear.startup.completed.trace_slab, false)
		Assert.equal(afterClear.money, 30)

		-- Chantier avancé après first_stone : fondation possédée, contrats validés, 80 €.
		local afterFirstStoneV7 = {
			schema = 1,
			constructions = { foundation = true },
			zones = { base = true },
			startup = {
				completed = { clear_lot = true, trace_slab = true, first_stone = true },
				legacy = false,
				spots = {},
			},
		}
		local midBuild = SaveSchema.sanitize(makeBaseData({ money = 80 }), afterFirstStoneV7, deps, NOW)
		Assert.equal(midBuild.startup.legacy, false)
		Assert.equal(midBuild.constructions.foundation, true)
		Assert.equal(midBuild.constructions.walls, false)
		Assert.equal(midBuild.startup.completed.first_stone, true)
		Assert.equal(midBuild.startup.completed.raise_walls, false)
		Assert.equal(midBuild.startup.completed.open_service, false)
		Assert.equal(midBuild.money, 80)
	end)

	h:add("normalizeSaveData : répare une ancienne fiche v7 et laisse un joueur du chantier intact", function()
		-- Ancienne partie non marquée : réparée à l'écriture, sans récompense.
		local save: any = Fixtures.newProfile()
		save.money = 250
		save.upgrades.oven = 3
		save.constructions.walls = true
		-- Fiche v7 antérieure à la refonte : pas encore de marqueur d'emplacements.
		save.startup.slots = nil
		local normalized = SaveSchema.normalizeSaveData(save, deps, NOW)
		Assert.equal(normalized.startup.legacy, true)
		Assert.equal(normalized.startup.slots, false)
		Assert.equal(normalized.money, 250)
		Assert.deepEqual(normalized.startup.spots, {})
		for _, contract in Startup.LIST do
			Assert.equal(normalized.startup.completed[contract.id], true, "contrat " .. contract.id)
		end
		for _, id in Constructions.LEGACY_V1_OWNED do
			Assert.equal(normalized.constructions[id], true, "construction historique " .. id)
		end
		local _, v7 = SaveSchema.split(normalized, deps)
		Assert.equal(v7.schema, 1)
		Assert.equal(v7.startup.legacy, true)
		for _, contract in Startup.LIST do
			Assert.equal(v7.startup.completed[contract.id], true, "split contrat " .. contract.id)
		end

		-- Joueur du chantier avec 150 € reçus (récompense quotidienne) avant son premier repère :
		-- l'argent seul ne suffit pas, il n'est pas converti en ancien joueur.
		local fresh: any = Fixtures.newProfile()
		fresh.money = 150
		Assert.equal(fresh.startup.slots, true)
		local keptNew = SaveSchema.normalizeSaveData(fresh, deps, NOW)
		Assert.equal(keptNew.startup.legacy, false)
		Assert.equal(keptNew.startup.slots, true)
		Assert.equal(keptNew.money, 150)
		Assert.equal(keptNew.startup.completed.clear_lot, false)
		Assert.deepEqual(keptNew.startup.spots, {})
		for _, id in Constructions.LEGACY_V1_OWNED do
			Assert.equal(keptNew.constructions[id], false, "construction non offerte " .. id)
		end
		local freshBase, freshV7 = SaveSchema.split(fresh, deps)
		Assert.equal(freshV7.startup.legacy, false)
		Assert.deepEqual(freshV7.startup.spots, {})
		local freshReloaded = SaveSchema.sanitize(clone(freshBase), clone(freshV7), deps, NOW)
		Assert.equal(freshReloaded.startup.legacy, false)
		Assert.equal(freshReloaded.money, 150)
	end)

	h:add("sauvegarde de secours : création, empreinte, intégrité, jamais écrasée", function()
		local rawLegacy: any = { version = 6, money = 250, upgrades = { oven = 4 }, champInconnu = { garde = true } }
		local backup = SaveSchema.makeBackup(rawLegacy, 6, NOW)
		Assert.equal(backup.backupSchema, 1)
		Assert.equal(backup.createdAt, NOW)
		Assert.equal(backup.sourceVersion, 6)
		Assert.truthy(SaveSchema.verifyBackup(backup))
		Assert.truthy(type(backup.checksum) == "string" and backup.checksum ~= "")
		Assert.deepEqual(backup.data, rawLegacy)

		-- Copie profonde : modifier la fiche d'origine ne change pas la sauvegarde de secours.
		rawLegacy.money = 0
		rawLegacy.upgrades.oven = 1
		rawLegacy.champInconnu.garde = false
		Assert.equal(backup.data.money, 250)
		Assert.equal(backup.data.upgrades.oven, 4)
		Assert.equal(backup.data.champInconnu.garde, true)

		-- Toute altération est détectée par l'empreinte.
		local tamperedData = clone(backup)
		tamperedData.data.money = 251
		Assert.falsy(SaveSchema.verifyBackup(tamperedData), "données altérées")
		local tamperedVersion = clone(backup)
		tamperedVersion.sourceVersion = 5
		Assert.falsy(SaveSchema.verifyBackup(tamperedVersion), "version altérée")
		local tamperedSchema = clone(backup)
		tamperedSchema.backupSchema = 2
		Assert.falsy(SaveSchema.verifyBackup(tamperedSchema), "schéma altéré")
		local truncated = clone(backup)
		truncated.checksum = ""
		Assert.falsy(SaveSchema.verifyBackup(truncated), "empreinte vide")
		Assert.falsy(SaveSchema.verifyBackup("illisible"))
		Assert.falsy(SaveSchema.verifyBackup(nil))

		-- Action sur une copie existante : create / keep / corrupt (jamais écraser).
		Assert.equal(SaveSchema.backupAction(nil), "create")
		Assert.equal(SaveSchema.backupAction(backup), "keep")
		Assert.equal(SaveSchema.backupAction(tamperedData), "corrupt")
		Assert.equal(SaveSchema.backupAction("x"), "corrupt")

		-- Fiche brute illisible ou absente : la copie conserve la valeur telle quelle.
		for _, raw in ipairs({ "corrompu", 42, true }) do
			local badBackup = SaveSchema.makeBackup(raw, 0, NOW)
			Assert.truthy(SaveSchema.verifyBackup(badBackup))
			Assert.equal(badBackup.data, raw)
		end
		local nilBackup = SaveSchema.makeBackup(nil, 0, NOW)
		Assert.truthy(SaveSchema.verifyBackup(nilBackup))
		Assert.isNil(nilBackup.data)
		Assert.equal(SaveSchema.makeBackup({}, 0 / 0, NOW).sourceVersion, 0)

		-- Empreinte stable : ordre d'insertion indifférent, valeur différente = empreinte différente.
		local first = SaveSchema.checksum({ a = 1, b = { x = true, y = "ok" } })
		local second = SaveSchema.checksum({ b = { y = "ok", x = true }, a = 1 })
		Assert.truthy(first ~= nil)
		Assert.equal(first, second)
		Assert.truthy(SaveSchema.checksum({ a = 2, b = { x = true, y = "ok" } }) ~= first)
		Assert.truthy(SaveSchema.checksum({ a = 1, b = { x = true, y = "non" } }) ~= first)
		Assert.truthy(SaveSchema.checksum({ 1, 2, 3 }) ~= SaveSchema.checksum({ 1, 3, 2 }))
		Assert.isNil(SaveSchema.checksum(function() end))
	end)
end
