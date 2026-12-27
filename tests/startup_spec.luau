--!strict
--[[
	Tests des contrats de lancement côté règles et sauvegarde (PR #2 : chantier de départ) :
	- nouveau joueur : terrain vide, clear_lot actif (4 gravats), trace_slab (3 piquets) ;
	- repères touchés dans n'importe quel ordre, jamais deux fois, contrat actif seulement ;
	- récompenses versées une seule fois (30 / 30 / 20 / 30 / 30 / 20 = 160 €) ;
	- fondation offerte uniquement pendant first_stone, puis +20 € ;
	- ordre strict, trous sans double récompense, réparation d'un état interrompu ;
	- ancien joueur (legacy) : aucun contrat à rejouer, aucune récompense ;
	- sauvegarde v7 : repères (startup.spots) conservés, invalides retirés, ancien format accepté ;
	- reconnexion : progression partielle et contrats conservés, aucun doublon de récompense ;
	- chaîne complète : 160 € de récompenses, 110 € de constructions, solde final 50 €.
]]

local Assert = require("./assert")
local Fixtures = require("./fixtures")
local Startup = Fixtures.Startup
local Constructions = Fixtures.Constructions
local SaveSchema = Fixtures.SaveSchema
local StartupRules = require("../src/ServerScriptService/StartupRules")

local CONTRACTS = Startup.LIST
local deps = Fixtures.deps
local NOW = Fixtures.NOW
local clone = Fixtures.clone
local countKeys = Fixtures.countKeys

type Player = {
	money: number,
	state: any,
	owned: any,
	employees: any,
	recipes: any,
}

local function newPlayer(): Player
	return {
		money = 0,
		state = Startup.createState(),
		owned = Constructions.createOwned(),
		employees = { chef = 0, serveur = 0 },
		recipes = {},
	}
end

-- Touche un repère comme le ferait StartupService : règle pure puis versement éventuel.
local function touch(player: Player, contractId: string, index: any): (string, number)
	local outcome, reward = StartupRules.touchSpot(player.state, CONTRACTS, contractId, index)
	player.money += reward
	return outcome, reward
end

-- Valide les contrats de tête comme StartupService : règle pure puis versement.
local function reconcile(player: Player): ({ any }, number)
	local advanced, reward =
		StartupRules.reconcile(player.state, CONTRACTS, player.owned, player.employees, player.recipes)
	player.money += reward
	return advanced, reward
end

local function progressOf(player: Player): any
	return StartupRules.getProgress(CONTRACTS, player.state)
end

-- Amène un joueur neuf jusqu'au contrat first_stone (clear_lot et trace_slab validés).
local function reachFirstStone(player: Player)
	for index = 1, 4 do
		touch(player, "clear_lot", index)
	end
	for index = 1, 3 do
		touch(player, "trace_slab", index)
	end
end

-- Simule l'instantané de sauvegarde d'un joueur (SaveService -> PlayerStore -> SaveSchema).
local function savePlayer(player: Player): any
	local profile = Fixtures.newProfile()
	profile.money = player.money
	profile.employees = { chef = player.employees.chef, serveur = player.employees.serveur }
	profile.recipes = clone(player.recipes)
	profile.constructions = clone(player.owned)
	profile.startup = clone(player.state)
	local saveData = {
		money = profile.money,
		upgrades = profile.upgrades,
		employees = profile.employees,
		recipes = profile.recipes,
		daily = profile.daily,
		quests = profile.quests,
		stats = profile.stats,
		reviews = profile.reviews,
		prestige = profile.prestige,
		constructions = profile.constructions,
		zones = profile.zones,
		startup = profile.startup,
	}
	local normalized = SaveSchema.normalizeSaveData(saveData, deps, NOW)
	local base, v7 = SaveSchema.split(normalized, deps)
	-- Aller-retour DataStore simulé (copie profonde comme le stockage réel).
	return { data = clone(base), v7 = clone(v7) }
end

-- Recharge une fiche sauvegardée dans l'état du joueur simulé.
local function loadPlayer(player: Player, record: any): any
	local reloaded = SaveSchema.sanitize(record.data, record.v7, deps, NOW)
	player.money = reloaded.money
	player.state = reloaded.startup
	player.owned = reloaded.constructions
	player.employees = { chef = reloaded.employees.chef, serveur = reloaded.employees.serveur }
	player.recipes = reloaded.recipes
	return reloaded
end

return function(h)
	h:add("nouveau joueur : 0 €, terrain vide, contrat clear_lot actif (0/4)", function()
		local player = newPlayer()
		Assert.equal(player.money, 0)
		Assert.equal(player.state.legacy, false)
		Assert.deepEqual(player.state.completed, {})
		Assert.deepEqual(player.state.spots, {})
		for _, def in Constructions.LIST do
			Assert.equal(player.owned[def.id], false, "construction " .. def.id)
		end
		Assert.equal(player.employees.chef, 0)
		Assert.deepEqual(player.recipes, {})

		local progress = progressOf(player)
		Assert.equal(progress.active.id, "clear_lot")
		Assert.equal(progress.step, 0)
		Assert.equal(progress.total, 6)
		Assert.equal(progress.done, 0)
		Assert.equal(progress.required, 4)
		Assert.falsy(progress.completed)
		Assert.equal(StartupRules.formatGuide(progress, player.owned), "Chantier : Déblayer le terrain (0/4)")
		Assert.falsy(StartupRules.isWaiting(progress, player.owned))
		Assert.isNil(StartupRules.getFreeConstruction(progress.active, player.owned))
	end)

	h:add("clear_lot : n'importe quel ordre, jamais deux fois, +30 € une seule fois", function()
		local player = newPlayer()

		-- Contrat non actif, index invalides, contrat inconnu : rien n'est modifié.
		Assert.equal(touch(player, "trace_slab", 1), "ignored")
		Assert.equal(touch(player, "inconnu", 1), "ignored")
		Assert.equal(touch(player, "clear_lot", 0), "ignored")
		Assert.equal(touch(player, "clear_lot", 5), "ignored")
		Assert.equal(touch(player, "clear_lot", 1.5), "ignored")
		Assert.equal(touch(player, "clear_lot", -1), "ignored")
		local badIndex: any = "1"
		Assert.equal(touch(player, "clear_lot", badIndex), "ignored")
		Assert.equal(touch(player, "clear_lot", math.huge), "ignored")
		Assert.deepEqual(player.state, Startup.createState())
		Assert.equal(player.money, 0)

		-- Ordre libre : le repère 3 puis 1 puis 4 puis 2.
		Assert.equal(touch(player, "clear_lot", 3), "progressed")
		Assert.equal(player.money, 0)
		Assert.equal(StartupRules.countTouched(player.state, "clear_lot"), 1)
		Assert.truthy(StartupRules.isTouched(player.state, "clear_lot", 3))
		Assert.falsy(StartupRules.isTouched(player.state, "clear_lot", 1))
		-- Même repère une seconde fois : ignoré, aucun point de progression en plus.
		Assert.equal(touch(player, "clear_lot", 3), "ignored")
		Assert.equal(StartupRules.countTouched(player.state, "clear_lot"), 1)
		-- Contrat "build" touché comme un repère : ignoré.
		Assert.equal(touch(player, "first_stone", 1), "ignored")

		Assert.equal(touch(player, "clear_lot", 1), "progressed")
		Assert.equal(touch(player, "clear_lot", 4), "progressed")
		local beforeLast = progressOf(player)
		Assert.equal(beforeLast.done, 3)
		Assert.equal(beforeLast.required, 4)
		Assert.equal(StartupRules.formatGuide(beforeLast, player.owned), "Chantier : Déblayer le terrain (3/4)")

		local outcome, reward = touch(player, "clear_lot", 2)
		Assert.equal(outcome, "completed")
		Assert.equal(reward, 30)
		Assert.equal(player.money, 30)
		Assert.equal(player.state.completed.clear_lot, true)
		Assert.isNil(player.state.spots.clear_lot)
		Assert.equal(StartupRules.countTouched(player.state, "clear_lot"), 0)

		-- Contrat validé : plus aucun repère n'est accepté, aucune seconde récompense.
		Assert.equal(touch(player, "clear_lot", 2), "ignored")
		Assert.equal(touch(player, "clear_lot", 1), "ignored")
		Assert.equal(player.money, 30)
		local advanced, extra = reconcile(player)
		Assert.equal(#advanced, 0)
		Assert.equal(extra, 0)
		Assert.equal(player.money, 30)

		local progress = progressOf(player)
		Assert.equal(progress.step, 1)
		Assert.equal(progress.active.id, "trace_slab")
		Assert.equal(progress.done, 0)
		Assert.equal(progress.required, 3)
	end)

	h:add("trace_slab : 3 piquets, +30 €, puis first_stone avec fondation offerte", function()
		local player = newPlayer()
		for index = 1, 4 do
			touch(player, "clear_lot", index)
		end
		Assert.equal(player.money, 30)

		Assert.equal(touch(player, "clear_lot", 1), "ignored")
		Assert.equal(touch(player, "trace_slab", 2), "progressed")
		Assert.equal(touch(player, "trace_slab", 2), "ignored")
		Assert.equal(touch(player, "trace_slab", 4), "ignored")
		Assert.equal(touch(player, "trace_slab", 1), "progressed")
		Assert.equal(player.money, 30)
		Assert.equal(StartupRules.formatGuide(progressOf(player), player.owned), "Chantier : Tracer la dalle (2/3)")

		local outcome, reward = touch(player, "trace_slab", 3)
		Assert.equal(outcome, "completed")
		Assert.equal(reward, 30)
		Assert.equal(player.money, 60)

		local progress = progressOf(player)
		Assert.equal(progress.step, 2)
		Assert.equal(progress.active.id, "first_stone")
		Assert.equal(progress.active.kind, "build")
		Assert.equal(StartupRules.getFreeConstruction(progress.active, player.owned), "foundation")
		Assert.falsy(StartupRules.isWaiting(progress, player.owned))
		Assert.equal(
			StartupRules.formatGuide(progress, player.owned),
			"Chantier : Poser la première pierre — fondation offerte"
		)

		-- La fondation n'est pas encore possédée : first_stone n'est pas validé.
		Assert.falsy(StartupRules.requirementsMet(progress.active, player.owned, player.employees, player.recipes))
		local advanced, extra = reconcile(player)
		Assert.equal(#advanced, 0)
		Assert.equal(extra, 0)
		Assert.equal(player.money, 60)
		Assert.equal(touch(player, "trace_slab", 1), "ignored")
	end)

	h:add("fondation offerte seulement pendant first_stone", function()
		local player = newPlayer()
		Assert.isNil(StartupRules.getFreeConstruction(StartupRules.getActive(CONTRACTS, player.state), player.owned))
		for index = 1, 4 do
			touch(player, "clear_lot", index)
		end
		Assert.isNil(StartupRules.getFreeConstruction(StartupRules.getActive(CONTRACTS, player.state), player.owned))
		for index = 1, 3 do
			touch(player, "trace_slab", index)
		end
		Assert.equal(
			StartupRules.getFreeConstruction(StartupRules.getActive(CONTRACTS, player.state), player.owned),
			"foundation"
		)
		-- Une fois la fondation possédée, elle n'est plus offerte.
		player.owned.foundation = true
		Assert.isNil(StartupRules.getFreeConstruction(StartupRules.getActive(CONTRACTS, player.state), player.owned))
		-- Contrat suivant : plus rien de gratuit (les murs sont payants).
		reconcile(player)
		local active = StartupRules.getActive(CONTRACTS, player.state)
		Assert.equal(active.id, "raise_walls")
		Assert.isNil(StartupRules.getFreeConstruction(active, player.owned))
	end)

	h:add("first_stone : fondation construite, +20 €, arrêt à raise_walls sans doublon", function()
		local player = newPlayer()
		reachFirstStone(player)
		Assert.equal(player.money, 60)

		player.owned.foundation = true
		local advanced, reward = reconcile(player)
		Assert.equal(#advanced, 1)
		Assert.equal(advanced[1].id, "first_stone")
		Assert.equal(advanced[1].reward, 20)
		Assert.equal(reward, 20)
		Assert.equal(player.money, 80)
		Assert.equal(player.state.completed.first_stone, true)

		-- Les murs ne sont pas construits : le chantier s'arrête proprement à raise_walls.
		-- Depuis la PR #3, les murs ont leur bouton d'achat : le contrat n'est plus « en attente ».
		local progress = progressOf(player)
		Assert.equal(progress.step, 3)
		Assert.equal(progress.active.id, "raise_walls")
		Assert.falsy(StartupRules.isWaiting(progress, player.owned))
		Assert.equal(
			StartupRules.formatGuide(progress, player.owned),
			"Chantier : Élever les murs — Construis les murs de la pizzeria."
		)

		local again, extra = reconcile(player)
		Assert.equal(#again, 0)
		Assert.equal(extra, 0)
		Assert.equal(player.money, 80)
		Assert.isNil(StartupRules.getFreeConstruction(progress.active, player.owned))
	end)

	h:add("Chef offert uniquement pendant open_service (règles de contrat)", function()
		local player = newPlayer()
		local employees = { chef = 0, serveur = 0 }
		-- Aucun employé offert sur les cinq premiers contrats, ni sans contrat.
		for id, contract in Startup.ById do
			if id ~= "open_service" then
				Assert.isNil(StartupRules.getFreeEmployee(contract, employees), "contrat " .. id)
			end
		end
		Assert.isNil(StartupRules.getFreeEmployee(nil, employees))
		local openService = Startup.get("open_service")
		Assert.isNil(StartupRules.getFreeEmployee(openService, nil))
		Assert.equal(StartupRules.getFreeEmployee(openService, employees), "chef")

		-- Guide et attente : Chef signalé offert, poste de recrutement disponible.
		local progress = {
			active = openService,
			step = 5,
			total = 6,
			done = 0,
			required = 0,
			completed = false,
		}
		Assert.equal(
			StartupRules.formatGuide(progress, player.owned, employees),
			"Chantier : Ouvrir le service — Chef offert"
		)
		Assert.falsy(StartupRules.isWaiting(progress, player.owned, employees))
		-- Une fois le Chef recruté, il n'est plus offert.
		employees.chef = 1
		Assert.isNil(StartupRules.getFreeEmployee(openService, employees))
		Assert.equal(
			StartupRules.formatGuide(progress, player.owned, employees),
			"Chantier : Ouvrir le service — Installe le présentoir et recrute ton premier Chef (offert)."
		)
	end)

	h:add("ordre strict : des constructions achetées trop tôt ne valident rien avant la fondation", function()
		local player = newPlayer()
		player.owned.walls = true
		player.owned.oven = true
		player.owned.counter = true
		player.owned.display = true
		player.employees.chef = 1

		local advanced, reward = reconcile(player)
		Assert.equal(#advanced, 0)
		Assert.equal(reward, 0)
		Assert.equal(player.money, 0)
		Assert.equal(StartupRules.getActive(CONTRACTS, player.state).id, "clear_lot")

		for index = 1, 4 do
			touch(player, "clear_lot", index)
		end
		for index = 1, 3 do
			touch(player, "trace_slab", index)
		end
		Assert.equal(player.money, 60)
		-- Sans fondation, rien ne se valide, même avec tout le reste.
		Assert.equal(#reconcile(player), 0)
		Assert.equal(player.money, 60)

		-- La fondation posée, tout se valide dans l'ordre, en une passe, une seule fois.
		player.owned.foundation = true
		local done, totalReward = reconcile(player)
		Assert.equal(#done, 4)
		Assert.equal(done[1].id, "first_stone")
		Assert.equal(done[2].id, "raise_walls")
		Assert.equal(done[3].id, "kitchen")
		Assert.equal(done[4].id, "open_service")
		Assert.equal(totalReward, 100)
		Assert.equal(player.money, 160)
		Assert.truthy(progressOf(player).completed)
		Assert.equal(#reconcile(player), 0)
		Assert.equal(player.money, 160)
	end)

	h:add("conditions requires : constructions, niveau d'employé et recette", function()
		local owned = Constructions.createOwned()
		local employees = { chef = 0, serveur = 0 }
		local openService = Startup.get("open_service")
		local kitchen = Startup.get("kitchen")

		Assert.falsy(StartupRules.requirementsMet(openService, owned, employees, {}))
		owned.display = true
		Assert.falsy(StartupRules.requirementsMet(openService, owned, employees, {}))
		employees.chef = 1
		Assert.truthy(StartupRules.requirementsMet(openService, owned, employees, {}))
		Assert.equal(employees.serveur, 0)

		Assert.falsy(StartupRules.requirementsMet(kitchen, owned, employees, {}))
		owned.oven = true
		Assert.falsy(StartupRules.requirementsMet(kitchen, owned, employees, {}))
		owned.counter = true
		Assert.truthy(StartupRules.requirementsMet(kitchen, owned, employees, {}))

		-- Condition de recette (aucun contrat actuel n'en utilise) et condition inconnue.
		local recipeContract: any = {
			id = "synthetic_recipe",
			title = "Recette",
			description = "Test",
			kind = "hire",
			requires = { { kind = "recipe", id = "Pepperoni" } },
			reward = 0,
		}
		Assert.falsy(StartupRules.requirementsMet(recipeContract, owned, employees, nil))
		Assert.falsy(StartupRules.requirementsMet(recipeContract, owned, employees, { Pepperoni = false }))
		Assert.truthy(StartupRules.requirementsMet(recipeContract, owned, employees, { Pepperoni = true }))

		local levelTwo: any = {
			id = "synthetic_employee",
			title = "Employé",
			description = "Test",
			kind = "hire",
			requires = { { kind = "employee", id = "chef", level = 2 } },
			reward = 0,
		}
		Assert.falsy(StartupRules.requirementsMet(levelTwo, owned, employees, {}))
		employees.chef = 2
		Assert.truthy(StartupRules.requirementsMet(levelTwo, owned, employees, {}))

		local unknownKind: any = {
			id = "synthetic_unknown",
			title = "Inconnu",
			description = "Test",
			kind = "build",
			requires = { { kind = "inconnu", id = "x" } },
			reward = 0,
		}
		Assert.falsy(StartupRules.requirementsMet(unknownKind, owned, employees, {}))
		Assert.isNil(StartupRules.getFreeConstruction(nil, owned))
	end)

	h:add("chaîne complète : 160 € de récompenses, 110 € de constructions, solde final 50 €", function()
		local player = newPlayer()
		local totalRewards = 0
		local totalSpent = 0
		local function pay(id: string)
			local price = Constructions.getPrice(id)
			Assert.equal(price, Constructions.ById[id].price)
			Assert.truthy(player.money >= (price or math.huge), "solde insuffisant pour " .. id)
			player.money -= price or 0
			totalSpent += price or 0
		end

		-- 1. clear_lot : 4 gravats, +30 €.
		for index = 1, 4 do
			local _, reward = touch(player, "clear_lot", index)
			totalRewards += reward
		end
		Assert.equal(player.money, 30)

		-- 2. trace_slab : 3 piquets, +30 €.
		for index = 1, 3 do
			local _, reward = touch(player, "trace_slab", index)
			totalRewards += reward
		end
		Assert.equal(player.money, 60)

		-- 3. first_stone : fondation gratuite (offerte pendant le contrat), +20 €.
		Assert.equal(Constructions.getPrice("foundation"), 0)
		Assert.equal(
			StartupRules.getFreeConstruction(StartupRules.getActive(CONTRACTS, player.state), player.owned),
			"foundation"
		)
		player.owned.foundation = true
		local _, firstStoneReward = reconcile(player)
		totalRewards += firstStoneReward
		Assert.equal(player.money, 80)

		-- 4. raise_walls : murs 25 €, +30 €.
		Assert.equal(StartupRules.getActive(CONTRACTS, player.state).id, "raise_walls")
		pay("walls")
		player.owned.walls = true
		local _, wallsReward = reconcile(player)
		totalRewards += wallsReward
		Assert.equal(player.money, 85)

		-- 5. kitchen : four 40 € + comptoir 25 €, +30 €.
		Assert.equal(StartupRules.getActive(CONTRACTS, player.state).id, "kitchen")
		pay("oven")
		player.owned.oven = true
		pay("counter")
		player.owned.counter = true
		local _, kitchenReward = reconcile(player)
		totalRewards += kitchenReward
		Assert.equal(player.money, 50)

		-- 6. open_service : présentoir 20 € + Chef niveau 1 offert, +20 €.
		Assert.equal(StartupRules.getActive(CONTRACTS, player.state).id, "open_service")
		pay("display")
		player.owned.display = true
		player.employees.chef = 1
		local _, serviceReward = reconcile(player)
		totalRewards += serviceReward
		Assert.equal(player.money, 50)

		Assert.equal(totalRewards, 160)
		Assert.equal(totalSpent, 110)
		Assert.equal(player.money, 50)
		local progress = progressOf(player)
		Assert.truthy(progress.completed)
		Assert.equal(progress.step, 6)
		Assert.isNil(progress.active)
		Assert.equal(StartupRules.formatGuide(progress, player.owned), "Chantier terminé !")
		Assert.falsy(StartupRules.isWaiting(progress, player.owned))
		for _, contract in CONTRACTS do
			Assert.equal(player.state.completed[contract.id], true, "contrat " .. contract.id)
		end
		Assert.deepEqual(player.state.spots, {})
		Assert.equal(countKeys(player.state.completed), 6)

		-- Plus rien à verser ensuite.
		local again, extra = reconcile(player)
		Assert.equal(#again, 0)
		Assert.equal(extra, 0)
		Assert.equal(player.money, 50)
	end)

	h:add("ancien joueur (legacy) : contrats terminés, aucune récompense, repères ignorés", function()
		local player = newPlayer()
		player.state = { completed = Startup.createCompleted(), legacy = true, spots = {} }
		local progress = progressOf(player)
		Assert.truthy(progress.completed)
		Assert.equal(progress.step, 6)
		Assert.isNil(progress.active)
		Assert.equal(StartupRules.formatGuide(progress, player.owned), "Chantier terminé !")

		Assert.equal(touch(player, "clear_lot", 1), "ignored")
		local advanced, reward = reconcile(player)
		Assert.equal(#advanced, 0)
		Assert.equal(reward, 0)
		Assert.equal(player.money, 0)
		Assert.deepEqual(player.state.spots, {})

		-- État legacy incomplet (donnée abîmée) : tout est marqué validé sans aucun versement.
		local broken = { completed = { clear_lot = true }, legacy = true, spots = { clear_lot = { [1] = true } } }
		local done, brokenReward = StartupRules.reconcile(broken, CONTRACTS, player.owned, player.employees, {})
		Assert.equal(#done, 0)
		Assert.equal(brokenReward, 0)
		for _, contract in CONTRACTS do
			Assert.equal(broken.completed[contract.id], true, "legacy " .. contract.id)
		end
		Assert.deepEqual(broken.spots, {})
	end)

	h:add("réparation : tous les repères touchés sans contrat validé → une seule récompense", function()
		local player = newPlayer()
		player.state = {
			completed = {},
			legacy = false,
			spots = { clear_lot = { [1] = true, [2] = true, [3] = true, [4] = true } },
		}
		local advanced, reward = reconcile(player)
		Assert.equal(#advanced, 1)
		Assert.equal(advanced[1].id, "clear_lot")
		Assert.equal(reward, 30)
		Assert.equal(player.money, 30)
		Assert.equal(player.state.completed.clear_lot, true)
		Assert.isNil(player.state.spots.clear_lot)
		Assert.equal(StartupRules.getActive(CONTRACTS, player.state).id, "trace_slab")

		-- Réconciliation suivante : rien de plus.
		local again, extra = reconcile(player)
		Assert.equal(#again, 0)
		Assert.equal(extra, 0)
		-- Et le contrat suivant reste payable normalement.
		for index = 1, 3 do
			touch(player, "trace_slab", index)
		end
		Assert.equal(player.money, 60)
	end)

	h:add("trou dans les contrats validés : pas de double récompense, suite dans l'ordre", function()
		local player = newPlayer()
		player.state.completed = { clear_lot = true, kitchen = true }
		player.owned.foundation = true
		player.owned.walls = true
		player.owned.oven = true
		player.owned.counter = true
		player.owned.display = true
		player.employees.chef = 1

		-- trace_slab n'est pas validé : rien ne progresse, kitchen n'est pas repayé.
		local blocked, blockedReward = reconcile(player)
		Assert.equal(#blocked, 0)
		Assert.equal(blockedReward, 0)
		Assert.equal(StartupRules.getActive(CONTRACTS, player.state).id, "trace_slab")

		for index = 1, 3 do
			touch(player, "trace_slab", index)
		end
		Assert.equal(player.money, 30)
		local done, reward = reconcile(player)
		local ids: { string } = {}
		for _, contract in done do
			table.insert(ids, contract.id)
		end
		-- first_stone (+20), raise_walls (+30), kitchen déjà validé (0), open_service (+20).
		Assert.deepEqual(ids, { "first_stone", "raise_walls", "open_service" })
		Assert.equal(reward, 70)
		Assert.equal(player.money, 100)
		Assert.truthy(progressOf(player).completed)
		Assert.equal(#reconcile(player), 0)
	end)

	h:add("sauvegarde v7 : repères valides conservés, invalides et contrats validés retirés", function()
		local rawV7 = {
			schema = 1,
			constructions = { foundation = true },
			zones = { base = true },
			startup = {
				completed = { clear_lot = true },
				legacy = false,
				spots = {
					-- Contrat déjà validé : ses repères ne doivent pas rester.
					clear_lot = { [1] = true, [2] = true },
					-- Index valides 1, 3 seulement (4 hors contrat, 0 hors plage, clés non numériques, valeur non booléenne).
					trace_slab = { [1] = true, [3] = true, [4] = true, [0] = true, [-1] = true, x = true, [2] = false },
					-- Contrat "build" ou inconnu : ignorés.
					first_stone = { [1] = true },
					inconnu = { [1] = true },
				},
			},
		}
		local data = SaveSchema.sanitize({ version = 7, money = 45 }, rawV7, deps, NOW)
		Assert.equal(data.money, 45)
		Assert.equal(data.constructions.foundation, true)
		Assert.equal(data.startup.completed.clear_lot, true)
		Assert.equal(data.startup.completed.trace_slab, false)
		Assert.equal(data.startup.legacy, false)
		Assert.deepEqual(data.startup.spots, { trace_slab = { [1] = true, [3] = true } })
		Assert.equal(countKeys(data.startup.spots), 1)
	end)

	h:add("sauvegarde v7 : ancien format sans spots accepté, legacy sans repères", function()
		-- Fiche v7 d'avant la PR #2 (startup sans champ spots) : toujours valide, schéma 1.
		local oldV7 = {
			schema = 1,
			constructions = { foundation = true },
			zones = { base = true },
			startup = { completed = { clear_lot = true }, legacy = false },
		}
		Assert.truthy(SaveSchema.hasValidV7Block(oldV7))
		local data = SaveSchema.sanitize({ version = 7, money = 12 }, oldV7, deps, NOW)
		Assert.equal(data.money, 12)
		Assert.equal(data.startup.completed.clear_lot, true)
		Assert.deepEqual(data.startup.spots, {})
		Assert.equal(data.startup.legacy, false)

		-- Fiche legacy avec des repères parasites : tout est validé, aucun repère gardé.
		local legacyV7 = {
			schema = 1,
			constructions = {},
			zones = { base = true },
			startup = { completed = {}, legacy = true, spots = { clear_lot = { [1] = true } } },
		}
		local legacyData = SaveSchema.sanitize({ version = 7, money = 300 }, legacyV7, deps, NOW)
		Assert.equal(legacyData.startup.legacy, true)
		Assert.deepEqual(legacyData.startup.spots, {})
		for _, contract in CONTRACTS do
			Assert.equal(legacyData.startup.completed[contract.id], true, "legacy " .. contract.id)
		end
		Assert.equal(legacyData.constructions.foundation, true)
		Assert.equal(legacyData.constructions.oven, true)
	end)

	h:add("split, normalizeSaveData et samePlayerData incluent les repères touchés", function()
		local profile = Fixtures.newProfile()
		profile.money = 12
		profile.startup.spots = { clear_lot = { [2] = true, [4] = true } }
		local base, v7 = SaveSchema.split(profile, deps)
		Assert.deepEqual(v7.startup.spots, { clear_lot = { [2] = true, [4] = true } })
		Assert.deepEqual(base.startup, nil) -- les contrats restent dans record.v7 uniquement
		Assert.equal(v7.startup.completed.clear_lot, false)

		local reloaded = SaveSchema.sanitize(clone(base), clone(v7), deps, NOW)
		Assert.deepEqual(reloaded.startup.spots, { clear_lot = { [2] = true, [4] = true } })
		Assert.truthy(SaveSchema.samePlayerData(clone(base), clone(v7), reloaded, deps, NOW))

		-- Un repère en plus change la fiche : la garde « réponse perdue » ne les confond pas.
		local other = Fixtures.clone(reloaded)
		other.startup.spots = { clear_lot = { [1] = true } }
		Assert.falsy(SaveSchema.samePlayerData(clone(base), clone(v7), other, deps, NOW))
		local otherSame = Fixtures.clone(reloaded)
		otherSame.startup.spots = { clear_lot = { [4] = true, [2] = true } }
		Assert.truthy(SaveSchema.samePlayerData(clone(base), clone(v7), otherSame, deps, NOW))

		-- Contrat validé : ses repères ne sont jamais écrits.
		local finished = Fixtures.clone(profile)
		finished.startup.completed.clear_lot = true
		local _, finishedV7 = SaveSchema.split(finished, deps)
		Assert.deepEqual(finishedV7.startup.spots, {})

		-- normalizeSaveData (utilisé par PlayerStore à l'écriture) conserve les repères.
		local saveData = SaveSchema.split(profile, deps)
		local normalized = SaveSchema.normalizeSaveData({
			money = profile.money,
			upgrades = profile.upgrades,
			employees = profile.employees,
			recipes = profile.recipes,
			daily = profile.daily,
			quests = profile.quests,
			stats = profile.stats,
			reviews = profile.reviews,
			prestige = profile.prestige,
			constructions = profile.constructions,
			zones = profile.zones,
			startup = profile.startup,
		}, deps, NOW)
		Assert.equal(normalized.money, 12)
		Assert.deepEqual(normalized.startup.spots, { clear_lot = { [2] = true, [4] = true } })
		local _, normalizedV7 = SaveSchema.split(normalized, deps)
		Assert.deepEqual(normalizedV7.startup, v7.startup)
		Assert.falsy(saveData == nil)

		-- Un appelant sans champ spots (ancien SaveData) reste accepté.
		local noSpots = SaveSchema.normalizeSaveData({
			money = 5,
			upgrades = profile.upgrades,
			employees = profile.employees,
			recipes = profile.recipes,
			daily = profile.daily,
			quests = profile.quests,
			stats = profile.stats,
			reviews = profile.reviews,
			prestige = profile.prestige,
			constructions = profile.constructions,
			zones = profile.zones,
			startup = { completed = {}, legacy = false },
		}, deps, NOW)
		Assert.equal(noSpots.money, 5)
		Assert.deepEqual(noSpots.startup.spots, {})
	end)

	h:add("reconnexion : progression partielle et contrats conservés, aucun doublon", function()
		local player = newPlayer()
		-- 2 gravats sur 4 puis déconnexion : la sauvegarde de départ contient les repères touchés.
		Assert.equal(touch(player, "clear_lot", 1), "progressed")
		Assert.equal(touch(player, "clear_lot", 3), "progressed")
		local record = savePlayer(player)
		Assert.deepEqual(record.v7.startup.spots, { clear_lot = { [1] = true, [3] = true } })
		Assert.equal(record.data.money, 0)

		-- Reconnexion : on retrouve exactement les mêmes repères, sans récompense.
		local reloaded = loadPlayer(player, record)
		Assert.equal(reloaded.money, 0)
		Assert.deepEqual(player.state.spots, { clear_lot = { [1] = true, [3] = true } })
		Assert.equal(StartupRules.countTouched(player.state, "clear_lot"), 2)
		Assert.equal(progressOf(player).done, 2)
		Assert.equal(#reconcile(player), 0)
		Assert.equal(player.money, 0)

		-- Un repère déjà touché avant la déconnexion reste refusé.
		Assert.equal(touch(player, "clear_lot", 1), "ignored")
		Assert.equal(touch(player, "clear_lot", 4), "progressed")
		local outcome, reward = touch(player, "clear_lot", 2)
		Assert.equal(outcome, "completed")
		Assert.equal(reward, 30)
		Assert.equal(player.money, 30)

		-- Le contrat validé est sauvegardé sans repères ; une nouvelle reconnexion ne recredite rien.
		record = savePlayer(player)
		Assert.equal(record.data.money, 30)
		Assert.equal(record.v7.startup.completed.clear_lot, true)
		Assert.deepEqual(record.v7.startup.spots, {})
		loadPlayer(player, record)
		Assert.equal(player.money, 30)
		Assert.equal(player.state.completed.clear_lot, true)
		Assert.deepEqual(player.state.spots, {})
		Assert.equal(#reconcile(player), 0)
		Assert.equal(player.money, 30)

		-- Piquets : 1 touché, déconnexion, reprise, suite et fin.
		Assert.equal(touch(player, "trace_slab", 2), "progressed")
		record = savePlayer(player)
		loadPlayer(player, record)
		Assert.deepEqual(player.state.spots, { trace_slab = { [2] = true } })
		Assert.equal(touch(player, "trace_slab", 2), "ignored")
		Assert.equal(touch(player, "trace_slab", 1), "progressed")
		local finalOutcome, finalReward = touch(player, "trace_slab", 3)
		Assert.equal(finalOutcome, "completed")
		Assert.equal(finalReward, 30)
		Assert.equal(player.money, 60)

		-- Fondation construite et first_stone validé : sauvegardés et rechargés sans nouveau versement.
		player.owned.foundation = true
		local advanced, firstStoneReward = reconcile(player)
		Assert.equal(#advanced, 1)
		Assert.equal(firstStoneReward, 20)
		Assert.equal(player.money, 80)
		record = savePlayer(player)
		Assert.equal(record.data.money, 80)
		Assert.equal(record.v7.constructions.foundation, true)
		Assert.equal(record.v7.startup.completed.first_stone, true)
		loadPlayer(player, record)
		Assert.equal(player.money, 80)
		Assert.equal(player.owned.foundation, true)
		Assert.equal(StartupRules.getActive(CONTRACTS, player.state).id, "raise_walls")
		Assert.equal(#reconcile(player), 0)
		Assert.equal(player.money, 80)
		-- Reprendre un contrat "spots" déjà validé après rechargement reste impossible.
		Assert.equal(touch(player, "clear_lot", 1), "ignored")
		Assert.equal(player.money, 80)
	end)

	h:add("copie d'état : identifiants et index inconnus retirés, legacy sans repères", function()
		local source: any = {
			completed = { clear_lot = true, inconnu = true },
			legacy = false,
			spots = {
				clear_lot = { [1] = true },
				trace_slab = { [1] = true, [2] = false, [4] = true, [0] = true, foo = true },
				first_stone = { [1] = true },
				inconnu = { [1] = true },
			},
		}
		local copy = StartupRules.copyState(source, CONTRACTS)
		Assert.equal(countKeys(copy.completed), 6)
		Assert.equal(copy.completed.clear_lot, true)
		Assert.equal(copy.completed.trace_slab, false)
		Assert.isNil(copy.completed.inconnu)
		Assert.deepEqual(copy.spots, { trace_slab = { [1] = true } })
		Assert.equal(copy.legacy, false)

		-- Copie profonde : modifier la copie ne touche pas la source.
		copy.spots.trace_slab[2] = true
		Assert.equal(source.spots.trace_slab[2], false)
		Assert.equal(source.completed.inconnu, true)

		-- Legacy : tous les contrats validés, aucun repère conservé.
		local legacyCopy = StartupRules.copyState({
			completed = { clear_lot = true },
			legacy = true,
			spots = { trace_slab = { [1] = true } },
		}, CONTRACTS)
		Assert.equal(legacyCopy.legacy, true)
		Assert.deepEqual(legacyCopy.spots, {})
		for _, contract in CONTRACTS do
			Assert.equal(legacyCopy.completed[contract.id], true, "legacy " .. contract.id)
		end
	end)
end
