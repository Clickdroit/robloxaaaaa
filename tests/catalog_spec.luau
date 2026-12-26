--!strict
--[[
	Tests du catalogue Config.Constructions et des contrats Config.Startup :
	- identifiants uniques, prérequis connus et sans cycle (ordre topologique) ;
	- prix finis, fondation offerte, zones cohérentes, déblocages de recette et de zone ;
	- reconstitution des anciennes constructions (parcelle v1) ;
	- contrats de lancement : formes, ordre de validation et chaîne finançable sans blocage.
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

	h:add("constructions : prix finis, fondation offerte, prix validés du lancement", function()
		local free: { string } = {}
		for _, def in Constructions.LIST do
			Assert.finite(def.price, def.id .. " : prix")
			Assert.equal(math.floor(def.price), def.price, def.id .. " : prix entier")
			Assert.truthy(def.price >= 0, def.id .. " : prix négatif")
			Assert.truthy(def.price < Economy.MAX_MONEY, def.id .. " : prix démesuré")
			if def.price == 0 then
				table.insert(free, def.id)
			end
		end
		-- Une seule construction gratuite : la fondation, débloquée par un contrat de lancement.
		Assert.deepEqual(free, { "foundation" })
		Assert.equal(#Constructions.ById.foundation.prerequisites, 0)
		Assert.equal(Constructions.ById.foundation.zone, "base")
		Assert.equal(Constructions.getPrice("foundation"), 0)
		-- Prix validés de la mécanique de démarrage (vérifiés aussi par la chaîne finançable).
		Assert.equal(Constructions.getPrice("walls"), 25)
		Assert.equal(Constructions.getPrice("oven"), 40)
		Assert.equal(Constructions.getPrice("counter"), 25)
		Assert.equal(Constructions.getPrice("display"), 20)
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

	h:add("constructions : Prestige, recettes et déblocages", function()
		for _, def in Constructions.LIST do
			Assert.equal(math.floor(def.minPrestige), def.minPrestige, def.id .. " : minPrestige entier")
			Assert.truthy(def.minPrestige >= 0, def.id .. " : minPrestige négatif")
			if def.minPrestige > 0 then
				Assert.equal(def.kind, "extension", def.id .. " : seul le Prestige ouvre des extensions")
			end
		end
		-- Le Prestige ouvre de nouvelles zones (sans Prestige : seulement la terrasse).
		Assert.equal(Constructions.ById.terrace.minPrestige, 0)
		local prestigeZones: { string } = {}
		for _, def in Constructions.LIST do
			if def.unlocksZone ~= nil and def.minPrestige >= 1 then
				table.insert(prestigeZones, def.id)
			end
		end
		Assert.deepEqual(prestigeZones, { "storage", "proKitchen", "diningRoom" })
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
		Assert.falsy(Constructions.prerequisitesMet("walls", owned))
		Assert.truthy(Constructions.prerequisitesMet("foundation", owned))
		Assert.falsy(Constructions.prerequisitesMet("inconnu", owned))
		owned.foundation = true
		Assert.truthy(Constructions.prerequisitesMet("walls", owned))
		Assert.falsy(Constructions.prerequisitesMet("windows", owned))
		Assert.falsy(Constructions.prerequisitesMet("oven", owned))
		owned.walls = true
		Assert.truthy(Constructions.prerequisitesMet("oven", owned))
		Assert.truthy(Constructions.prerequisitesMet("windows", owned))
		Assert.falsy(Constructions.prerequisitesMet("display", owned))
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

	h:add("startup : identifiants, formes et références valides", function()
		local seen: { [string]: boolean } = {}
		local totalRewards = 0
		local spotKinds: { [string]: boolean } = {}
		for _, kind in Startup.SPOT_KINDS do
			spotKinds[kind] = true
		end
		for _, contract in Startup.LIST do
			Assert.falsy(seen[contract.id], "contrat en double : " .. contract.id)
			seen[contract.id] = true
			Assert.equal(Startup.ids[contract.id], true)
			Assert.equal(Startup.ById[contract.id], contract)
			Assert.equal(Startup.get(contract.id), contract)
			Assert.truthy(#contract.title > 0, contract.id .. " sans titre")
			Assert.truthy(#contract.description > 0, contract.id .. " sans description")
			Assert.finite(contract.reward, contract.id .. " : récompense")
			Assert.equal(math.floor(contract.reward), contract.reward, contract.id .. " : récompense entière")
			Assert.truthy(contract.reward >= 0, contract.id .. " : récompense négative")
			totalRewards += contract.reward
			if contract.kind == "spots" then
				Assert.truthy(contract.spotsKind ~= nil and spotKinds[contract.spotsKind] == true, contract.id)
				Assert.truthy(contract.spotsCount ~= nil and contract.spotsCount > 0, contract.id)
				Assert.equal(math.floor(contract.spotsCount), contract.spotsCount, contract.id)
				Assert.equal(#contract.requires, 0, contract.id .. " : un contrat spots n'a pas de conditions")
				Assert.isNil(contract.unlocksConstruction)
				Assert.isNil(contract.unlocksEmployee)
			elseif contract.kind == "build" or contract.kind == "hire" then
				Assert.isNil(contract.spotsKind, contract.id)
				Assert.isNil(contract.spotsCount, contract.id)
				Assert.truthy(#contract.requires > 0, contract.id .. " : aucune condition")
			else
				error(contract.id .. " : type de contrat inconnu")
			end
			if contract.unlocksConstruction ~= nil then
				Assert.truthy(
					Constructions.ById[contract.unlocksConstruction] ~= nil,
					contract.id .. " : construction débloquée inconnue"
				)
			end
			if contract.unlocksEmployee ~= nil then
				Assert.truthy(
					Employees.Employees[contract.unlocksEmployee] ~= nil,
					contract.id .. " : employé débloqué inconnu"
				)
			end
			for _, requirement in contract.requires do
				if requirement.kind == "construction" then
					Assert.truthy(
						Constructions.ById[requirement.id] ~= nil,
						contract.id .. " : construction inconnue " .. requirement.id
					)
					Assert.isNil(requirement.level, contract.id .. " : niveau interdit pour une construction")
				elseif requirement.kind == "employee" then
					local def = Employees.Employees[requirement.id]
					Assert.truthy(def ~= nil, contract.id .. " : employé inconnu " .. requirement.id)
					Assert.truthy(requirement.level ~= nil, contract.id .. " : niveau d'employé manquant")
					local level = requirement.level or 0
					Assert.truthy(level >= 1 and level <= def.maxLevel, contract.id .. " : niveau d'employé invalide")
				elseif requirement.kind == "recipe" then
					Assert.truthy(
						Economy.Recipes[requirement.id] ~= nil,
						contract.id .. " : recette inconnue " .. requirement.id
					)
				else
					error(contract.id .. " : type de condition inconnu")
				end
			end
		end
		Assert.equal(Fixtures.countKeys(Startup.ids), #Startup.LIST)
		Assert.equal(totalRewards, 160)
		Assert.isNil(Startup.get("inconnu"))
		Assert.deepEqual(Startup.SPOT_KINDS, { "rubble", "stake" })
	end)

	h:add("startup : validation dans l'ordre et contrat actif", function()
		local state = Startup.createState()
		Assert.equal(state.legacy, false)
		Assert.isNil(next(state.completed))
		Assert.equal(Startup.getStep(state.completed), 0)
		Assert.equal(Startup.getActive(state.completed).id, "clear_lot")
		Assert.falsy(Startup.isCompleted(state.completed))

		local completed: { [string]: boolean } = {}
		for index, contract in Startup.LIST do
			completed[contract.id] = true
			Assert.equal(Startup.getStep(completed), index)
			Assert.equal(Startup.isCompleted(completed), index == #Startup.LIST)
			local active = Startup.getActive(completed)
			if index < #Startup.LIST then
				Assert.equal(active.id, Startup.LIST[index + 1].id)
			else
				Assert.isNil(active)
			end
		end

		-- Un trou bloque l'étape suivante (contrats validés dans l'ordre uniquement).
		local holes = { clear_lot = true, kitchen = true }
		Assert.equal(Startup.getStep(holes), 1)
		Assert.equal(Startup.getActive(holes).id, "trace_slab")

		local all = Startup.createCompleted()
		Assert.truthy(Startup.isCompleted(all))
		Assert.equal(Startup.getStep(all), #Startup.LIST)
	end)

	h:add("startup : chaîne finançable sans blocage (0 € au départ)", function()
		-- Simulation d'un nouveau joueur : 0 €, aucune construction, aucun employé.
		-- Chaque contrat doit pouvoir être financé par l'argent déjà gagné, sans jamais
		-- de solde négatif. Un contrat peut offrir une construction ou un employé (prix 0).
		local balance = 0
		local owned = Constructions.createOwned()
		local employees = { chef = 0, serveur = 0 }
		local freeConstructions: { [string]: boolean } = {}
		local freeEmployees: { [string]: boolean } = {}

		for _, contract in Startup.LIST do
			if contract.unlocksConstruction ~= nil then
				freeConstructions[contract.unlocksConstruction] = true
			end
			if contract.unlocksEmployee ~= nil then
				freeEmployees[contract.unlocksEmployee] = true
			end
			if contract.kind == "build" or contract.kind == "hire" then
				local hasEmployeeRequirement = false
				for _, requirement in contract.requires do
					if requirement.kind == "construction" then
						Assert.falsy(
							owned[requirement.id],
							contract.id .. " : " .. requirement.id .. " déjà construit"
						)
						Assert.truthy(
							Constructions.prerequisitesMet(requirement.id, owned),
							contract.id .. " : prérequis de " .. requirement.id .. " absents"
						)
						local price = if freeConstructions[requirement.id] == true
							then 0
							else Constructions.ById[requirement.id].price
						Assert.truthy(
							balance >= price,
							string.format(
								"%s : %d € requis pour %s, solde %d €",
								contract.id,
								price,
								requirement.id,
								balance
							)
						)
						balance -= price
						owned[requirement.id] = true
					elseif requirement.kind == "employee" then
						hasEmployeeRequirement = true
						Assert.equal(employees[requirement.id], 0, contract.id .. " : employé déjà recruté")
						local level = requirement.level or 1
						if freeEmployees[requirement.id] ~= true then
							local cost = Employees.getEmployeeUpgradeCost(requirement.id, 0)
							Assert.truthy(balance >= cost, contract.id .. " : recrutement non finançable")
							balance -= cost
						end
						employees[requirement.id] = level
					end
				end
				if contract.kind == "hire" then
					Assert.truthy(hasEmployeeRequirement, contract.id .. " : un contrat hire doit exiger un employé")
				elseif hasEmployeeRequirement then
					error(contract.id .. " : un contrat build ne doit pas exiger d'employé")
				end
			end
			balance += contract.reward
			Assert.truthy(balance >= 0, contract.id .. " : solde négatif")
		end

		-- Fin du lancement : toute la chaîne de base est construite, le Chef est recruté,
		-- et il reste 50 € au joueur (160 € de récompenses - 110 € de constructions).
		for _, id in ipairs({ "foundation", "walls", "oven", "counter", "display" }) do
			Assert.truthy(owned[id] == true, "construction manquante en fin de lancement : " .. id)
		end
		Assert.equal(employees.chef, 1)
		Assert.equal(balance, 50)
		Assert.equal(Startup.isCompleted(Startup.createCompleted()), true)

		-- Cohérence des déblocages : ce qu'un contrat offre est exigé par ce même contrat.
		for index, contract in Startup.LIST do
			if contract.unlocksConstruction ~= nil then
				local required = false
				for _, requirement in contract.requires do
					if requirement.kind == "construction" and requirement.id == contract.unlocksConstruction then
						required = true
					end
				end
				Assert.truthy(required, contract.id .. " : construction offerte non exigée")
				-- La construction offerte n'est pas gratuite par hasard dans le catalogue.
				Assert.equal(Constructions.ById[contract.unlocksConstruction].price, 0)
			end
			if contract.unlocksEmployee ~= nil then
				local required = false
				for _, requirement in contract.requires do
					if requirement.kind == "employee" and requirement.id == contract.unlocksEmployee then
						required = true
					end
				end
				Assert.truthy(required, contract.id .. " : employé offert non exigé")
				Assert.truthy(index == #Startup.LIST, contract.id .. " : employé offert hors du dernier contrat")
			end
		end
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
