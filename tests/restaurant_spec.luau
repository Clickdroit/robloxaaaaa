--!strict
--[[
	Tests de l'ouverture du restaurant et de la première boucle de service (PR #4) :
	- chantier incomplet : ouverture refusée ; chantier terminé : ouverture autorisée ;
	- double ouverture : aucun doublon (un seul état ouvert, aucune seconde activation) ;
	- nouveau joueur : commande, préparation, livraison, paiement et sauvegarde ;
	- joueur reconnecté : restaurant rouvert à partir des contrats sauvegardés ;
	- joueur legacy : aucun changement (règles d'ouverture jamais appliquées) ;
	- Chef recruté (présent) ou non recruté (service manuel possible) ;
	- interactions simultanées et anti-spam (gardes communes de service) ;
	- sauvegarde après une vente : argent, constructions et contrats conservés.
]]

local Assert = require("./assert")
local Fixtures = require("./fixtures")
local Startup = Fixtures.Startup
local Constructions = Fixtures.Constructions
local SaveSchema = Fixtures.SaveSchema
local Economy = Fixtures.Economy
local StartupRules = require("../src/ServerScriptService/StartupRules")
local ConstructionRules = require("../src/ServerScriptService/ConstructionRules")
local RestaurantRules = require("../src/ServerScriptService/RestaurantRules")
local CustomerRouteRules = require("../src/ServerScriptService/CustomerRouteRules")
local ServerCustomers = require("../src/ServerStorage/ServerConfig/Customers")

local CONTRACTS = Startup.LIST
local deps = Fixtures.deps
local NOW = Fixtures.NOW
local clone = Fixtures.clone

type Player = {
	money: number,
	state: any,
	owned: any,
	employees: any,
	recipes: any,
	-- État d'exécution de la parcelle (jamais sauvegardé) :
	opened: boolean,
	openCount: number,
	-- Session de service simulée :
	orders: { any },
	cooking: any?,
	ready: { any },
	taken: { [number]: boolean },
	customers: { any },
	lastCookAction: number,
	lastTakeAction: number,
	lastServeAction: number,
}

local function newPlayer(): Player
	return {
		money = 0,
		state = Startup.createState(),
		owned = Constructions.createOwned(),
		employees = { chef = 0, serveur = 0 },
		recipes = { Margherita = true },
		opened = false,
		openCount = 0,
		orders = {},
		cooking = nil,
		ready = {},
		taken = {},
		customers = {},
		lastCookAction = -100,
		lastTakeAction = -100,
		lastServeAction = -100,
	}
end

-- Gardes de service acceptées par défaut (comme OvenService).
local function makeServiceGuard(overrides: any?): any
	local guard = {
		ownerMatches = true,
		restaurantOpen = true,
		nearEnough = true,
		cooldownReady = true,
	}
	if overrides then
		for key, value in overrides do
			guard[key] = value
		end
	end
	return guard
end

-- Tente d'ouvrir le restaurant exactement comme RestaurantService.ensureOpen :
-- règle pure d'abord, puis activation unique (compteur d'activations).
local function tryOpen(player: Player, overrides: any?): (boolean, string?)
	local progress = StartupRules.getProgress(CONTRACTS, player.state)
	local guard: any = {
		plotKind = "startup",
		legacy = player.state.legacy == true,
		completed = progress.completed,
		opened = player.opened,
	}
	if overrides then
		for key, value in overrides do
			guard[key] = value
		end
	end
	local reason = RestaurantRules.checkOpening(guard)
	if reason ~= nil then
		return false, reason
	end
	player.opened = true
	player.openCount += 1
	player.orders = Economy.getUnlockedOrders(player.recipes)
	return true, nil
end

local function touch(player: Player, contractId: string, index: number): (string, number)
	local outcome, reward = StartupRules.touchSpot(player.state, CONTRACTS, contractId, index)
	player.money += reward
	return outcome, reward
end

local function tryBuild(player: Player, id: string): boolean
	local active = StartupRules.getActive(CONTRACTS, player.state)
	if ConstructionRules.checkConstruction(Constructions, id, player.owned, player.money, active) ~= nil then
		return false
	end
	local price = ConstructionRules.getPrice(Constructions, id, ConstructionRules.isFree(active, id)) or 0
	player.money -= price
	player.owned[id] = true
	local _, reward = StartupRules.reconcile(player.state, CONTRACTS, player.owned, player.employees, player.recipes)
	player.money += reward
	return true
