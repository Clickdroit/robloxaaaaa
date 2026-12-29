--!strict
--[[
	Tests du catalogue Config.Constructions (refonte holographique) et des contrats
	Config.Startup (historique conservé pour la compatibilité des sauvegardes) :
	- identifiants uniques, prérequis connus et sans cycle (ordre topologique) ;
	- prix finis, kit de départ gratuit (four, comptoir, présentoir), prix du chantier ;
	- zones cohérentes, extensions déblocables, Prestige, recettes ;
	- reconstitution des anciennes constructions (parcelle v1) ;
	- contrats historiques : formes et références valides ;
	- dépendances de sauvegarde (SaveSchema.buildDeps).
]]

local Assert = require("./assert")
local Fixtures = require("./fixtures")
local Constructions = Fixtures.Constructions
local Startup = Fixtures.Startup
local Economy = Fixtures.Economy
local Employees = Fixtures.Employees
local SaveSchema = Fixtures.SaveSchema
local deps = Fixtures.deps

return function(h)
	h:add("constructions : identifiants uniques et index cohérents", function()
		local seen: { [string]: boolean } = {}
		for _, def in Constructions.LIST do
			Assert.falsy(seen[def.id], "identifiant en double : " .. def.id)
			seen[def.id] = true
			Assert.equal(Constructions.ids[def.id], true, "ids[" .. def.id .. "]")
			Assert.equal(Constructions.ById[def.id], def, "ById[" .. def.id .. "]")
			Assert.equal(Constructions.get(def.id), def, "get(" .. def.id .. ")")
			Assert.truthy(#def.name > 0, def.id .. " sans nom")
			Assert.truthy(#def.description > 0, def.id .. " sans description")
			Assert.truthy(#def.info > 0, def.id .. " sans information pour l'hologramme")
			Assert.isNil(string.find(def.info, "€", 1, true), def.id .. " : symbole monétaire interdit")
			Assert.isNil(string.find(def.name, "€", 1, true), def.id .. " : symbole monétaire interdit")
			Assert.truthy(
				def.kind == "structure"
					or def.kind == "equipment"
					or def.kind == "furniture"
					or def.kind == "decor"
					or def.kind == "extension",
				def.id .. " : type inconnu"
			)
		end
		Assert.equal(Fixtures.countKeys(Constructions.ids), #Constructions.LIST)
		Assert.isNil(Constructions.get("inconnu"))
		Assert.isNil(Constructions.getPrice("inconnu"))
	end)

	h:add("constructions : prérequis connus, sans cycle et listés avant l'élément", function()
		for index, def in Constructions.LIST do
			for _, prerequisite in def.prerequisites do
				Assert.truthy(
					Constructions.ById[prerequisite] ~= nil,
					def.id .. " : prérequis inconnu " .. prerequisite
				)
				Assert.truthy(prerequisite ~= def.id, def.id .. " : auto-prérequis")
				-- Un prérequis doit être listé avant l'élément qui le demande : l'ordre de LIST
				-- est donc un ordre de construction valide et le graphe n'a pas de cycle.
				local listedBefore = false
				for previous = 1, index - 1 do
					if Constructions.LIST[previous].id == prerequisite then
						listedBefore = true
						break
					end
				end
				Assert.truthy(listedBefore, string.format("%s doit être listé avant %s", prerequisite, def.id))
			end
		end
	end)

	h:add("constructions : prix finis, kit de départ gratuit et prix validés", function()
		local free: { string } = {}
		for _, def in Constructions.LIST do
			Assert.finite(def.price, def.id .. " : prix")
			Assert.equal(math.floor(def.price), def.price, def.id .. " : prix entier")
			Assert.truthy(def.price >= 0, def.id .. " : prix négatif")
			Assert.truthy(def.price < Economy.MAX_MONEY, def.id .. " : prix démesuré")
			Assert.truthy(
				def.id ~= "storage" or def.price > 0,
				"storage : le Prestige n'offre pas un équipement gratuit"
			)
			if def.price == 0 then
				table.insert(free, def.id)
			end
		end
		-- Kit de départ gratuit : four, comptoir et présentoir (dépendances minimales du service).
		Assert.deepEqual(free, { "oven", "counter", "display" })
		Assert.equal(#Constructions.ById.oven.prerequisites, 0)
		Assert.equal(#Constructions.ById.counter.prerequisites, 0)
		Assert.deepEqual(Constructions.ById.display.prerequisites, { "counter" })
		for _, id in free do
			Assert.equal(Constructions.ById[id].zone, "base", id .. " : kit dans la zone de base")
		end
		Assert.equal(Constructions.getPrice("oven"), 0)
		Assert.equal(Constructions.getPrice("counter"), 0)
		Assert.equal(Constructions.getPrice("display"), 0)
		-- Prix de la construction progressive du restaurant.
		Assert.equal(Constructions.getPrice("foundation"), 120)
		Assert.equal(Constructions.getPrice("walls"), 250)
		Assert.equal(Constructions.getPrice("windows"), 90)
		Assert.equal(Constructions.getPrice("door"), 110)
		Assert.equal(Constructions.getPrice("roof"), 400)
		Assert.equal(Constructions.getPrice("tables"), 300)
		Assert.equal(Constructions.getPrice("lighting"), 200)
		Assert.equal(Constructions.getPrice("decor"), 350)
		Assert.equal(Constructions.getPrice("terrace"), 1_500)
		Assert.equal(Constructions.getPrice("storage"), 3_000)
		Assert.equal(Constructions.getPrice("proKitchen"), 6_000)
		Assert.equal(Constructions.getPrice("diningRoom"), 10_000)
	end)

	h:add("constructions : zones cohérentes et extensions déblocables", function()
		local zoneSet: { [string]: boolean } = {}
		for _, zoneId in Constructions.ZONES do
			Assert.falsy(zoneSet[zoneId], "zone en double : " .. zoneId)
			zoneSet[zoneId] = true
		end
		Assert.equal(Constructions.BASE_ZONE, "base")
		Assert.truthy(zoneSet.base, "zone de base absente")
		local unlockedZones: { [string]: boolean } = { base = true }
		for _, def in Constructions.LIST do
			Assert.truthy(zoneSet[def.zone] ~= nil, def.id .. " : zone inconnue " .. def.zone)
			if def.kind == "extension" then
				Assert.truthy(def.unlocksZone ~= nil, def.id .. " : extension sans zone débloquée")
				Assert.equal(def.unlocksZone, def.zone, def.id .. " : zone de l'extension")
			else
				Assert.equal(def.zone, "base", def.id .. " : un élément non-extension reste dans la zone de base")
				Assert.isNil(def.unlocksZone, def.id .. " : ne doit pas débloquer de zone")
			end
			if def.unlocksZone ~= nil then
				Assert.truthy(zoneSet[def.unlocksZone] ~= nil, "zone débloquée inconnue : " .. def.unlocksZone)
				unlockedZones[def.unlocksZone] = true
			end
		end
		for _, zoneId in Constructions.ZONES do
			Assert.truthy(unlockedZones[zoneId] == true, "zone jamais débloquée : " .. zoneId)
		end
	end)

	h:add("constructions : zones, recettes et déblocages accessibles sans cul-de-sac", function()
		for _, def in Constructions.LIST do
			Assert.equal(math.floor(def.minPrestige), def.minPrestige, def.id .. " : minPrestige entier")
			Assert.truthy(def.minPrestige >= 0, def.id .. " : minPrestige négatif")
			if def.minPrestige > 0 then
				Assert.equal(def.kind, "extension", def.id .. " : seul le Prestige ouvre des extensions")
			end
			-- Le Prestige n'est pas encore ouvert sur les parcelles startup : aucun élément ne
			-- doit exiger de Rebirth (sinon contenu et zone définitivement inaccessibles).
			Assert.equal(def.minPrestige, 0, def.id .. " : Prestige inaccessible sur terrain vide")
		end
		-- Toutes les zones du catalogue sont ouvertes par une extension atteignable.
		local extensionZones: { string } = {}
		for _, def in Constructions.LIST do
			if def.unlocksZone ~= nil then
				Assert.equal(def.kind, "extension", def.id .. " : zone ouverte par une extension")
				table.insert(extensionZones, def.id)
			end
		end
		Assert.deepEqual(extensionZones, { "terrace", "storage", "proKitchen", "diningRoom" })
		Assert.truthy(Constructions.ById.terrace.minPrestige == 0)
		-- Le Four débloque la Margherita.
		Assert.equal(Constructions.ById.oven.unlocksRecipe, "Margherita")
		Assert.truthy(Economy.Recipes.Margherita ~= nil)
		Assert.equal(Economy.Recipes.Margherita.unlockCost, 0)
		for _, def in Constructions.LIST do
			if def.unlocksRecipe ~= nil then
				Assert.truthy(
					Economy.Recipes[def.unlocksRecipe] ~= nil,
					def.id .. " : recette inconnue " .. def.unlocksRecipe
				)
			end
		end
	end)

	h:add("constructions : helpers de possession et de zones", function()
		local owned = Constructions.createOwned()
		for _, def in Constructions.LIST do
			Assert.equal(owned[def.id], false, "createOwned " .. def.id)
		end
		Assert.equal(Fixtures.countKeys(owned), #Constructions.LIST)
		-- La fondation n'a aucun prérequis ; les murs exigent la fondation.
		Assert.truthy(Constructions.prerequisitesMet("foundation", owned))
		Assert.falsy(Constructions.prerequisitesMet("walls", owned))
		Assert.truthy(Constructions.prerequisitesMet("oven", owned))
		Assert.truthy(Constructions.prerequisitesMet("counter", owned))
		Assert.falsy(Constructions.prerequisitesMet("display", owned))
		Assert.falsy(Constructions.prerequisitesMet("inconnu", owned))
		owned.oven = true
		owned.counter = true
		Assert.truthy(Constructions.prerequisitesMet("display", owned))
		owned.foundation = true
		Assert.truthy(Constructions.prerequisitesMet("walls", owned))
		Assert.falsy(Constructions.prerequisitesMet("windows", owned))
		Assert.falsy(Constructions.prerequisitesMet("roof", owned))
		owned.walls = true
		Assert.truthy(Constructions.prerequisitesMet("windows", owned))
		Assert.truthy(Constructions.prerequisitesMet("roof", owned))
		local zones = Constructions.createZones()
		for _, zoneId in Constructions.ZONES do
			Assert.equal(zones[zoneId], zoneId == "base", "createZones " .. zoneId)
		end
		Assert.equal(Fixtures.countKeys(zones), #Constructions.ZONES)
	end)

	h:add("anciennes constructions : reconstitution complète de la parcelle v1", function()
		local legacy: { [string]: boolean } = {}
		for _, id in Constructions.LEGACY_V1_OWNED do
			Assert.truthy(Constructions.ById[id] ~= nil, "construction héritée inconnue : " .. id)
			Assert.falsy(legacy[id], "construction héritée en double : " .. id)
			legacy[id] = true
		end
		local expectedV1 = {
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
		}
		for _, id in expectedV1 do
			Assert.truthy(legacy[id] == true, "construction v1 manquante : " .. id)
		end
		Assert.equal(Fixtures.countKeys(legacy), #expectedV1)
		for _, id in ipairs({ "storage", "proKitchen", "diningRoom" }) do
			Assert.falsy(legacy[id], "construction v1 en trop : " .. id)
		end
		for _, def in Constructions.LIST do
			if def.zone == "base" then
				Assert.truthy(legacy[def.id] == true, "construction de base non héritée : " .. def.id)
			end
		end

		-- Reconstitution depuis les niveaux d'une fiche v1-v6 (terrasse niveau 1 minimum).
		local upgrades = { oven = 1, counter = 1, display = 1, ovenSpeed = 1, terrace = 1, tips = 1 }
		local constructions, zones = SaveSchema.deriveLegacyConstructions(upgrades, deps)
		for _, def in Constructions.LIST do
			Assert.equal(constructions[def.id], legacy[def.id] == true, "reconstitution " .. def.id)
		end
		Assert.equal(Fixtures.countKeys(constructions), #Constructions.LIST)
		Assert.equal(zones.base, true)
		Assert.equal(zones.terrace, true)
		Assert.equal(zones.storage, false)
		Assert.equal(zones.proKitchen, false)
		Assert.equal(zones.diningRoom, false)

		-- Niveau de terrasse nul (donnée invalide) : pas de terrasse reconstituée.
		local noTerrace = { oven = 1, counter = 1, display = 1, ovenSpeed = 1, terrace = 0, tips = 1 }
		local constructions0, zones0 = SaveSchema.deriveLegacyConstructions(noTerrace, deps)
		Assert.equal(constructions0.terrace, false)
		Assert.equal(zones0.terrace, false)
		Assert.equal(constructions0.foundation, true)
	end)

	h:add("startup : identifiants, formes et références valides (historique)", function()
		local seen: { [string]: boolean } = {}
		for _, contract in Startup.LIST do
			Assert.falsy(seen[contract.id], "contrat en double : " .. contract.id)
			seen[contract.id] = true
			Assert.equal(Startup.ids[contract.id], true)
			Assert.equal(Startup.ById[contract.id], contract)
			Assert.equal(Startup.get(contract.id), contract)
			Assert.truthy(#contract.title > 0, contract.id .. " sans titre")
			Assert.truthy(#contract.description > 0, contract.id .. " sans description")
			Assert.finite(contract.reward, contract.id .. " : récompense")
			Assert.truthy(contract.reward >= 0, contract.id .. " : récompense négative")
			Assert.isNil(string.find(contract.title, "€", 1, true), contract.id .. " : symbole monétaire")
			Assert.isNil(string.find(contract.description, "€", 1, true), contract.id .. " : symbole monétaire")
			if contract.unlocksConstruction ~= nil then
				Assert.truthy(Constructions.ById[contract.unlocksConstruction] ~= nil, contract.id)
			end
			if contract.unlocksEmployee ~= nil then
				Assert.truthy(Employees.Employees[contract.unlocksEmployee] ~= nil, contract.id)
			end
			for _, requirement in contract.requires do
				if requirement.kind == "construction" then
					Assert.truthy(Constructions.ById[requirement.id] ~= nil, contract.id)
				elseif requirement.kind == "employee" then
					Assert.truthy(Employees.Employees[requirement.id] ~= nil, contract.id)
				elseif requirement.kind == "recipe" then
					Assert.truthy(Economy.Recipes[requirement.id] ~= nil, contract.id)
				else
					error(contract.id .. " : type de condition inconnu")
				end
			end
		end
		Assert.equal(Fixtures.countKeys(Startup.ids), #Startup.LIST)
		Assert.isNil(Startup.get("inconnu"))
		Assert.deepEqual(Startup.SPOT_KINDS, { "rubble", "stake" })
	end)

	h:add("startup : validation dans l'ordre et contrat actif (historique)", function()
		local state = Startup.createState()
		Assert.equal(state.legacy, false)
		Assert.equal(state.slots, true)
		Assert.isNil(next(state.completed))
		Assert.equal(Startup.getStep(state.completed), 0)
		Assert.equal(Startup.getActive(state.completed).id, "clear_lot")
		Assert.falsy(Startup.isCompleted(state.completed))

		local completed: { [string]: boolean } = {}
		for index, contract in Startup.LIST do
			completed[contract.id] = true
			Assert.equal(Startup.getStep(completed), index)
			Assert.equal(Startup.isCompleted(completed), index == #Startup.LIST)
		end

		local holes = { clear_lot = true, kitchen = true }
		Assert.equal(Startup.getStep(holes), 1)
		Assert.equal(Startup.getActive(holes).id, "trace_slab")

		local all = Startup.createCompleted()
		Assert.truthy(Startup.isCompleted(all))
		Assert.equal(Startup.getStep(all), #Startup.LIST)
	end)

	h:add("deps : limites et identifiants lus dans Config/ServerConfig", function()
		Assert.equal(deps.maxMoney, Economy.MAX_MONEY)
		Assert.equal(deps.maxOvenLevel, 50)
		Assert.equal(deps.counterMaxLevel, 8)
		Assert.equal(deps.displayMaxLevel, 5)
		Assert.equal(deps.ovenSpeedMaxLevel, Employees.Upgrades.ovenSpeed.maxLevel)
		Assert.equal(deps.terraceMaxLevel, Employees.Upgrades.terrace.maxLevel)
		Assert.equal(deps.tipsMaxLevel, Employees.Upgrades.tips.maxLevel)
		Assert.equal(deps.chefMaxLevel, Employees.Employees.chef.maxLevel)
		Assert.equal(deps.serveurMaxLevel, Employees.Employees.serveur.maxLevel)
		Assert.equal(#deps.recipeIds, #Economy.RECIPE_IDS)
		Assert.equal(deps.defaultRecipeIds.Margherita, true)
		Assert.equal(deps.defaultRecipeIds.Pepperoni, false)
		Assert.equal(deps.dailyRewardCount, 7)
		Assert.equal(deps.maxRebirths, 20)
		Assert.equal(deps.prestigeMaxStars, 1_000_000)
		Assert.equal(deps.prestigePerkMaxLevels.cookSpeed, 4)
		Assert.equal(deps.prestigePerkMaxLevels.goldSign, 1)
		Assert.equal(deps.maxRatings, 1_000_000)
		Assert.equal(deps.reviewCooldownSeconds, 600)
		Assert.equal(deps.reviewMaxHistory, 50)
		Assert.equal(deps.questTargets.serve_3, 3)
		Assert.equal(#deps.questIds, #Fixtures.serverConfig.QUESTS)
		Assert.equal(#deps.constructionIds, #Constructions.LIST)
		Assert.equal(deps.legacyConstructions, Constructions.LEGACY_V1_OWNED)
		Assert.equal(deps.constructionZoneUnlocks.terrace, "terrace")
		Assert.isNil(deps.constructionZoneUnlocks.foundation)
		Assert.equal(#deps.zoneIds, #Constructions.ZONES)
		Assert.equal(deps.baseZone, "base")
		Assert.equal(#deps.startupContractIds, #Startup.LIST)
	end)
end
