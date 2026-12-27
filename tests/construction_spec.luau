--!strict
--[[
	Tests des boutons physiques de construction du chantier (PR #3) :
	- catalogue, boutons du contrat actif et prix serveur (0 / 25 / 40 / 25 / 20) ;
	- achat valide, achat refusé (argent, déjà possédée, prérequis, progression) ;
	- gardes serveur : propriétaire, parcelle, legacy, distance, anti-spam ;
	- double interaction et double débit impossibles ;
	- Chef niveau 1 offert uniquement pendant open_service, une seule fois ;
	- constructions optionnelles jamais proposées pendant le chantier ;
	- sauvegarde, reconnexion, reconstruction sans doublon ;
	- compatibilité legacy ;
	- chaîne complète : 160 € de récompenses, 110 € dépensés, solde final 50 €.
]]

local Assert = require("./assert")
local Fixtures = require("./fixtures")
local Startup = Fixtures.Startup
local Constructions = Fixtures.Constructions
local SaveSchema = Fixtures.SaveSchema
local StartupRules = require("../src/ServerScriptService/StartupRules")
local ConstructionRules = require("../src/ServerScriptService/ConstructionRules")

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

-- Gardes d'une interaction de bouton, acceptées par défaut (comme ConstructionService).
local function makeGuard(overrides: any?): any
	local guard = {
		ownerMatches = true,
		plotKind = "startup",
		nearEnough = true,
		cooldownReady = true,
		legacy = false,
	}
	if overrides then
		for key, value in overrides do
			guard[key] = value
		end
	end
	return guard
end

-- Tente un achat de construction exactement comme ConstructionService : mêmes gardes,
-- mêmes règles pures, même prix serveur, puis application (débit, possession, contrats).
-- Renvoie (accepté, motif de refus, prix payé).
local function tryBuild(player: Player, id: string, guardOverrides: any?): (boolean, string?, number?)
	local guardReason = ConstructionRules.checkInteraction(makeGuard(guardOverrides))
	if guardReason ~= nil then
		return false, guardReason, nil
	end
	local active = StartupRules.getActive(CONTRACTS, player.state)
	local reason = ConstructionRules.checkConstruction(Constructions, id, player.owned, player.money, active)
	if reason ~= nil then
		return false, reason, nil
	end
	local price = ConstructionRules.getPrice(Constructions, id, ConstructionRules.isFree(active, id)) or 0
	player.money -= price
	player.owned[id] = true
	local _, reward = StartupRules.reconcile(player.state, CONTRACTS, player.owned, player.employees, player.recipes)
	player.money += reward
	return true, nil, price
end

-- Tente le recrutement gratuit du Chef comme ConstructionService.onEmployeeTriggered.
local function tryHireChef(player: Player, guardOverrides: any?): (boolean, string?)
	local guardReason = ConstructionRules.checkInteraction(makeGuard(guardOverrides))
	if guardReason ~= nil then
		return false, guardReason
	end
	local active = StartupRules.getActive(CONTRACTS, player.state)
	local reason = ConstructionRules.checkFreeEmployee(active, "chef", player.employees)
	if reason ~= nil then
		return false, reason
	end
	player.employees.chef = 1
	local _, reward = StartupRules.reconcile(player.state, CONTRACTS, player.owned, player.employees, player.recipes)
	player.money += reward
	return true, nil
end

local function touch(player: Player, contractId: string, index: number): (string, number)
	local outcome, reward = StartupRules.touchSpot(player.state, CONTRACTS, contractId, index)
	player.money += reward
	return outcome, reward
end

local function touchAll(player: Player, contractId: string, count: number)
	for index = 1, count do
		touch(player, contractId, index)
	end
end

local function reconcileNow(player: Player): number
	local _, reward = StartupRules.reconcile(player.state, CONTRACTS, player.owned, player.employees, player.recipes)
	player.money += reward
	return reward
end

local function activeId(player: Player): string
	local active = StartupRules.getActive(CONTRACTS, player.state)
	return if active then active.id else ""
end

-- Amène un joueur neuf à raise_walls (gravats, piquets, fondation offerte construite).
local function reachWalls(player: Player)
	touchAll(player, "clear_lot", 4)
	touchAll(player, "trace_slab", 3)
	local ok, reason, price = tryBuild(player, "foundation")
	Assert.truthy(ok, "fondation : " .. tostring(reason))
	Assert.equal(price, 0)
end

-- Amène un joueur neuf à kitchen (murs construits).
local function reachKitchen(player: Player)
	reachWalls(player)
	local ok, reason, price = tryBuild(player, "walls")
	Assert.truthy(ok, "murs : " .. tostring(reason))
	Assert.equal(price, 25)
end

-- Amène un joueur neuf à open_service (four et comptoir construits).
local function reachOpenService(player: Player)
	reachKitchen(player)
	local okOven, reasonOven, priceOven = tryBuild(player, "oven")
	Assert.truthy(okOven, "four : " .. tostring(reasonOven))
	Assert.equal(priceOven, 40)
	local okCounter, reasonCounter, priceCounter = tryBuild(player, "counter")
	Assert.truthy(okCounter, "comptoir : " .. tostring(reasonCounter))
	Assert.equal(priceCounter, 25)
end

-- Simule l'instantané de sauvegarde d'un joueur (SaveService -> PlayerStore -> SaveSchema).
local function savePlayer(player: Player): any
	local profile = Fixtures.newProfile()
	profile.money = player.money
	profile.employees = { chef = player.employees.chef, serveur = player.employees.serveur }
	profile.recipes = clone(player.recipes)
	profile.constructions = clone(player.owned)
	profile.startup = clone(player.state)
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
	h:add("catalogue et prix serveur : 0 / 25 / 40 / 25 / 20, boutons du contrat actif", function()
		Assert.equal(ConstructionRules.getPrice(Constructions, "foundation", false), 0)
		Assert.equal(ConstructionRules.getPrice(Constructions, "walls", false), 25)
		Assert.equal(ConstructionRules.getPrice(Constructions, "oven", false), 40)
		Assert.equal(ConstructionRules.getPrice(Constructions, "counter", false), 25)
		Assert.equal(ConstructionRules.getPrice(Constructions, "display", false), 20)
		Assert.equal(ConstructionRules.getPrice(Constructions, "windows", false), 20)
		Assert.isNil(ConstructionRules.getPrice(Constructions, "inconnu", false))
		Assert.equal(ConstructionRules.getPrice(Constructions, "walls", true), 0)
		Assert.deepEqual(ConstructionRules.PROGRESSION_IDS, { "foundation", "walls", "oven", "counter", "display" })

		Assert.deepEqual(ConstructionRules.getOfferedIds(Startup.get("clear_lot")), {})
		Assert.deepEqual(ConstructionRules.getOfferedIds(Startup.get("trace_slab")), {})
		Assert.deepEqual(ConstructionRules.getOfferedIds(Startup.get("first_stone")), { "foundation" })
		Assert.deepEqual(ConstructionRules.getOfferedIds(Startup.get("raise_walls")), { "walls" })
		Assert.deepEqual(ConstructionRules.getOfferedIds(Startup.get("kitchen")), { "oven", "counter" })
		Assert.deepEqual(ConstructionRules.getOfferedIds(Startup.get("open_service")), { "display" })
		Assert.deepEqual(ConstructionRules.getOfferedIds(nil), {})

		-- Offre gratuite : seule la fondation pendant first_stone.
		Assert.truthy(ConstructionRules.isFree(Startup.get("first_stone"), "foundation"))
		Assert.falsy(ConstructionRules.isFree(Startup.get("first_stone"), "walls"))
		Assert.falsy(ConstructionRules.isFree(Startup.get("raise_walls"), "walls"))
		Assert.falsy(ConstructionRules.isFree(Startup.get("kitchen"), "oven"))
		Assert.falsy(ConstructionRules.isFree(Startup.get("open_service"), "display"))
		Assert.falsy(ConstructionRules.isFree(nil, "foundation"))

		-- Les six contrats ne demandent et n'offrent que les cinq constructions de progression.
		local progression: { [string]: boolean } = {}
		for _, id in ConstructionRules.PROGRESSION_IDS do
			progression[id] = true
		end
		for _, contract in CONTRACTS do
			for _, requirement in contract.requires do
				if requirement.kind == "construction" then
					Assert.truthy(progression[requirement.id] == true, contract.id .. " -> " .. requirement.id)
				end
			end
			for _, id in ConstructionRules.getOfferedIds(contract) do
				Assert.truthy(progression[id] == true, "bouton hors progression : " .. id)
			end
		end
	end)

	h:add("achat valide et achat refusé : murs payants pendant raise_walls", function()
		local player = newPlayer()
		reachWalls(player)
		Assert.equal(activeId(player), "raise_walls")
		Assert.equal(player.money, 80)

		-- Construction inconnue : refusée, rien ne change.
		local okUnknown, reasonUnknown = tryBuild(player, "inconnu")
		Assert.falsy(okUnknown)
		Assert.equal(reasonUnknown, "unknown")
		Assert.equal(player.money, 80)

		-- Achat valide des murs : 25 € débités, contrat raise_walls validé (+30 €).
		local ok, reason, price = tryBuild(player, "walls")
		Assert.truthy(ok, "murs : " .. tostring(reason))
		Assert.isNil(reason)
		Assert.equal(price, 25)
		Assert.equal(player.owned.walls, true)
		Assert.equal(player.state.completed.raise_walls, true)
		Assert.equal(player.money, 85)
		Assert.equal(activeId(player), "kitchen")

		-- Achat refusé : déjà possédée, aucun second débit, aucune seconde récompense.
		local okAgain, reasonAgain, priceAgain = tryBuild(player, "walls")
		Assert.falsy(okAgain)
		Assert.equal(reasonAgain, "owned")
		Assert.isNil(priceAgain)
		Assert.equal(player.money, 85)
		Assert.equal(reconcileNow(player), 0)
		Assert.equal(player.money, 85)
	end)

	h:add("argent insuffisant : refus sans débit ni possession", function()
		local player = newPlayer()
		reachKitchen(player)
		Assert.equal(activeId(player), "kitchen")
		Assert.equal(player.money, 85)

		player.money = 39
		local ok, reason, price = tryBuild(player, "oven")
		Assert.falsy(ok)
		Assert.equal(reason, "money")
		Assert.isNil(price)
		Assert.equal(player.money, 39)
		Assert.falsy(player.owned.oven)
		Assert.equal(activeId(player), "kitchen")
		Assert.equal(countKeys(player.state.completed), 4)

		-- Exactement le prix : accepté, solde à 0 (le contrat attend encore le comptoir).
		player.money = 40
		local okExact, reasonExact, priceExact = tryBuild(player, "oven")
		Assert.truthy(okExact, "four : " .. tostring(reasonExact))
		Assert.equal(priceExact, 40)
		Assert.equal(player.money, 0)
		Assert.equal(player.owned.oven, true)
		Assert.equal(activeId(player), "kitchen")

		-- Comptoir à 25 € sans argent : refusé.
		local okCounter, reasonCounter = tryBuild(player, "counter")
		Assert.falsy(okCounter)
		Assert.equal(reasonCounter, "money")
		Assert.equal(player.money, 0)
		Assert.falsy(player.owned.counter)
	end)

	h:add("double interaction : anti-spam et achat unique, aucun double débit", function()
		local player = newPlayer()
		reachWalls(player)

		-- Deuxième déclenchement trop rapide : anti-spam, rien ne change.
		local okCooldown, reasonCooldown = tryBuild(player, "walls", { cooldownReady = false })
		Assert.falsy(okCooldown)
		Assert.equal(reasonCooldown, "cooldown")
		Assert.equal(player.money, 80)
		Assert.falsy(player.owned.walls)

		local ok, _, price = tryBuild(player, "walls")
		Assert.truthy(ok)
		Assert.equal(price, 25)
		Assert.equal(player.money, 85)

		-- Deuxième déclenchement après le délai : déjà possédée, aucun double débit.
		local okSecond, reasonSecond = tryBuild(player, "walls")
		Assert.falsy(okSecond)
		Assert.equal(reasonSecond, "owned")
		Assert.equal(player.money, 85)
		Assert.equal(countKeys(player.state.completed), 4)
		Assert.equal(reconcileNow(player), 0)
		Assert.equal(player.money, 85)
	end)

	h:add("gardes serveur : propriétaire, parcelle, legacy, distance et anti-spam", function()
		Assert.isNil(ConstructionRules.checkInteraction(makeGuard()))
		Assert.equal(ConstructionRules.checkInteraction(makeGuard({ ownerMatches = false })), "owner")
		Assert.equal(ConstructionRules.checkInteraction(makeGuard({ plotKind = "legacy" })), "plot")
		Assert.equal(ConstructionRules.checkInteraction(makeGuard({ legacy = true })), "legacy")
		Assert.equal(ConstructionRules.checkInteraction(makeGuard({ nearEnough = false })), "distance")
		Assert.equal(ConstructionRules.checkInteraction(makeGuard({ cooldownReady = false })), "cooldown")
		-- Un joueur qui n'est pas propriétaire est refusé avant même la parcelle, le legacy ou la distance.
		Assert.equal(
			ConstructionRules.checkInteraction(makeGuard({ ownerMatches = false, plotKind = "legacy", legacy = true })),
			"owner"
		)

		local player = newPlayer()
		reachWalls(player)
		-- Mauvais propriétaire, autre parcelle, ancien joueur, joueur éloigné : aucun débit.
		local cases = {
			{ name = "propriétaire", guard = { ownerMatches = false }, reason = "owner" },
			{ name = "parcelle", guard = { plotKind = "legacy" }, reason = "plot" },
			{ name = "legacy", guard = { legacy = true }, reason = "legacy" },
			{ name = "distance", guard = { nearEnough = false }, reason = "distance" },
		}
		for _, case in cases do
			local ok, reason = tryBuild(player, "walls", case.guard)
			Assert.falsy(ok, case.name)
			Assert.equal(reason, case.reason, case.name)
		end
		Assert.equal(player.money, 80)
		Assert.falsy(player.owned.walls)
		Assert.equal(activeId(player), "raise_walls")
	end)

	h:add("progression non autorisée : construction hors contrat actif ou prérequis manquants", function()
		-- Nouveau joueur avec de l'argent (récompense quotidienne, pack Robux...) pendant clear_lot :
		-- aucune construction n'est proposée.
		local player = newPlayer()
		player.money = 100
		local okFoundation, reasonFoundation = tryBuild(player, "foundation")
		Assert.falsy(okFoundation)
		Assert.equal(reasonFoundation, "not_offered")
		local okWalls, reasonWalls = tryBuild(player, "walls")
		Assert.falsy(okWalls)
		Assert.equal(reasonWalls, "not_offered")
		Assert.equal(player.money, 100)

		-- Pendant raise_walls, le four et le présentoir (autres contrats) ne sont pas proposés.
		reachWalls(player)
		local okOven, reasonOven = tryBuild(player, "oven")
		Assert.falsy(okOven)
		Assert.equal(reasonOven, "not_offered")
		local okDisplay, reasonDisplay = tryBuild(player, "display")
		Assert.falsy(okDisplay)
		Assert.equal(reasonDisplay, "not_offered")
		Assert.equal(activeId(player), "raise_walls")

		-- Prérequis manquants (état abîmé : murs sans fondation, four sans murs, présentoir sans
		-- comptoir) : refusé même avec le contrat actif et assez d'argent.
		local noFoundation = Constructions.createOwned()
		Assert.equal(
			ConstructionRules.checkConstruction(Constructions, "walls", noFoundation, 100, Startup.get("raise_walls")),
			"prerequisites"
		)
		local ovenNoWalls = Constructions.createOwned()
		ovenNoWalls.foundation = true
		Assert.equal(
			ConstructionRules.checkConstruction(Constructions, "oven", ovenNoWalls, 100, Startup.get("kitchen")),
			"prerequisites"
		)
		local displayNoCounter = Constructions.createOwned()
		Assert.equal(
			ConstructionRules.checkConstruction(
				Constructions,
				"display",
				displayNoCounter,
				100,
				Startup.get("open_service")
			),
			"prerequisites"
		)

		-- Pendant kitchen : les murs sont déjà possédés, le présentoir n'est pas proposé.
		local kitchenPlayer = newPlayer()
		reachKitchen(kitchenPlayer)
		Assert.equal(
			ConstructionRules.checkConstruction(Constructions, "walls", kitchenPlayer.owned, 85, Startup.get("kitchen")),
			"owned"
		)
		Assert.equal(
			ConstructionRules.checkConstruction(
				Constructions,
				"display",
				kitchenPlayer.owned,
				85,
				Startup.get("kitchen")
			),
			"not_offered"
		)
	end)

	h:add("respect des prix : seul le catalogue décide, jamais le client", function()
		local player = newPlayer()
		reachKitchen(player)
		Assert.equal(player.money, 85)

		-- Le prix vient du catalogue (40 €), sans aucun argument client.
		local okOven, reasonOven, priceOven = tryBuild(player, "oven")
		Assert.truthy(okOven, "four : " .. tostring(reasonOven))
		Assert.equal(priceOven, Constructions.ById.oven.price)
		Assert.equal(priceOven, 40)
		Assert.equal(player.money, 45)

		-- Comptoir au prix du catalogue (25 €), même avec un solde plus élevé.
		local okCounter, reasonCounter, priceCounter = tryBuild(player, "counter")
		Assert.truthy(okCounter, "comptoir : " .. tostring(reasonCounter))
		Assert.equal(priceCounter, 25)
		Assert.equal(player.money, 50)

		-- Présentoir 20 €, puis Chef gratuit : le prix d'un achat n'est jamais négatif.
		local okDisplay, reasonDisplay, priceDisplay = tryBuild(player, "display")
		Assert.truthy(okDisplay, "présentoir : " .. tostring(reasonDisplay))
		Assert.equal(priceDisplay, 20)
		Assert.equal(player.money, 30)
		local hired, hireReason = tryHireChef(player)
		Assert.truthy(hired, "Chef : " .. tostring(hireReason))
		Assert.equal(player.money, 50)

		-- Une construction offerte ne l'est que pendant son contrat : les murs restent à 25 €.
		Assert.equal(
			ConstructionRules.getPrice(
				Constructions,
				"walls",
				ConstructionRules.isFree(Startup.get("first_stone"), "walls")
			),
			25
		)
		Assert.equal(
			ConstructionRules.getPrice(
				Constructions,
				"walls",
				ConstructionRules.isFree(Startup.get("raise_walls"), "walls")
			),
			25
		)
	end)

	h:add("Chef offert uniquement pendant open_service, une seule fois", function()
		-- Règles pures : aucun autre contrat n'offre d'employé, seul le Chef est concerné.
		for id, contract in Startup.ById do
			if id ~= "open_service" then
				Assert.equal(
					ConstructionRules.checkFreeEmployee(contract, "chef", { chef = 0, serveur = 0 }),
					"not_offered",
					id
				)
			end
		end
		Assert.equal(ConstructionRules.checkFreeEmployee(nil, "chef", { chef = 0, serveur = 0 }), "not_offered")
		Assert.equal(
			ConstructionRules.checkFreeEmployee(Startup.get("open_service"), "serveur", { chef = 0, serveur = 0 }),
			"unknown"
		)
		Assert.isNil(
			ConstructionRules.checkFreeEmployee(Startup.get("open_service"), "chef", { chef = 0, serveur = 0 })
		)

		-- Pendant kitchen, le recrutement gratuit est refusé.
		local player = newPlayer()
		reachKitchen(player)
		local before = player.money
		local okKitchen, reasonKitchen = tryHireChef(player)
		Assert.falsy(okKitchen)
		Assert.equal(reasonKitchen, "not_offered")
		Assert.equal(player.employees.chef, 0)
		Assert.equal(player.money, before)

		-- open_service : Chef recruté avant le présentoir → gratuit, contrat pas encore validé.
		Assert.truthy(tryBuild(player, "oven"))
		Assert.truthy(tryBuild(player, "counter"))
		Assert.equal(activeId(player), "open_service")
		Assert.equal(player.money, 50)
		local okChefEarly, reasonChefEarly = tryHireChef(player)
		Assert.truthy(okChefEarly, "Chef : " .. tostring(reasonChefEarly))
		Assert.equal(player.employees.chef, 1)
		Assert.equal(player.money, 50)
		Assert.equal(activeId(player), "open_service")

		-- Deuxième recrutement refusé : déjà recruté, pas d'effet supplémentaire.
		local okAgain, reasonAgain = tryHireChef(player)
		Assert.falsy(okAgain)
		Assert.equal(reasonAgain, "already_hired")
		Assert.equal(player.employees.chef, 1)

		-- Présentoir acheté : open_service validé (+20 €), solde final 50 €.
		local okDisplay, reasonDisplay, priceDisplay = tryBuild(player, "display")
		Assert.truthy(okDisplay, "présentoir : " .. tostring(reasonDisplay))
		Assert.equal(priceDisplay, 20)
		Assert.equal(player.money, 50)
		Assert.equal(player.state.completed.open_service, true)
		Assert.truthy(StartupRules.getProgress(CONTRACTS, player.state).completed)

		-- Après le chantier, plus aucun employé gratuit.
		local okAfter, reasonAfter = tryHireChef(player)
		Assert.falsy(okAfter)
		Assert.equal(reasonAfter, "not_offered")
		Assert.equal(ConstructionRules.checkFreeEmployee(nil, "chef", { chef = 0, serveur = 0 }), "not_offered")
	end)

	h:add("constructions optionnelles : jamais proposées pendant le chantier, aucun blocage", function()
		local player = newPlayer()
		reachOpenService(player) -- open_service actif, présentoir non possédé, 50 € en poche.
		Assert.equal(activeId(player), "open_service")
		Assert.equal(player.money, 50)

		-- Fenêtres, porte et toiture : prérequis remplis (murs) et argent suffisant, mais refusées.
		for _, id in { "windows", "door", "roof" } do
			Assert.truthy(Constructions.prerequisitesMet(id, player.owned), id)
			local ok, reason, price = tryBuild(player, id)
			Assert.falsy(ok, id)
			Assert.equal(reason, "not_offered", id)
			Assert.isNil(price, id)
		end
		Assert.equal(player.money, 50)

		-- Tables, éclairage, décoration et extensions : jamais proposés non plus.
		for _, id in { "tables", "lighting", "decor", "terrace", "storage", "proKitchen", "diningRoom" } do
			local reason = ConstructionRules.checkConstruction(
				Constructions,
				id,
				player.owned,
				100000,
				Startup.get("open_service")
			)
			Assert.equal(reason, "not_offered", id)
		end

		-- Aucun contrat ne demande ni n'offre une construction optionnelle ou une extension.
		for _, contract in CONTRACTS do
			for _, id in ConstructionRules.getOfferedIds(contract) do
				local def = Constructions.ById[id]
				Assert.truthy(def ~= nil, id)
				Assert.truthy(def.kind ~= "extension", id)
			end
		end

		-- Le joueur termine quand même ses contrats obligatoires avec ses 50 €.
		Assert.truthy(tryBuild(player, "display"))
		Assert.truthy(tryHireChef(player))
		Assert.equal(player.money, 50)
		Assert.truthy(StartupRules.getProgress(CONTRACTS, player.state).completed)
	end)

	h:add("sauvegarde et reconnexion : constructions et argent conservés, aucune seconde récompense", function()
		local player = newPlayer()
		reachKitchen(player)

		-- Sauvegarde après les murs : construction, argent et contrat dans le même instantané.
		local record = savePlayer(player)
		Assert.equal(record.data.money, 85)
		Assert.equal(record.v7.constructions.foundation, true)
		Assert.equal(record.v7.constructions.walls, true)
		Assert.equal(record.v7.constructions.oven, false)
		Assert.equal(record.v7.startup.completed.raise_walls, true)

		loadPlayer(player, record)
		Assert.equal(player.money, 85)
		Assert.equal(player.owned.foundation, true)
		Assert.equal(player.owned.walls, true)
		Assert.equal(activeId(player), "kitchen")
		Assert.equal(reconcileNow(player), 0)
		Assert.equal(player.money, 85)
		local okWalls, reasonWalls = tryBuild(player, "walls")
		Assert.falsy(okWalls)
		Assert.equal(reasonWalls, "owned")

		-- Four acheté puis déconnexion en plein kitchen (contrat pas encore validé).
		local okOven, reasonOven, priceOven = tryBuild(player, "oven")
		Assert.truthy(okOven, "four : " .. tostring(reasonOven))
		Assert.equal(priceOven, 40)
		Assert.equal(player.money, 45)
		record = savePlayer(player)
		Assert.equal(record.data.money, 45)
		Assert.equal(record.v7.constructions.oven, true)
		Assert.equal(record.v7.constructions.counter, false)
		Assert.equal(record.v7.startup.completed.kitchen, false)

		loadPlayer(player, record)
		Assert.equal(player.money, 45)
		Assert.equal(player.owned.oven, true)
		Assert.equal(player.owned.counter, false)
		Assert.equal(activeId(player), "kitchen")
		Assert.equal(reconcileNow(player), 0)
		Assert.equal(player.money, 45)
		local okOvenAgain, reasonOvenAgain = tryBuild(player, "oven")
		Assert.falsy(okOvenAgain)
		Assert.equal(reasonOvenAgain, "owned")

		-- Reprise : comptoir, présentoir, Chef offert, fin du chantier et solde 50 €.
		Assert.truthy(tryBuild(player, "counter"))
		Assert.equal(player.money, 50)
		Assert.truthy(tryBuild(player, "display"))
		Assert.equal(player.money, 30)
		Assert.truthy(tryHireChef(player))
		Assert.equal(player.money, 50)
		record = savePlayer(player)
		Assert.equal(record.data.money, 50)
		Assert.equal(record.v7.startup.legacy, false)
		Assert.equal(record.data.employees.chef, 1)
		for _, id in ConstructionRules.PROGRESSION_IDS do
			Assert.equal(record.v7.constructions[id], true, "construction " .. id)
		end
		for _, contract in CONTRACTS do
			Assert.equal(record.v7.startup.completed[contract.id], true, "contrat " .. contract.id)
		end

		-- Reconnexion finale : tout est conservé, rien n'est revalidé ni re-versé.
		loadPlayer(player, record)
		Assert.equal(player.money, 50)
		Assert.equal(player.employees.chef, 1)
		Assert.equal(reconcileNow(player), 0)
		Assert.equal(player.money, 50)
		Assert.equal(activeId(player), "")
		Assert.truthy(StartupRules.getProgress(CONTRACTS, player.state).completed)
		Assert.falsy(tryHireChef(player))
		Assert.equal(player.money, 50)
	end)

	h:add("reconstruction sans doublons : seuls les éléments possédés et absents sont reconstruits", function()
		local owned = Constructions.createOwned()
		for _, id in ConstructionRules.PROGRESSION_IDS do
			owned[id] = true
		end
		Assert.deepEqual(ConstructionRules.getMissingConstructions(owned, {}), ConstructionRules.PROGRESSION_IDS)
		Assert.deepEqual(
			ConstructionRules.getMissingConstructions(owned, { foundation = true, walls = true }),
			{ "oven", "counter", "display" }
		)
		Assert.deepEqual(
			ConstructionRules.getMissingConstructions(owned, {
				foundation = true,
				walls = true,
				oven = true,
				counter = true,
				display = true,
			}),
			{}
		)
		-- Un élément déjà présent n'est jamais recréé (idempotence d'ensureOwned).
		Assert.deepEqual(ConstructionRules.getMissingConstructions(owned, { display = true }), {
			"foundation",
			"walls",
			"oven",
			"counter",
		})

		-- Partiel : seuls les éléments possédés manquent (jamais un élément non possédé).
		local partial = Constructions.createOwned()
		partial.foundation = true
		partial.walls = true
		Assert.deepEqual(ConstructionRules.getMissingConstructions(partial, { oven = true }), { "foundation", "walls" })
		-- Les constructions optionnelles ne sont pas reconstruites par le chantier.
		local withOptional = Constructions.createOwned()
		withOptional.windows = true
		Assert.deepEqual(ConstructionRules.getMissingConstructions(withOptional, {}), {})

		-- Scénario complet : sauvegarde après les murs, rechargement, deux reconstructions.
		local player = newPlayer()
		reachKitchen(player)
		local record = savePlayer(player)
		loadPlayer(player, record)
		local present: any = {}
		local first = ConstructionRules.getMissingConstructions(player.owned, present)
		Assert.deepEqual(first, { "foundation", "walls" })
		for _, id in first do
			present[id] = true
		end
		-- Deuxième passe (refreshSite suivant) : plus rien à reconstruire, aucun doublon.
		Assert.deepEqual(ConstructionRules.getMissingConstructions(player.owned, present), {})
	end)

	h:add("compatibilité legacy : aucun bouton ni achat de chantier, constructions préservées", function()
		local v7 = {
			schema = 1,
			constructions = {},
			zones = { base = true, terrace = true },
			startup = { completed = {}, legacy = true, spots = {} },
		}
		for _, id in Constructions.LEGACY_V1_OWNED do
			v7.constructions[id] = true
		end
		local data =
			SaveSchema.sanitize({ version = 7, money = 500, employees = { chef = 3, serveur = 2 } }, v7, deps, NOW)
		Assert.equal(data.startup.legacy, true)
		Assert.equal(data.money, 500)
		Assert.equal(data.employees.chef, 3)
		Assert.equal(data.employees.serveur, 2)
		for _, id in Constructions.LEGACY_V1_OWNED do
			Assert.equal(data.constructions[id], true, "legacy " .. id)
		end
		Assert.truthy(StartupRules.getProgress(CONTRACTS, data.startup).completed)

		-- Ancien joueur : aucune interaction de bouton, aucun achat de chantier, aucun employé gratuit.
		Assert.equal(ConstructionRules.checkInteraction(makeGuard({ plotKind = "legacy", legacy = true })), "plot")
		Assert.equal(ConstructionRules.checkInteraction(makeGuard({ legacy = true })), "legacy")
		local active = StartupRules.getActive(CONTRACTS, data.startup)
		Assert.isNil(active)
		Assert.equal(
			ConstructionRules.checkConstruction(Constructions, "oven", data.constructions, data.money, active),
			"owned"
		)
		Assert.equal(
			ConstructionRules.checkConstruction(Constructions, "proKitchen", data.constructions, data.money, active),
			"not_offered"
		)
		Assert.equal(ConstructionRules.checkFreeEmployee(active, "chef", { chef = 0, serveur = 0 }), "not_offered")
		Assert.equal(ConstructionRules.checkFreeEmployee(active, "chef", { chef = 3, serveur = 2 }), "not_offered")
		-- Aucun bouton affiché pour un ancien joueur (aucun contrat actif).
		Assert.deepEqual(ConstructionRules.getOfferedIds(active), {})
		-- Le Chef recruté de l'ancien jeu n'est jamais écrasé.
		Assert.equal(data.employees.chef, 3)

		-- Nouvelle sauvegarde d'un ancien joueur : rien n'est perdu ni transformé en chantier.
		local profile = Fixtures.newProfile()
		profile.money = data.money
		profile.employees = { chef = data.employees.chef, serveur = data.employees.serveur }
		profile.constructions = clone(data.constructions)
		profile.startup = clone(data.startup)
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
			zones = data.zones,
			startup = profile.startup,
		}, deps, NOW)
		local base, savedV7 = SaveSchema.split(normalized, deps)
		local reloaded = SaveSchema.sanitize(clone(base), clone(savedV7), deps, NOW)
		Assert.equal(reloaded.startup.legacy, true)
		Assert.equal(reloaded.money, 500)
		Assert.equal(reloaded.employees.chef, 3)
		for _, id in Constructions.LEGACY_V1_OWNED do
			Assert.equal(reloaded.constructions[id], true, "legacy rechargé " .. id)
		end
	end)

	h:add("chaîne complète : 160 € de récompenses, 110 € de constructions, solde final 50 €", function()
		local player = newPlayer()
		local totalSpent = 0
		local function build(id: string, expectedPrice: number)
			local ok, reason, price = tryBuild(player, id)
			Assert.truthy(ok, id .. " : " .. tostring(reason))
			Assert.equal(price, expectedPrice, id)
			totalSpent += price or 0
		end

		-- 1. clear_lot : 4 gravats, +30 €.
		touchAll(player, "clear_lot", 4)
		Assert.equal(player.money, 30)
		-- 2. trace_slab : 3 piquets, +30 €.
		touchAll(player, "trace_slab", 3)
		Assert.equal(player.money, 60)
		-- 3. first_stone : fondation offerte (0 €), +20 €.
		Assert.equal(activeId(player), "first_stone")
		build("foundation", 0)
		Assert.equal(player.money, 80)
		-- 4. raise_walls : murs 25 €, +30 €.
		Assert.equal(activeId(player), "raise_walls")
		build("walls", 25)
		Assert.equal(player.money, 85)
		-- 5. kitchen : four 40 € + comptoir 25 €, +30 €.
		Assert.equal(activeId(player), "kitchen")
		build("oven", 40)
		Assert.equal(player.money, 45)
		build("counter", 25)
		Assert.equal(player.money, 50)
		-- 6. open_service : présentoir 20 € + Chef niveau 1 offert, +20 €.
		Assert.equal(activeId(player), "open_service")
		build("display", 20)
		Assert.equal(player.money, 30)
		local hired, hireReason = tryHireChef(player)
		Assert.truthy(hired, "Chef : " .. tostring(hireReason))
		Assert.equal(player.employees.chef, 1)
		Assert.equal(player.employees.serveur, 0)
		Assert.equal(player.money, 50)

		Assert.equal(totalSpent, 110)
		Assert.equal(player.money, 50)
		local progress = StartupRules.getProgress(CONTRACTS, player.state)
		Assert.truthy(progress.completed)
		Assert.equal(progress.step, 6)
		Assert.isNil(progress.active)
		Assert.equal(StartupRules.formatGuide(progress, player.owned, player.employees), "Chantier terminé !")
		Assert.falsy(StartupRules.isWaiting(progress, player.owned, player.employees))
		for _, def in Constructions.LIST do
			local expected = table.find(ConstructionRules.PROGRESSION_IDS, def.id) ~= nil
			Assert.equal(player.owned[def.id], expected, "possession " .. def.id)
		end
		-- Plus rien à verser ni à construire après le chantier.
		Assert.equal(reconcileNow(player), 0)
		Assert.equal(player.money, 50)
		Assert.deepEqual(ConstructionRules.getOfferedIds(progress.active), {})
	end)
end