end

local function tryHireChef(player: Player): boolean
	local active = StartupRules.getActive(CONTRACTS, player.state)
	if ConstructionRules.checkFreeEmployee(active, "chef", player.employees) ~= nil then
		return false
	end
	player.employees.chef = 1
	local _, reward = StartupRules.reconcile(player.state, CONTRACTS, player.owned, player.employees, player.recipes)
	player.money += reward
	return true
end

-- Amène un joueur neuf à la fin du chantier (Chef recruté, solde 50 €).
local function completeChantier(player: Player, hireChef: boolean?)
	for index = 1, 4 do
		touch(player, "clear_lot", index)
	end
	for index = 1, 3 do
		touch(player, "trace_slab", index)
	end
	Assert.truthy(tryBuild(player, "foundation"))
	Assert.truthy(tryBuild(player, "walls"))
	Assert.truthy(tryBuild(player, "oven"))
	Assert.truthy(tryBuild(player, "counter"))
	Assert.truthy(tryBuild(player, "display"))
	if hireChef ~= false then
		Assert.truthy(tryHireChef(player))
	end
	if hireChef == false then
		-- État limite : open_service validé (récompense déjà versée) mais aucun Chef recruté.
		player.state.completed.open_service = true
		player.state.spots = {}
		player.money += 20
	end
end

-- Fait apparaître un client avec la première commande possible (comme CustomerService).
local function spawnCustomer(player: Player): any
	Assert.truthy(#player.orders > 0, "aucune commande possible")
	local order = player.orders[1]
	local customer = { ticketId = #player.customers + 1, order = order, state = "waiting", alive = true }
	table.insert(player.customers, customer)
	return customer
end

-- Tente de lancer la cuisson (comme OvenService.onCookPrompt / startCookingJob).
local function tryCook(player: Player, now: number, guardOverrides: any?): (boolean, string?)
	local customer = nil
	for _, candidate in player.customers do
		if candidate.alive and candidate.state == "waiting" then
			customer = candidate
			break
		end
	end
	if customer == nil then
		return false, "no_customer"
	end
	local guardReason = RestaurantRules.checkInteraction(makeServiceGuard({
		ownerMatches = true,
		restaurantOpen = player.opened,
		nearEnough = true,
		cooldownReady = now - player.lastCookAction >= 0.25,
	}))
	if guardOverrides then
		local guard = {
			ownerMatches = true,
			restaurantOpen = player.opened,
			nearEnough = true,
			cooldownReady = now - player.lastCookAction >= 0.25,
		}
		for key, value in guardOverrides do
			guard[key] = value
		end
		guardReason = RestaurantRules.checkInteraction(guard)
	end
	if guardReason ~= nil then
		return false, guardReason
	end
	if player.cooking ~= nil then
		return false, "oven_busy"
	end
	if player.taken[customer.ticketId] then
		return false, "already_taken"
	end
	player.cooking = {
		ticketId = customer.ticketId,
		order = customer.order,
		remainingTenths = customer.order.cookTime * Economy.TENTHS_PER_SECOND,
	}
	player.lastCookAction = now
	return true, nil
end

-- Avance la cuisson de `tenths` dixièmes de seconde (comme la boucle d'OvenService).
local function advanceCooking(player: Player, tenths: number)
	local job = player.cooking
	if job == nil then
		return
	end
	job.remainingTenths -= tenths
	if job.remainingTenths <= 0 then
		player.cooking = nil
		table.insert(player.ready, { ticketId = job.ticketId, order = job.order })
	end
end

-- Récupère la première pizza prête (comme OvenService.onTakePrompt).
local function tryTake(player: Player, now: number, guardOverrides: any?): (boolean, string?)
	local guard: any = {
		ownerMatches = true,
		restaurantOpen = player.opened,
		nearEnough = true,
		cooldownReady = now - player.lastTakeAction >= 0.25,
	}
	if guardOverrides then
		for key, value in guardOverrides do
			guard[key] = value
		end
	end
	local reason = RestaurantRules.checkInteraction(guard)
	if reason ~= nil then
		return false, reason
	end
	local ready = player.ready[1]
	if ready == nil then
		return false, "nothing_ready"
	end
	table.remove(player.ready, 1)
	player.taken[ready.ticketId] = true
	player.lastTakeAction = now
	return true, nil
end

-- Sert un client avec sa pizza tenue en main (comme OvenService.onServeRequested).
local function tryServe(player: Player, customer: any, ticketId: number, now: number): (boolean, string?)
	local guard: any = {
		ownerMatches = true,
		restaurantOpen = player.opened,
		nearEnough = true,
		cooldownReady = now - player.lastServeAction >= 0.25,
	}
	local reason = RestaurantRules.checkInteraction(guard)
	if reason ~= nil then
		return false, reason
	end
	if not customer.alive or customer.state ~= "waiting" then
		return false, "not_waiting"
	end
	if player.taken[customer.ticketId] ~= true or ticketId ~= customer.ticketId then
		return false, "wrong_pizza"
	end
	player.lastServeAction = now
	customer.state = "eating"
	-- Paiement retenu puis versé à la fin du repas (prix + pourboire, patience pleine).
	local price = Economy.Recipes[customer.order.id].price
	local tip = ServerCustomers.getTip(price, ServerCustomers.CUSTOMER_PATIENCE, ServerCustomers.CUSTOMER_PATIENCE)
	player.money += price + tip
	player.taken[customer.ticketId] = nil
	customer.alive = false
	return true, nil
end

-- Simule l'instantané de sauvegarde (SaveService -> PlayerStore -> SaveSchema).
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
	return { data = clone(base), v7 = clone(v7) }
end

local function loadPlayer(player: Player, record: any): any
	local reloaded = SaveSchema.sanitize(record.data, record.v7, deps, NOW)
	player.money = reloaded.money
	player.state = reloaded.startup
	player.owned = reloaded.constructions
	player.employees = { chef = reloaded.employees.chef, serveur = reloaded.employees.serveur }
	player.recipes = reloaded.recipes
	-- Reconnexion : l'état d'exécution repart de zéro (le serveur reconstruit le restaurant).
	player.opened = false
	player.openCount = 0
	player.orders = {}
	player.cooking = nil
	player.ready = {}
	player.taken = {}
	player.customers = {}
	return reloaded
end

return function(h)
	h:add("chantier incomplet : ouverture refusée", function()
		local player = newPlayer()
		local ok, reason = tryOpen(player)
		Assert.falsy(ok)
		Assert.equal(reason, "incomplete")
		Assert.falsy(player.opened)
		Assert.equal(player.openCount, 0)
		Assert.deepEqual(player.orders, {})

		-- Même avec les 5 premiers contrats validés, open_service manquant : refusé.
		completeChantier(player, false)
		player.state.completed.open_service = false
		ok, reason = tryOpen(player)
		Assert.falsy(ok)
		Assert.equal(reason, "incomplete")
		Assert.falsy(player.opened)

		-- Parcelle qui n'est pas un chantier (ou déjà legacy) : jamais concernée.
		local other = newPlayer()
		completeChantier(other)
		ok, reason = tryOpen(other, { plotKind = "legacy" })
		Assert.falsy(ok)
		Assert.equal(reason, "plot")
		ok, reason = tryOpen(other, { legacy = true })
		Assert.falsy(ok)
		Assert.equal(reason, "legacy")
		Assert.falsy(other.opened)
	end)

	h:add("chantier terminé : ouverture autorisée, commandes prêtes (Margherita)", function()
		local player = newPlayer()
		completeChantier(player)
		Assert.equal(player.money, 50)
		Assert.truthy(StartupRules.getProgress(CONTRACTS, player.state).completed)
		Assert.equal(player.employees.chef, 1)

		local ok, reason = tryOpen(player)
		Assert.truthy(ok, "ouverture refusée : " .. tostring(reason))
		Assert.isNil(reason)
		Assert.truthy(player.opened)
		Assert.equal(player.openCount, 1)
		-- Les clients commandent parmi les recettes débloquées (Margherita seule au départ).
		Assert.equal(#player.orders, 1)
		Assert.equal(player.orders[1].id, "Margherita")
	end)

	h:add("double ouverture : aucun doublon, une seule activation", function()
		local player = newPlayer()
		completeChantier(player)
		local ok = tryOpen(player)
		Assert.truthy(ok)
		Assert.equal(player.openCount, 1)
		local orders = player.orders

		-- Second appel (contrat, rafraîchissement, reconnexion) : refusé, rien n'est recréé.
		local again, reason = tryOpen(player)
		Assert.falsy(again)
		Assert.equal(reason, "already_open")
		Assert.equal(player.openCount, 1)
		Assert.equal(player.orders, orders)

		-- Appels répétés : toujours un seul état ouvert.
		for _ = 1, 5 do
			local repeated, repeatedReason = tryOpen(player)
			Assert.falsy(repeated)
			Assert.equal(repeatedReason, "already_open")
		end
		Assert.equal(player.openCount, 1)
	end)

	h:add("nouveau joueur : commande, préparation, livraison, paiement", function()
		local player = newPlayer()
		completeChantier(player)
		Assert.truthy(tryOpen(player))
		Assert.equal(player.money, 50)

		-- 1. Un client arrive et commande.
		local customer = spawnCustomer(player)
		Assert.equal(customer.order.id, "Margherita")
		Assert.equal(customer.state, "waiting")

		-- 2. Préparation : une seule cuisson à la fois, 30 dixièmes (3 s) pour Margherita.
		local cooked, reason = tryCook(player, 10)
		Assert.truthy(cooked, "cuisson refusée : " .. tostring(reason))
		Assert.equal(player.cooking.remainingTenths, 30)
		local busy, busyReason = tryCook(player, 11)
		Assert.falsy(busy)
		Assert.equal(busyReason, "oven_busy")
		advanceCooking(player, 29)
		Assert.truthy(player.cooking ~= nil)
		Assert.equal(#player.ready, 0)
		advanceCooking(player, 1)
		Assert.isNil(player.cooking)
		Assert.equal(#player.ready, 1)
		Assert.equal(player.ready[1].order.id, "Margherita")

		-- 3. Livraison : la pizza passe du présentoir aux mains du joueur.
		local took, takeReason = tryTake(player, 12)
		Assert.truthy(took, "récupération refusée : " .. tostring(takeReason))
		Assert.equal(#player.ready, 0)
		Assert.truthy(player.taken[customer.ticketId])

		-- 4. Service : mauvaise pizza refusée, bonne pizza servie et payée.
		local wrong, wrongReason = tryServe(player, customer, 999, 13)
		Assert.falsy(wrong)
		Assert.equal(wrongReason, "wrong_pizza")
		local served, serveReason = tryServe(player, customer, customer.ticketId, 14)
		Assert.truthy(served, "service refusé : " .. tostring(serveReason))
		-- Margherita 5 € + pourboire pleine patience 4 € = 9 €.
		Assert.equal(Economy.Recipes.Margherita.price, 5)
		Assert.equal(ServerCustomers.getTip(5, 30, 30), 4)
		Assert.equal(player.money, 59)
		Assert.equal(customer.state, "eating")

		-- 5. Le client suivant peut être servi : la boucle continue.
		local nextCustomer = spawnCustomer(player)
		Assert.equal(nextCustomer.ticketId, 2)
		Assert.truthy(tryCook(player, 20))
		advanceCooking(player, 30)
		Assert.truthy(tryTake(player, 21))
		Assert.truthy(tryServe(player, nextCustomer, nextCustomer.ticketId, 22))
		Assert.equal(player.money, 68)
	end)

	h:add("interactions simultanées et anti-spam : gardes serveur communes", function()
		local player = newPlayer()
		completeChantier(player)
		-- Restaurant fermé : toute interaction est refusée avant même l'ouverture.
		Assert.equal(RestaurantRules.checkInteraction(makeServiceGuard({ restaurantOpen = false })), "closed")

		Assert.truthy(tryOpen(player))
		local customer = spawnCustomer(player)

		-- Mauvais propriétaire, trop loin, délai non écoulé : refus explicites.
		Assert.equal(RestaurantRules.checkInteraction(makeServiceGuard({ ownerMatches = false })), "owner")
		Assert.equal(RestaurantRules.checkInteraction(makeServiceGuard({ nearEnough = false })), "distance")
		Assert.equal(RestaurantRules.checkInteraction(makeServiceGuard({ cooldownReady = false })), "cooldown")
		Assert.isNil(RestaurantRules.checkInteraction(makeServiceGuard()))

		-- Deux demandes de cuisson au même instant : une seule acceptée (anti-spam).
		local okFirst, reasonFirst = tryCook(player, 100)
		Assert.truthy(okFirst, tostring(reasonFirst))
		local okSecond, reasonSecond = tryCook(player, 100)
		Assert.falsy(okSecond)
		Assert.equal(reasonSecond, "cooldown")
		Assert.equal(player.cooking.ticketId, customer.ticketId)
		-- Une fois la cuisson finie, un nouvel appui trop rapide reste bloqué par l'anti-spam.
		advanceCooking(player, 30)
		local spam, spamReason = tryCook(player, 100.1)
		Assert.falsy(spam)
		Assert.equal(spamReason, "cooldown")

		-- Récupération : deux appuis simultanés ne donnent qu'une pizza.
		local okReady = tryTake(player, 200)
		Assert.truthy(okReady)
		local extra, extraReason = tryTake(player, 300)
		Assert.falsy(extra)
		Assert.equal(extraReason, "nothing_ready")
		-- Anti-spam sur la récupération.
		local readyAgain, readyAgainReason = tryCook(player, 400)
		Assert.falsy(readyAgain)
		Assert.equal(readyAgainReason, "already_taken")
		local spamTake, spamTakeReason = tryTake(player, 200.5, { cooldownReady = false })
		Assert.falsy(spamTake)
		Assert.equal(spamTakeReason, "cooldown")

		-- Service : deux appuis simultanés ne paient qu'une fois.
		Assert.truthy(tryServe(player, customer, customer.ticketId, 500))
		local spamServe, spamServeReason = tryServe(player, customer, customer.ticketId, 500)
		Assert.falsy(spamServe)
		Assert.equal(spamServeReason, "cooldown")
		local twice, twiceReason = tryServe(player, customer, customer.ticketId, 501)
		Assert.falsy(twice)
		Assert.equal(twiceReason, "not_waiting")
		Assert.equal(player.money, 59)
	end)

	h:add("trajet client startup : passe par la porte de la salle, pas à travers le mur", function()
		local center = { x = 0, y = 0, z = 0 }
		local counter = { x = 5, y = 0, z = 1.1 }
		local doorway = { x = 0, y = 0, z = 1.8 }
		-- Mur avant de la salle startup : face extérieure à z = 3,0, face intérieure à z = 2,5,
		-- ouverture d'entrée de largeur 5,5 centrée en x = 0 (x de -2,75 à +2,75).
		local function xAtZ(from: any, to: any, z: number): number
			local t = (from.z - z) / (from.z - to.z)
			return from.x + (to.x - from.x) * t
		end

		local route = CustomerRouteRules.counterRoute(center, counter, doorway)
		Assert.equal(#route.approach, 3)
		Assert.deepEqual(route.approach[1], { x = 0, y = 0, z = 12.4 })
		Assert.deepEqual(route.approach[2], doorway)
		Assert.deepEqual(route.approach[3], counter)
		-- Traversée du mur sur l'axe de la porte : x = 0 aux deux faces, loin des montants.
		local gate = route.approach[1]
		Assert.equal(xAtZ(gate, doorway, 3.0), 0)
		Assert.equal(xAtZ(gate, doorway, 2.5), 0)
		-- Dernier segment (porte → comptoir) : entièrement dans la salle (z <= 2,5).
		Assert.truthy(doorway.z <= 2.5 and counter.z <= 2.5)
		-- Sortie : porte puis arche (jamais de passage direct à travers le mur).
		Assert.equal(#route.exit, 2)
		Assert.deepEqual(route.exit[1], doorway)
		Assert.deepEqual(route.exit[2], { x = 0, y = 0, z = 12.4 })
		-- Sans passage de porte (legacy), le trajet direct couperait le mur : la porte est bien
		-- la correction qui rend le comptoir startup accessible.
		local direct = CustomerRouteRules.counterRoute(center, counter, nil)
		Assert.equal(#direct.approach, 2)
		Assert.truthy(math.abs(xAtZ(direct.approach[1], direct.approach[2], 3.0)) > 2.75)
	end)

	h:add("Chef recruté ou non : le service reste possible", function()
		-- Chef recruté (cas normal) : niveau conservé à l'ouverture.
		local withChef = newPlayer()
		completeChantier(withChef)
		Assert.equal(withChef.employees.chef, 1)
		Assert.truthy(tryOpen(withChef))
		Assert.equal(withChef.employees.chef, 1)
		local customer = spawnCustomer(withChef)
		Assert.truthy(tryCook(withChef, 10))
		advanceCooking(withChef, 30)
		Assert.truthy(tryTake(withChef, 20))
		Assert.truthy(tryServe(withChef, customer, customer.ticketId, 30))
		Assert.equal(withChef.money, 59)

		-- Chef non recruté (état limite réparé) : l'ouverture reste autorisée et le joueur
		-- peut cuisiner et servir à la main ; aucun Chef n'est ajouté.
		local noChef = newPlayer()
		completeChantier(noChef, false)
		Assert.equal(noChef.employees.chef, 0)
		Assert.truthy(StartupRules.getProgress(CONTRACTS, noChef.state).completed)
		Assert.truthy(tryOpen(noChef))
		Assert.equal(noChef.employees.chef, 0)
		local order = spawnCustomer(noChef)
		Assert.truthy(tryCook(noChef, 10))
		advanceCooking(noChef, 30)
		Assert.truthy(tryTake(noChef, 20))
		Assert.truthy(tryServe(noChef, order, order.ticketId, 30))
		Assert.equal(noChef.money, 59)
	end)

	h:add("argent et sauvegarde après une vente, puis reconnexion", function()
		local player = newPlayer()
		completeChantier(player)
		Assert.truthy(tryOpen(player))
		local customer = spawnCustomer(player)
		Assert.truthy(tryCook(player, 10))
		advanceCooking(player, 30)
		Assert.truthy(tryTake(player, 20))
		Assert.truthy(tryServe(player, customer, customer.ticketId, 30))
		Assert.equal(player.money, 59)

		-- Sauvegarde complète : argent de la vente, constructions et contrats conservés.
		local record = savePlayer(player)
		Assert.equal(record.data.money, 59)
		Assert.equal(record.v7.constructions.oven, true)
		Assert.equal(record.v7.constructions.counter, true)
		Assert.equal(record.v7.constructions.display, true)
		Assert.equal(record.v7.startup.completed.open_service, true)
		Assert.equal(record.v7.startup.legacy, false)

		-- Reconnexion : l'état sauvegardé est restauré et le restaurant se rouvre une seule fois.
		local reloaded = loadPlayer(player, record)
		Assert.equal(reloaded.money, 59)
		Assert.equal(player.employees.chef, 1)
		Assert.truthy(player.owned.display)
		Assert.truthy(StartupRules.getProgress(CONTRACTS, player.state).completed)
		Assert.falsy(player.opened)

		local ok, reason = tryOpen(player)
		Assert.truthy(ok, "réouverture refusée : " .. tostring(reason))
		Assert.equal(player.openCount, 1)
		Assert.equal(player.money, 59)
		local again, againReason = tryOpen(player)
		Assert.falsy(again)
		Assert.equal(againReason, "already_open")
		Assert.equal(player.openCount, 1)

		-- Une nouvelle vente après reconnexion s'ajoute sans perdre l'ancienne.
		local nextCustomer = spawnCustomer(player)
		Assert.truthy(tryCook(player, 50))
		advanceCooking(player, 30)
		Assert.truthy(tryTake(player, 60))
		Assert.truthy(tryServe(player, nextCustomer, nextCustomer.ticketId, 70))
		Assert.equal(player.money, 68)
		Assert.equal(savePlayer(player).data.money, 68)
	end)

	h:add("ancien joueur (legacy) : aucun changement de comportement", function()
		local player = newPlayer()
		player.state = { completed = Startup.createCompleted(), legacy = true, spots = {} }
		player.owned = Constructions.createOwned()
		for id in Constructions.LEGACY_V1_OWNED do
			player.owned[id] = true
		end
		player.employees = { chef = 2, serveur = 1 }
		player.money = 500

		-- Les règles d'ouverture du chantier ne s'appliquent jamais à une parcelle legacy.
		local ok, reason = tryOpen(player)
		Assert.falsy(ok)
		Assert.equal(reason, "legacy")
		Assert.falsy(player.opened)
		Assert.equal(player.openCount, 0)

		-- Les gardes de service legacy (restaurant déjà en service) restent inchangées.
		Assert.isNil(RestaurantRules.checkInteraction(makeServiceGuard()))
		Assert.equal(RestaurantRules.checkInteraction(makeServiceGuard({ restaurantOpen = false })), "closed")

		-- Sauvegarde legacy : marqueur legacy, employés et argent intacts.
		local record = savePlayer(player)
		Assert.equal(record.data.money, 500)
		Assert.equal(record.v7.startup.legacy, true)
		Assert.equal(record.data.employees.chef, 2)
		Assert.equal(record.data.employees.serveur, 1)
		-- Le calcul d'ouverture ne s'applique toujours pas après rechargement.
		loadPlayer(player, record)
		local again, againReason = tryOpen(player)
		Assert.falsy(again)
		Assert.equal(againReason, "legacy")
		Assert.falsy(player.opened)
	end)
end
