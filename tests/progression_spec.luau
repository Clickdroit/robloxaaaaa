--!strict
--[[
	Tests de la construction progressive (PR4) :
	- plans d'étapes (fondation, murs, four, comptoir, présentoir) : ordre, horaires courts,
	  pièces majeures à l'étape attendue, pièce ajoutée plus tard à l'étape finale ;
	- déroulé : attentes, révélation des pièces dans l'ordre, état final à la fin ;
	- achat unique, interactions répétées ou presque simultanées : un seul débit, une seule
	  animation ;
	- animation interrompue ou en erreur : la construction payée reste acquise, l'état final
	  est récupérable et la progression continue ;
	- reconnexion : reconstruction directe de l'état final, sans doublon et sans animation ;
	- isolation des parcelles entre joueurs ;
	- compatibilité legacy et schéma v7 inchangé (aucune nouvelle donnée sauvegardée) ;
	- économie et contrats intacts : 160 € de récompenses, 110 € dépensés, solde 50 €.
]]

local Assert = require("./assert")
local Fixtures = require("./fixtures")
local Startup = Fixtures.Startup
local Constructions = Fixtures.Constructions
local SaveSchema = Fixtures.SaveSchema
local StartupRules = require("../src/ServerScriptService/StartupRules")
local ConstructionRules = require("../src/ServerScriptService/ConstructionRules")
local Progression = require("../src/ServerScriptService/ConstructionProgression")

local CONTRACTS = Startup.LIST
local deps = Fixtures.deps
local NOW = Fixtures.NOW
local clone = Fixtures.clone
local countKeys = Fixtures.countKeys

local MODEL_NAMES: { [string]: string } = {
	foundation = "Foundation",
	walls = "Walls",
	oven = "Oven",
	counter = "Counter",
	display = "Display",
}

type SimPlayer = {
	money: number,
	state: any,
	owned: any,
	employees: any,
	recipes: any,
	plot: { [string]: number }, -- nom du modèle -> nombre de constructions présentes
	playbacks: { [string]: any }, -- déroulés visuels (jamais sauvegardés)
	playbacksCreated: number,
}

type DriveOptions = {
	cancelFromStart: boolean?,
	cancelBeforeStage: number?,
	interruptAfterStage: number?,
	failAtStage: number?,
	failWaitAtStage: number?,
}

local function newPlayer(): SimPlayer
	return {
		money = 0,
		state = Startup.createState(),
		owned = Constructions.createOwned(),
		employees = { chef = 0, serveur = 0 },
		recipes = {},
		plot = {},
		playbacks = {},
		playbacksCreated = 0,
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

-- Tente un achat de construction comme ConstructionService : mêmes gardes, mêmes règles
-- pures, même prix serveur, puis modèle final, animation préparée (un seul déroulé par
-- construction) et application synchrone du débit, de la possession et des contrats.
local function tryBuild(player: SimPlayer, id: string, guardOverrides: any?): (boolean, string?, number?)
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
	local modelName = MODEL_NAMES[id]
	if modelName == nil then
		return false, "unknown", nil
	end
	-- Modèle final d'abord : un modèle déjà présent n'est jamais recréé.
	if player.plot[modelName] == nil then
		player.plot[modelName] = 1
		-- Animation préparée avant la pose : un seul déroulé actif par construction.
		if player.playbacks[id] == nil then
			player.playbacks[id] = Progression.createPlayback(id)
			player.playbacksCreated += 1
		end
	end
	player.money -= price
	player.owned[id] = true
	local _, reward = StartupRules.reconcile(player.state, CONTRACTS, player.owned, player.employees, player.recipes)
	player.money += reward
	return true, nil, price
end

-- Tente le recrutement gratuit du Chef comme ConstructionService.onEmployeeTriggered.
local function tryHireChef(player: SimPlayer, guardOverrides: any?): (boolean, string?)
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

local function touch(player: SimPlayer, contractId: string, index: number): (string, number)
	local outcome, reward = StartupRules.touchSpot(player.state, CONTRACTS, contractId, index)
	player.money += reward
	return outcome, reward
end

local function touchAll(player: SimPlayer, contractId: string, count: number)
	for index = 1, count do
		touch(player, contractId, index)
	end
end

local function reconcileNow(player: SimPlayer): number
	local _, reward = StartupRules.reconcile(player.state, CONTRACTS, player.owned, player.employees, player.recipes)
	player.money += reward
	return reward
end

local function activeId(player: SimPlayer): string
	local active = StartupRules.getActive(CONTRACTS, player.state)
	return if active then active.id else ""
end

-- Amène un joueur neuf à raise_walls (gravats, piquets, fondation offerte construite).
local function reachWalls(player: SimPlayer)
	touchAll(player, "clear_lot", 4)
	touchAll(player, "trace_slab", 3)
	local ok, reason, price = tryBuild(player, "foundation")
	Assert.truthy(ok, "fondation : " .. tostring(reason))
	Assert.equal(price, 0)
end

-- Amène un joueur neuf à kitchen (murs construits).
local function reachKitchen(player: SimPlayer)
	reachWalls(player)
	local ok, reason, price = tryBuild(player, "walls")
	Assert.truthy(ok, "murs : " .. tostring(reason))
	Assert.equal(price, 25)
end

-- Amène un joueur neuf à open_service (four et comptoir construits).
local function reachOpenService(player: SimPlayer)
	reachKitchen(player)
	local okOven, reasonOven, priceOven = tryBuild(player, "oven")
	Assert.truthy(okOven, "four : " .. tostring(reasonOven))
	Assert.equal(priceOven, 40)
	local okCounter, reasonCounter, priceCounter = tryBuild(player, "counter")
	Assert.truthy(okCounter, "comptoir : " .. tostring(reasonCounter))
	Assert.equal(priceCounter, 25)
end

-- Reconstruit comme ConstructionService.ensureOwned : uniquement les constructions possédées
-- absentes de la parcelle, directement dans leur état final (aucune animation, aucun déroulé).
local function ensureOwned(player: SimPlayer): { string }
	local present: { [string]: boolean } = {}
	for _, id in ConstructionRules.PROGRESSION_IDS do
		if player.plot[MODEL_NAMES[id]] ~= nil then
			present[id] = true
		end
	end
	local rebuilt: { string } = {}
	for _, id in ConstructionRules.getMissingConstructions(player.owned, present) do
		player.plot[MODEL_NAMES[id]] = (player.plot[MODEL_NAMES[id]] or 0) + 1
		table.insert(rebuilt, id)
	end
	return rebuilt
end

-- Simule l'instantané de sauvegarde d'un joueur (SaveService -> PlayerStore -> SaveSchema).
local function savePlayer(player: SimPlayer): any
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

-- Recharge une fiche et donne une parcelle neuve (modèle vide) au joueur reconnecté.
local function reconnect(record: any): (SimPlayer, any)
	local reloaded = SaveSchema.sanitize(clone(record.data), clone(record.v7), deps, NOW)
	local player = newPlayer()
	player.money = reloaded.money
	player.state = reloaded.startup
	player.owned = reloaded.constructions
	player.employees = { chef = reloaded.employees.chef, serveur = reloaded.employees.serveur }
	player.recipes = reloaded.recipes
	return player, reloaded
end

local function partNamesOf(id: string): { string }
	local names: { string } = {}
	for _, stage in Progression.getPlan(id) or {} do
		for _, name in stage.parts do
			table.insert(names, name)
		end
	end
	return names
end

local function stageIdsOf(id: string): { string }
	local ids: { string } = {}
	for _, stage in Progression.getPlan(id) or {} do
		table.insert(ids, stage.id)
	end
	return ids
end

local function sortedNames(names: { string }): { string }
	local copy = table.clone(names)
	table.sort(copy)
	return copy
end

-- Pièces simulées : chaque pièce connaît son étape et devient visible quand elle est révélée.
local function makeParts(id: string): { any }
	local parts: { any } = {}
	for _, name in partNamesOf(id) do
		table.insert(parts, {
			name = name,
			stage = Progression.getStageForPart(id, name) or 0,
			visible = false,
		})
	end
	return parts
end

local function sortedVisible(parts: { any }): { string }
	local names: { string } = {}
	for _, part in parts do
		if part.visible then
			table.insert(names, part.name)
		end
	end
	table.sort(names)
	return names
end

local function recoverParts(parts: { any })
	for _, part in parts do
		part.visible = true
	end
end

local function expectedVisibleAt(id: string, stageIndex: number): { string }
	local names: { string } = {}
	for _, part in makeParts(id) do
		if part.stage <= stageIndex then
			table.insert(names, part.name)
		end
	end
	table.sort(names)
	return names
end

local function newPlayback(id: string): any
	local playback = Progression.createPlayback(id)
	if playback == nil then
		error("déroulé absent pour " .. id)
	end
	return playback
end

-- Simule le rendu d'une animation : hooks d'attente et de révélation factices, pièces
-- simulées. Renvoie le déroulé final et le journal (attentes, étapes révélées, pièces
-- visibles après chaque étape, erreurs signalées).
local function drivePlayback(playback: any, id: string, options: DriveOptions?): (any, any)
	local revealPlan = Progression.buildRevealPlan(id, partNamesOf(id))
	if revealPlan == nil then
		error("plan absent pour " .. id)
	end
	local parts = makeParts(id)
	local opts = options or {}
	local waits: { number } = {}
	local revealed: { string } = {}
	local visibleByStage: { { string } } = {}
	local errors: { string } = {}
	local cancelled = false

	local result = Progression.drive(playback, revealPlan, {
		wait = function(seconds: number)
			table.insert(waits, seconds)
			if opts.failWaitAtStage ~= nil and #revealed + 1 == opts.failWaitAtStage then
				error("attente impossible")
			end
			if opts.cancelBeforeStage ~= nil and #revealed + 1 == opts.cancelBeforeStage then
				cancelled = true
			end
		end,
		isCancelled = function(): boolean
			if cancelled or opts.cancelFromStart == true then
				return true
			end
			return opts.interruptAfterStage ~= nil and #revealed >= opts.interruptAfterStage
		end,
		reveal = function(stage: Progression.RevealStage, index: number)
			if opts.failAtStage == index then
				error("panne simulée de l'étape " .. stage.id)
			end
			table.insert(revealed, stage.id)
			for _, part in parts do
				if part.stage == index then
					part.visible = true
				end
			end
			visibleByStage[index] = sortedVisible(parts)
		end,
		onError = function(stage: Progression.RevealStage, index: number, _err: any)
			table.insert(errors, string.format("%s:%d", stage.id, index))
		end,
	})
	return result,
		{
			waits = waits,
			revealed = revealed,
			visibleByStage = visibleByStage,
			errors = errors,
			parts = parts,
			visible = sortedVisible(parts),
		}
end

-- Achat puis déroulé complet d'une construction (un seul déroulé créé).
local function buyAndDrive(player: SimPlayer, id: string, options: DriveOptions?): (any, any, number?)
	local before = countKeys(player.playbacks)
	local ok, reason, price = tryBuild(player, id)
	Assert.truthy(ok, id .. " : " .. tostring(reason))
	Assert.equal(countKeys(player.playbacks), before + 1, "un seul déroulé créé pour " .. id)
	local result, log = drivePlayback(player.playbacks[id], id, options)
	return result, log, price
end

local function assertClose(actual: number, expected: number, message: string?)
	Assert.finite(actual, message)
	if math.abs(actual - expected) > 1e-9 then
		Assert.equal(actual, expected, message)
	end
end

local function assertWaits(waits: { number }, expected: { number })
	Assert.equal(#waits, #expected, "nombre d'attentes")
	for index, value in expected do
		assertClose(waits[index], value, "attente " .. index)
	end
end

return function(h)
	h:add("plans : étapes ordonnées et courtes pour chaque construction", function()
		local expectedStages: { [string]: { string } } = {
			foundation = { "prepared", "finished" },
			walls = { "back", "sides", "front" },
			oven = { "site", "structure", "finished" },
			counter = { "structure", "worktop", "finished" },
			display = { "structure", "case", "finished" },
		}
		Assert.equal(Progression.MAX_TOTAL_DURATION, 2)
		for _, id in ConstructionRules.PROGRESSION_IDS do
			local plan = Progression.getPlan(id)
			Assert.truthy(plan ~= nil, id)
			if plan == nil then
				continue
			end
			Assert.equal(#plan, #expectedStages[id], id)
			Assert.equal(Progression.getStageCount(id), #plan, id)
			Assert.deepEqual(stageIdsOf(id), expectedStages[id], id)
			local previousEnd = 0
			local seenParts: { [string]: boolean } = {}
			for index, stage in plan do
				Assert.truthy(type(stage.label) == "string" and #stage.label > 0, id .. " libellé " .. index)
				Assert.truthy(stage.duration > 0, id .. " durée " .. index)
				if index == 1 then
					Assert.equal(stage.startAt, 0, id .. " début")
				else
					Assert.truthy(stage.startAt > plan[index - 1].startAt, id .. " ordre " .. index)
					Assert.truthy(stage.startAt >= previousEnd, id .. " chevauchement " .. index)
				end
				previousEnd = stage.startAt + stage.duration
				Assert.truthy(#stage.parts > 0, id .. " pièces " .. index)
				for _, partName in stage.parts do
					Assert.falsy(seenParts[partName] == true, id .. " pièce en double " .. partName)
					seenParts[partName] = true
				end
			end
			assertClose(Progression.getTotalDuration(id) or -1, previousEnd, id .. " durée totale")
			Assert.truthy((Progression.getTotalDuration(id) or 0) <= Progression.MAX_TOTAL_DURATION, id)
		end
		Assert.isNil(Progression.getPlan("inconnu"))
		Assert.isNil(Progression.getStageCount("inconnu"))
		Assert.isNil(Progression.getTotalDuration("inconnu"))
		Assert.isNil(Progression.buildRevealPlan("inconnu", {}))
		Assert.isNil(Progression.createPlayback("inconnu"))
		Assert.isNil(Progression.getStageForPart("inconnu", "Slab"))
	end)

	h:add("pièces : étape attendue pour chaque élément et repli sur l'étape finale", function()
		local keyParts: { [string]: { { any } } } = {
			foundation = {
				{ "FormworkNorth", 1 },
				{ "CornerSE", 1 },
				{ "Slab", 2 },
				{ "EdgeEast", 2 },
			},
			walls = {
				{ "WallNorth", 1 },
				{ "PilasterNE", 1 },
				{ "WallWest", 2 },
				{ "CapEast", 2 },
				{ "WallSouthWest", 3 },
				{ "DoorBeam", 3 },
			},
			oven = {
				{ "Plinth", 1 },
				{ "Firewood2", 1 },
				{ "Base", 2 },
				{ "Dome", 2 },
				{ "Mouth", 3 },
				{ "Fire", 3 },
				{ "FlameCenter", 3 },
			},
			counter = {
				{ "ToeKick", 1 },
				{ "Base", 1 },
				{ "Top", 2 },
				{ "DoughBoard", 3 },
				{ "RegisterScreen", 3 },
				{ "PizzaBox2", 3 },
			},
			display = {
				{ "Base", 1 },
				{ "Rim", 1 },
				{ "GlassCase", 2 },
				{ "Tray", 2 },
				{ "Pizza2", 3 },
				{ "SignBoard", 3 },
				{ "Pepperoni2B", 3 },
			},
		}
		for _, id in ConstructionRules.PROGRESSION_IDS do
			local stageCount = Progression.getStageCount(id) or 0
			for _, entry in keyParts[id] do
				Assert.equal(Progression.getStageForPart(id, entry[1]), entry[2], id .. " / " .. entry[1])
			end
			Assert.equal(
				Progression.getStageForPart(id, "PieceAjouteePlusTard"),
				stageCount,
				id .. " : pièce inconnue à l'étape finale"
			)
			for _, name in partNamesOf(id) do
				local stage = Progression.getStageForPart(id, name) or 0
				Assert.truthy(stage >= 1 and stage <= stageCount, id .. " / " .. name)
			end
		end
	end)

	h:add("plan de révélation : adapté aux pièces présentes, sans doublon, horaires conservés", function()
		local wallsPlan = Progression.getPlan("walls")
		Assert.truthy(wallsPlan ~= nil)
		local reveal = Progression.buildRevealPlan("walls", { "DoorBeam", "WallNorth", "PieceInconnue", "WallNorth" })
		Assert.truthy(reveal ~= nil)
		if wallsPlan == nil or reveal == nil then
			return
		end
		Assert.equal(#reveal, #wallsPlan)
		for index, stage in wallsPlan do
			Assert.equal(reveal[index].id, stage.id)
			Assert.equal(reveal[index].label, stage.label)
			Assert.equal(reveal[index].startAt, stage.startAt)
			Assert.equal(reveal[index].duration, stage.duration)
		end
		Assert.deepEqual(reveal[1].parts, { "WallNorth" })
		Assert.deepEqual(reveal[2].parts, {})
		Assert.deepEqual(reveal[3].parts, { "DoorBeam", "PieceInconnue" })
		-- Le plan de référence n'est jamais modifié par la construction d'un plan de révélation.
		Assert.equal(#wallsPlan[1].parts, 5)
		Assert.equal(wallsPlan[1].parts[1], "WallNorth")
		local empty = Progression.buildRevealPlan("walls", {})
		Assert.truthy(empty ~= nil)
		if empty == nil then
			return
		end
		Assert.equal(#empty, 3)
		for _, stage in empty do
			Assert.deepEqual(stage.parts, {})
		end
		Assert.isNil(Progression.buildRevealPlan("inconnu", { "Slab" }))
	end)

	h:add("achat : la construction achetée atteint son état final à la fin du déroulé", function()
		local player = newPlayer()
		touchAll(player, "clear_lot", 4)
		touchAll(player, "trace_slab", 3)
		local ok, reason, price = tryBuild(player, "foundation")
		Assert.truthy(ok, "fondation : " .. tostring(reason))
		Assert.equal(price, 0)
		Assert.equal(player.owned.foundation, true)
		Assert.equal(player.money, 80)
		Assert.equal(player.plot.Foundation, 1)
		-- L'animation est préparée à l'achat sans retarder l'état du joueur.
		Assert.equal(player.playbacks.foundation.status, "pending")
		Assert.equal(player.playbacks.foundation.revealed, 0)

		local foundationResult, foundationLog = drivePlayback(player.playbacks.foundation, "foundation")
		Assert.equal(foundationResult.status, "done")
		Assert.truthy(foundationResult.finalized)
		Assert.truthy(Progression.isTerminal(foundationResult))
		Assert.falsy(Progression.needsRecovery(foundationResult))
		Assert.equal(foundationResult.revealed, 2)
		Assert.deepEqual(foundationLog.revealed, { "prepared", "finished" })
		assertWaits(foundationLog.waits, { 0.35 })
		Assert.deepEqual(foundationLog.visible, sortedNames(partNamesOf("foundation")))
		Assert.equal(#foundationLog.visible, 13)
		Assert.equal(player.plot.Foundation, 1)

		-- Murs : achat à 25 €, contrat raise_walls validé (+30 €), déroulé complet en 3 étapes.
		local wallsResult, wallsLog, wallsPrice = buyAndDrive(player, "walls")
		Assert.equal(wallsPrice, 25)
		Assert.equal(wallsResult.status, "done")
		Assert.equal(wallsResult.revealed, 3)
		Assert.deepEqual(wallsLog.revealed, { "back", "sides", "front" })
		assertWaits(wallsLog.waits, { 0.35, 0.4 })
		Assert.deepEqual(wallsLog.visible, sortedNames(partNamesOf("walls")))
		Assert.equal(#wallsLog.visible, 22)
		Assert.equal(player.plot.Foundation, 1)
		Assert.equal(player.plot.Walls, 1)
		Assert.equal(player.money, 85)
		Assert.equal(activeId(player), "kitchen")
	end)

	h:add("étapes visuelles : ordre, horaires et pièces visibles à chaque étape", function()
		local expectedWaits: { [string]: { number } } = {
			foundation = { 0.35 },
			walls = { 0.35, 0.4 },
			oven = { 0.35, 0.45 },
			counter = { 0.35, 0.4 },
			display = { 0.35, 0.4 },
		}
		for _, id in ConstructionRules.PROGRESSION_IDS do
			local result, log = drivePlayback(newPlayback(id), id)
			Assert.equal(result.status, "done", id)
			Assert.deepEqual(log.revealed, stageIdsOf(id), id)
			assertWaits(log.waits, expectedWaits[id])
			local stageCount = Progression.getStageCount(id) or 0
			Assert.equal(#log.visibleByStage, stageCount, id)
			for index = 1, stageCount do
				Assert.deepEqual(log.visibleByStage[index], expectedVisibleAt(id, index), id .. " étape " .. index)
				Assert.truthy(#log.visibleByStage[index] > 0, id .. " étape vide " .. index)
			end
			-- Les pièces de l'étape suivante n'apparaissent pas avant leur heure.
			local stages = Progression.getPlan(id) or {}
			for index = 2, stageCount do
				local previous = log.visibleByStage[index - 1]
				for _, partName in stages[index].parts do
					for _, visibleName in previous do
						Assert.truthy(visibleName ~= partName, id .. " : " .. partName .. " visible trop tôt")
					end
				end
			end
			Assert.deepEqual(log.visible, sortedNames(partNamesOf(id)), id)
		end
	end)

	h:add(
		"achat unique : une construction possédée ne peut pas être rachetée, aucune animation en double",
		function()
			local player = newPlayer()
			reachWalls(player)
			local createdBefore = player.playbacksCreated
			local ok, _, price = tryBuild(player, "walls")
			Assert.truthy(ok)
			Assert.equal(price, 25)
			Assert.equal(player.money, 85)
			Assert.equal(player.playbacksCreated, createdBefore + 1)
			local wallsPlayback = player.playbacks.walls
			Assert.truthy(wallsPlayback ~= nil)

			-- Deuxième achat (même après le délai anti-spam) : refusé, rien ne change.
			local okAgain, reasonAgain, priceAgain = tryBuild(player, "walls")
			Assert.falsy(okAgain)
			Assert.equal(reasonAgain, "owned")
			Assert.isNil(priceAgain)
			Assert.equal(player.money, 85)
			Assert.equal(player.plot.Walls, 1)
			Assert.equal(player.playbacksCreated, createdBefore + 1)
			Assert.equal(player.playbacks.walls, wallsPlayback)
			Assert.equal(wallsPlayback.revealed, 0)
			Assert.equal(reconcileNow(player), 0)
			Assert.equal(player.money, 85)

			-- Le déroulé se termine une seule fois : le relancer ne refait rien.
			local result, log = drivePlayback(wallsPlayback, "walls")
			Assert.equal(result.status, "done")
			Assert.equal(result.revealed, 3)
			Assert.equal(#log.revealed, 3)
			local replayResult, replayLog = drivePlayback(wallsPlayback, "walls")
			Assert.equal(replayResult.status, "done")
			Assert.equal(replayResult.revealed, 3)
			Assert.deepEqual(replayLog.revealed, {})
			Assert.deepEqual(replayLog.waits, {})
		end
	)

	h:add("animation interrompue : la construction payée reste acquise et l'état final est récupérable", function()
		local player = newPlayer()
		reachKitchen(player)
		local ok, reason, price = tryBuild(player, "oven")
		Assert.truthy(ok, "four : " .. tostring(reason))
		Assert.equal(price, 40)
		Assert.equal(player.money, 45)
		Assert.equal(player.plot.Oven, 1)
		local playback = player.playbacks.oven
		Assert.truthy(playback ~= nil)

		-- Interruption après la première étape (déconnexion, rafraîchissement, arrêt du serveur).
		local result, log = drivePlayback(playback, "oven", { interruptAfterStage = 1 })
		Assert.equal(result.status, "interrupted")
		Assert.truthy(result.finalized)
		Assert.truthy(Progression.isTerminal(result))
		Assert.truthy(Progression.needsRecovery(result))
		Assert.equal(result.revealed, 1)
		Assert.deepEqual(log.revealed, { "site" })
		Assert.deepEqual(log.errors, {})

		-- La possession, l'argent et le contrat restent ceux de l'achat.
		Assert.equal(player.owned.oven, true)
		Assert.equal(player.money, 45)
		Assert.equal(player.plot.Oven, 1)
		Assert.falsy(player.state.completed.kitchen == true)
		Assert.equal(activeId(player), "kitchen")
		Assert.equal(reconcileNow(player), 0)
		Assert.equal(player.money, 45)

		-- État final récupérable : toutes les pièces redeviennent visibles.
		recoverParts(log.parts)
		Assert.deepEqual(sortedVisible(log.parts), sortedNames(partNamesOf("oven")))

		-- Sauvegarde immédiate : la construction interrompue est bien enregistrée.
		local record = savePlayer(player)
		Assert.equal(record.data.money, 45)
		Assert.equal(record.v7.constructions.oven, true)
		Assert.equal(record.v7.constructions.counter, false)
		Assert.falsy(record.v7.startup.completed.kitchen == true)

		-- Un état terminal n'est jamais écrasé et un déroulé finalisé ne redémarre pas.
		Assert.equal(Progression.complete(result).status, "interrupted")
		Assert.equal(Progression.fail(result).status, "interrupted")
		Assert.equal(Progression.interrupt(result).status, "interrupted")
		local replayResult, replayLog = drivePlayback(playback, "oven")
		Assert.equal(replayResult.status, "interrupted")
		Assert.equal(replayResult.revealed, 1)
		Assert.deepEqual(replayLog.revealed, {})
		Assert.deepEqual(replayLog.waits, {})

		-- Interruption avant la moindre étape (annulation immédiate).
		local stoppedResult, stoppedLog = drivePlayback(newPlayback("walls"), "walls", { cancelFromStart = true })
		Assert.equal(stoppedResult.status, "interrupted")
		Assert.equal(stoppedResult.revealed, 0)
		Assert.truthy(Progression.needsRecovery(stoppedResult))
		Assert.deepEqual(stoppedLog.revealed, {})
		Assert.deepEqual(stoppedLog.waits, {})
	end)

	h:add("reconnexion : l'état final est reconstruit directement, sans rejouer d'animation", function()
		local player = newPlayer()
		reachOpenService(player) -- fondation, murs, four, comptoir achetés (50 €, open_service actif)
		Assert.equal(player.money, 50)
		Assert.equal(activeId(player), "open_service")
		local record = savePlayer(player)
		Assert.equal(record.v7.startup.legacy, false)
		Assert.equal(record.v7.constructions.display, false)
		for _, id in { "foundation", "walls", "oven", "counter" } do
			Assert.equal(record.v7.constructions[id], true, id)
		end

		-- Nouvelle session : parcelle vide, aucun déroulé en cours.
		local reconnected, reloaded = reconnect(record)
		Assert.equal(reloaded.money, 50)
		Assert.equal(countKeys(reconnected.plot), 0)
		Assert.equal(countKeys(reconnected.playbacks), 0)
		Assert.equal(reconnected.playbacksCreated, 0)

		-- Reconstruction au chargement (ensureOwned) : modèles finaux directs, sans animation.
		local rebuilt = ensureOwned(reconnected)
		Assert.deepEqual(rebuilt, { "foundation", "walls", "oven", "counter" })
		Assert.equal(countKeys(reconnected.playbacks), 0)
		Assert.equal(reconnected.playbacksCreated, 0)
		for _, id in ConstructionRules.PROGRESSION_IDS do
			local expected = if id == "display" then nil else 1
			Assert.equal(reconnected.plot[MODEL_NAMES[id]], expected, id)
		end
		Assert.equal(reconnected.money, 50)
		Assert.equal(activeId(reconnected), "open_service")
		Assert.equal(reconnected.owned.display, false)

		-- Les rafraîchissements suivants ne recréent rien.
		Assert.deepEqual(ensureOwned(reconnected), {})
		Assert.equal(reconnected.plot.Foundation, 1)
		Assert.equal(reconnected.plot.Walls, 1)
		Assert.equal(reconnected.plot.Oven, 1)
		Assert.equal(reconnected.plot.Counter, 1)
		Assert.equal(reconnected.plot.Display, nil)
	end)

	h:add("reconstruction : aucun doublon après plusieurs rafraîchissements ni après un nouvel achat", function()
		-- Parcelle contenant déjà un élément non possédé : il n'est ni recréé ni supprimé.
		local partial = newPlayer()
		partial.owned.foundation = true
		partial.plot.Oven = 1
		Assert.deepEqual(ensureOwned(partial), { "foundation" })
		Assert.equal(partial.plot.Foundation, 1)
		Assert.equal(partial.plot.Oven, 1)
		Assert.deepEqual(ensureOwned(partial), {})
		Assert.equal(partial.plot.Foundation, 1)
		Assert.equal(partial.plot.Oven, 1)

		-- Joueur reconnecté en plein chantier : reconstruction puis rafraîchissements répétés.
		local player = newPlayer()
		reachKitchen(player) -- fondation offerte + murs achetés (85 €, kitchen actif)
		local record = savePlayer(player)
		local reconnected = reconnect(record)
		Assert.deepEqual(ensureOwned(reconnected), { "foundation", "walls" })
		for _ = 1, 3 do
			Assert.deepEqual(ensureOwned(reconnected), {})
		end
		Assert.equal(reconnected.plot.Foundation, 1)
		Assert.equal(reconnected.plot.Walls, 1)
		Assert.equal(reconnected.playbacksCreated, 0)

		-- Achat du four : seul le four est construit et animé, pas les éléments déjà présents.
		Assert.truthy(tryBuild(reconnected, "oven"))
		Assert.equal(reconnected.plot.Oven, 1)
		Assert.equal(reconnected.plot.Foundation, 1)
		Assert.equal(reconnected.plot.Walls, 1)
		Assert.equal(reconnected.playbacksCreated, 1)
		Assert.truthy(reconnected.playbacks.oven ~= nil)
		Assert.equal(reconnected.plot.Counter, nil)
		-- Le four est déjà là : un nouvel appel de reconstruction ne fait rien.
		Assert.deepEqual(ensureOwned(reconnected), {})
		Assert.equal(reconnected.plot.Oven, 1)
	end)

	h:add("multijoueur : une parcelle n'affecte jamais celle d'un autre joueur", function()
		local playerA = newPlayer()
		local playerB = newPlayer()
		reachWalls(playerA)
		reachWalls(playerB)
		Assert.equal(playerA.money, 80)
		Assert.equal(playerB.money, 80)

		local okA, _, priceA = tryBuild(playerA, "walls")
		Assert.truthy(okA)
		Assert.equal(priceA, 25)
		Assert.equal(playerA.money, 85)
		Assert.equal(playerB.money, 80)
		Assert.equal(playerB.owned.walls, false)
		Assert.equal(playerB.plot.Walls, nil)
		Assert.equal(playerB.playbacksCreated, 1) -- seulement la fondation de B
		Assert.equal(playerB.playbacks.walls, nil)

		-- B tente d'agir sur la parcelle de A : refusé avant toute construction ou dépense.
		local okB, reasonB = tryBuild(playerB, "walls", { ownerMatches = false })
		Assert.falsy(okB)
		Assert.equal(reasonB, "owner")
		Assert.equal(playerA.plot.Walls, 1)
		Assert.equal(playerB.plot.Walls, nil)
		Assert.equal(playerB.money, 80)
		Assert.equal(playerB.owned.walls, false)
		Assert.equal(countKeys(playerB.playbacks), 1)

		-- Les déroulés sont indépendants : celui de A ne touche pas B, et inversement.
		local resultA, logA = drivePlayback(playerA.playbacks.walls, "walls")
		Assert.equal(resultA.status, "done")
		Assert.equal(#logA.visible, #partNamesOf("walls"))
		Assert.equal(playerB.playbacks.walls, nil)
		Assert.equal(playerB.plot.Walls, nil)

		Assert.truthy(tryBuild(playerB, "walls"))
		Assert.equal(playerB.money, 85)
		Assert.equal(playerB.plot.Walls, 1)
		Assert.equal(playerB.playbacksCreated, 2)
		Assert.truthy(playerB.playbacks.walls ~= playerA.playbacks.walls)
		Assert.equal(playerB.playbacks.walls.status, "pending")
		local resultB, logB = drivePlayback(playerB.playbacks.walls, "walls")
		Assert.equal(resultB.status, "done")
		Assert.equal(#logB.visible, #partNamesOf("walls"))
		Assert.equal(playerA.playbacks.walls.status, "done")
		Assert.equal(playerA.plot.Foundation, 1)
		Assert.equal(playerB.plot.Foundation, 1)
		Assert.equal(playerA.plot.Walls, 1)
		Assert.equal(playerB.plot.Walls, 1)
	end)

	h:add("interactions répétées ou presque simultanées : un seul débit, une seule animation", function()
		local player = newPlayer()
		reachWalls(player)
		local createdBefore = player.playbacksCreated

		-- Deux déclenchements au même instant (délai anti-spam écoulé pour chacun) : un seul aboutit.
		local okFirst, reasonFirst, priceFirst = tryBuild(player, "walls")
		Assert.truthy(okFirst, "premier achat : " .. tostring(reasonFirst))
		Assert.equal(priceFirst, 25)
		local okSecond, reasonSecond, priceSecond = tryBuild(player, "walls")
		Assert.falsy(okSecond)
		Assert.equal(reasonSecond, "owned")
		Assert.isNil(priceSecond)
		Assert.equal(player.money, 85)
		Assert.equal(player.plot.Walls, 1)
		Assert.equal(player.playbacksCreated, createdBefore + 1)
		Assert.equal(countKeys(player.state.completed), 4)
		Assert.equal(reconcileNow(player), 0)
		Assert.equal(player.money, 85)

		-- Pendant l'animation en cours, toutes les interactions restent refusées.
		Assert.equal(player.playbacks.walls.status, "pending")
		local okCooldown, reasonCooldown = tryBuild(player, "walls", { cooldownReady = false })
		Assert.falsy(okCooldown)
		Assert.equal(reasonCooldown, "cooldown")
		local okDuring, reasonDuring = tryBuild(player, "walls")
		Assert.falsy(okDuring)
		Assert.equal(reasonDuring, "owned")
		Assert.equal(player.money, 85)
		Assert.equal(player.plot.Walls, 1)
		Assert.equal(player.playbacksCreated, createdBefore + 1)
		Assert.equal(player.playbacks.walls.revealed, 0)
	end)

	h:add(
		"legacy et sauvegarde : schéma v7 inchangé, aucune nouvelle donnée, anciennes fiches préservées",
		function()
			Assert.equal(SaveSchema.DATA_VERSION, 7)
			Assert.equal(SaveSchema.RECORD_SCHEMA, 1)

			-- Sauvegarde après des achats progressifs (dont une animation interrompue) : le bloc v7
			-- garde exactement ses quatre clés, aucun état d'animation n'est sauvegardé.
			local player = newPlayer()
			reachWalls(player)
			Assert.truthy(tryBuild(player, "walls"))
			drivePlayback(player.playbacks.walls, "walls", { interruptAfterStage = 1 })
			local record = savePlayer(player)
			Assert.equal(countKeys(record.v7), 4)
			Assert.equal(record.v7.schema, 1)
			Assert.equal(record.v7.constructions.foundation, true)
			Assert.equal(record.v7.constructions.walls, true)
			Assert.isNil(record.v7.playback)
			Assert.isNil(record.v7.progression)
			Assert.isNil(record.v7.animations)
			Assert.equal(countKeys(record.v7.constructions), countKeys(Constructions.createOwned()))
			Assert.equal(record.v7.startup.legacy, false)
			local completedCount = 0
			for _, contract in CONTRACTS do
				if record.v7.startup.completed[contract.id] == true then
					completedCount += 1
				end
			end
			Assert.equal(completedCount, 4)
			Assert.equal(record.v7.startup.completed.clear_lot, true)
			Assert.equal(record.v7.startup.completed.raise_walls, true)
			Assert.falsy(record.v7.startup.completed.kitchen == true)

			-- Ancienne fiche v7 d'un joueur legacy : constructions, employés, recettes et Prestige
			-- sont conservés tels quels ; rien n'est réattribué et aucune animation n'est créée.
			local legacyV7 = {
				schema = 1,
				constructions = {},
				zones = { base = true, terrace = true },
				startup = { completed = {}, legacy = true, spots = {} },
			}
			for _, id in Constructions.LEGACY_V1_OWNED do
				legacyV7.constructions[id] = true
			end
			local legacyData = SaveSchema.sanitize({
				version = 7,
				money = 500,
				employees = { chef = 3, serveur = 2 },
				recipes = { Margherita = true, Pepperoni = true },
				prestige = { rebirths = 2, stars = 4, perks = { cookSpeed = 1 } },
			}, legacyV7, deps, NOW)
			Assert.equal(legacyData.startup.legacy, true)
			Assert.equal(legacyData.money, 500)
			Assert.equal(legacyData.employees.chef, 3)
			Assert.equal(legacyData.employees.serveur, 2)
			Assert.equal(legacyData.recipes.Pepperoni, true)
			Assert.equal(legacyData.prestige.rebirths, 2)
			Assert.equal(legacyData.prestige.stars, 4)
			Assert.equal(legacyData.prestige.perks.cookSpeed, 1)
			for _, id in Constructions.LEGACY_V1_OWNED do
				Assert.equal(legacyData.constructions[id], true, "legacy " .. id)
			end
			Assert.truthy(StartupRules.getProgress(CONTRACTS, legacyData.startup).completed)
			Assert.isNil(StartupRules.getActive(CONTRACTS, legacyData.startup))
			Assert.deepEqual(ConstructionRules.getOfferedIds(nil), {})
			Assert.equal(countKeys(legacyData.constructions), countKeys(Constructions.createOwned()))

			-- Ancien joueur rechargé sur une parcelle vide : reconstruction finale des cinq
			-- constructions historiques, sans animation ni débit, argent et données intacts.
			local legacyPlayer = newPlayer()
			legacyPlayer.money = legacyData.money
			legacyPlayer.state = legacyData.startup
			legacyPlayer.owned = legacyData.constructions
			legacyPlayer.employees = { chef = legacyData.employees.chef, serveur = legacyData.employees.serveur }
			legacyPlayer.recipes = clone(legacyData.recipes)
			Assert.deepEqual(ensureOwned(legacyPlayer), ConstructionRules.PROGRESSION_IDS)
			Assert.equal(legacyPlayer.money, 500)
			Assert.equal(legacyPlayer.playbacksCreated, 0)
			Assert.equal(countKeys(legacyPlayer.playbacks), 0)
			for _, id in ConstructionRules.PROGRESSION_IDS do
				Assert.equal(legacyPlayer.plot[MODEL_NAMES[id]], 1, id)
			end
			Assert.deepEqual(ensureOwned(legacyPlayer), {})
		end
	)

	h:add("économie et contrats intacts : récompenses 160 €, dépenses 110 €, solde final 50 €", function()
		-- Montants des six contrats inchangés.
		local expectedRewards: { [string]: number } = {
			clear_lot = 30,
			trace_slab = 30,
			first_stone = 20,
			raise_walls = 30,
			kitchen = 30,
			open_service = 20,
		}
		local totalRewards = 0
		for _, contract in CONTRACTS do
			Assert.equal(contract.reward, expectedRewards[contract.id], contract.id)
			totalRewards += contract.reward
		end
		Assert.equal(totalRewards, 160)
		Assert.equal(countKeys(expectedRewards), #CONTRACTS)

		-- Prix des constructions du chantier et des options inchangés.
		local expectedPrices: { [string]: number } = {
			foundation = 0,
			walls = 25,
			oven = 40,
			counter = 25,
			display = 20,
			windows = 20,
			door = 20,
			roof = 35,
			tables = 30,
			lighting = 30,
			decor = 40,
			terrace = 450,
			storage = 900,
			proKitchen = 2000,
			diningRoom = 3500,
		}
		local totalCost = 0
		for id, price in expectedPrices do
			Assert.equal(Constructions.getPrice(id), price, id)
		end
		for _, id in ConstructionRules.PROGRESSION_IDS do
			totalCost += Constructions.getPrice(id) or 0
		end
		Assert.equal(totalCost, 110)

		-- Chaîne complète avec animations normales : 0 € → 50 €.
		local player = newPlayer()
		local spent = 0
		touchAll(player, "clear_lot", 4)
		touchAll(player, "trace_slab", 3)
		Assert.equal(player.money, 60)
		Assert.equal(activeId(player), "first_stone")
		local hiredBefore, hireBeforeReason = tryHireChef(player) -- Chef hors open_service
		Assert.falsy(hiredBefore)
		Assert.equal(hireBeforeReason, "not_offered")

		local function build(id: string, expectedPrice: number)
			local result, log, price = buyAndDrive(player, id)
			Assert.equal(price, expectedPrice, id)
			Assert.equal(result.status, "done", id)
			Assert.equal(#log.visible, #partNamesOf(id), id)
			spent += price or 0
		end
		build("foundation", 0)
		Assert.equal(player.money, 80)
		build("walls", 25)
		Assert.equal(player.money, 85)
		build("oven", 40)
		Assert.equal(player.money, 45)
		build("counter", 25)
		Assert.equal(player.money, 50)
		build("display", 20)
		Assert.equal(player.money, 30)
		Assert.equal(activeId(player), "open_service")
		local hired, hireReason = tryHireChef(player)
		Assert.truthy(hired, "Chef : " .. tostring(hireReason))
		Assert.equal(player.employees.chef, 1)
		Assert.equal(player.employees.serveur, 0)
		Assert.equal(player.money, 50)
		Assert.equal(spent, 110)
		Assert.equal(totalRewards - spent, 50)
		Assert.equal(reconcileNow(player), 0)
		Assert.equal(player.money, 50)
		Assert.truthy(StartupRules.getProgress(CONTRACTS, player.state).completed)
		for _, contract in CONTRACTS do
			Assert.equal(player.state.completed[contract.id], true, contract.id)
		end
		for _, id in ConstructionRules.PROGRESSION_IDS do
			Assert.equal(player.plot[MODEL_NAMES[id]], 1, id)
			Assert.equal(player.playbacks[id].status, "done", id)
		end
	end)

	h:add("erreurs et interruptions : la progression continue et le solde final reste 50 €", function()
		local player = newPlayer()
		local spent = 0
		local function buy(id: string, expectedPrice: number): any
			local ok, reason, price = tryBuild(player, id)
			Assert.truthy(ok, id .. " : " .. tostring(reason))
			Assert.equal(price, expectedPrice, id)
			spent += price or 0
			return player.playbacks[id]
		end

		touchAll(player, "clear_lot", 4)
		touchAll(player, "trace_slab", 3)

		-- 1. Fondation : animation interrompue après la première étape, puis état final récupéré.
		local foundationPlayback = buy("foundation", 0)
		local foundationResult, foundationLog = drivePlayback(foundationPlayback, "foundation", {
			interruptAfterStage = 1,
		})
		Assert.equal(foundationResult.status, "interrupted")
		Assert.deepEqual(foundationLog.revealed, { "prepared" })
		recoverParts(foundationLog.parts)
		Assert.deepEqual(sortedVisible(foundationLog.parts), sortedNames(partNamesOf("foundation")))
		Assert.equal(player.owned.foundation, true)
		Assert.equal(player.money, 80)
		Assert.equal(activeId(player), "raise_walls")

		-- 2. Murs : erreur de rendu à la deuxième étape, signalée, puis état final récupéré.
		local wallsPlayback = buy("walls", 25)
		local wallsResult, wallsLog = drivePlayback(wallsPlayback, "walls", { failAtStage = 2 })
		Assert.equal(wallsResult.status, "failed")
		Assert.truthy(Progression.isTerminal(wallsResult))
		Assert.truthy(Progression.needsRecovery(wallsResult))
		Assert.equal(wallsResult.revealed, 1)
		Assert.deepEqual(wallsLog.revealed, { "back" })
		Assert.deepEqual(wallsLog.errors, { "sides:2" })
		recoverParts(wallsLog.parts)
		Assert.deepEqual(sortedVisible(wallsLog.parts), sortedNames(partNamesOf("walls")))
		Assert.equal(player.owned.walls, true)
		Assert.equal(player.money, 85)
		Assert.equal(activeId(player), "kitchen")

		-- 3. Four : erreur d'attente avant la deuxième étape, puis état final récupéré.
		local ovenPlayback = buy("oven", 40)
		local ovenResult, ovenLog = drivePlayback(ovenPlayback, "oven", { failWaitAtStage = 2 })
		Assert.equal(ovenResult.status, "failed")
		Assert.equal(ovenResult.revealed, 1)
		Assert.deepEqual(ovenLog.revealed, { "site" })
		Assert.deepEqual(ovenLog.errors, { "structure:2" })
		recoverParts(ovenLog.parts)
		Assert.deepEqual(sortedVisible(ovenLog.parts), sortedNames(partNamesOf("oven")))
		Assert.equal(player.money, 45)

		-- 4. Comptoir : annulation pendant l'attente de la deuxième étape, puis récupération.
		local counterPlayback = buy("counter", 25)
		local counterResult, counterLog = drivePlayback(counterPlayback, "counter", { cancelBeforeStage = 2 })
		Assert.equal(counterResult.status, "interrupted")
		Assert.equal(counterResult.revealed, 1)
		Assert.deepEqual(counterLog.revealed, { "structure" })
		recoverParts(counterLog.parts)
		Assert.deepEqual(sortedVisible(counterLog.parts), sortedNames(partNamesOf("counter")))
		Assert.equal(player.money, 50)
		Assert.equal(player.state.completed.kitchen, true)
		Assert.equal(activeId(player), "open_service")

		-- 5. Présentoir : déroulé normal, puis Chef offert : le chantier se termine à 50 €.
		local displayPlayback = buy("display", 20)
		local displayResult, displayLog = drivePlayback(displayPlayback, "display")
		Assert.equal(displayResult.status, "done")
		Assert.equal(#displayLog.visible, #partNamesOf("display"))
		Assert.equal(player.money, 30)
		local hired, hireReason = tryHireChef(player)
		Assert.truthy(hired, "Chef : " .. tostring(hireReason))
		Assert.equal(player.money, 50)
		Assert.equal(spent, 110)
		Assert.equal(reconcileNow(player), 0)
		Assert.equal(player.money, 50)
		Assert.truthy(StartupRules.getProgress(CONTRACTS, player.state).completed)
		for _, id in ConstructionRules.PROGRESSION_IDS do
			Assert.equal(player.owned[id], true, id)
			Assert.equal(player.plot[MODEL_NAMES[id]], 1, id)
		end

		-- Erreur d'attente : le déroulé s'arrête proprement en "failed" et signale l'étape.
		local failingWait = newPlayback("walls")
		local errorCount = 0
		local failed =
			Progression.drive(failingWait, Progression.buildRevealPlan("walls", partNamesOf("walls")) :: any, {
				wait = function()
					error("attente impossible")
				end,
				reveal = function() end,
				onError = function()
					errorCount += 1
				end,
			})
		Assert.equal(failed.status, "failed")
		Assert.equal(failed.revealed, 1)
		Assert.equal(errorCount, 1)
		Assert.truthy(Progression.needsRecovery(failed))
	end)

	h:add("états terminaux : premier état gagnant et déroulé finalisé jamais rejoué", function()
		local pending = newPlayback("foundation")
		Assert.falsy(Progression.isTerminal(pending))
		Assert.falsy(Progression.needsRecovery(pending))
		local done = Progression.complete(pending)
		Assert.equal(done.status, "done")
		Assert.truthy(Progression.isTerminal(done))
		Assert.falsy(Progression.needsRecovery(done))
		Assert.equal(Progression.interrupt(done).status, "done")
		Assert.equal(Progression.fail(done).status, "done")

		local interrupted = Progression.interrupt(newPlayback("walls"))
		Assert.equal(interrupted.status, "interrupted")
		Assert.truthy(Progression.isTerminal(interrupted))
		Assert.truthy(Progression.needsRecovery(interrupted))
		Assert.equal(Progression.complete(interrupted).status, "interrupted")
		Assert.equal(Progression.fail(interrupted).status, "interrupted")

		local failed = Progression.fail(newPlayback("oven"))
		Assert.equal(failed.status, "failed")
		Assert.truthy(Progression.isTerminal(failed))
		Assert.truthy(Progression.needsRecovery(failed))
		Assert.equal(Progression.complete(failed).status, "failed")
		Assert.equal(Progression.interrupt(failed).status, "failed")

		-- Un déroulé déjà terminal ne réveille aucune étape, même avec des hooks qui échouent.
		for _, entry in { { done, "foundation" }, { interrupted, "walls" }, { failed, "oven" } } do
			local playback = entry[1]
			local id = entry[2]
			local revealPlan = Progression.buildRevealPlan(id, partNamesOf(id))
			Assert.truthy(revealPlan ~= nil)
			local result = Progression.drive(playback, revealPlan :: any, {
				wait = function()
					error("aucune attente attendue")
				end,
				reveal = function()
					error("aucune révélation attendue")
				end,
			})
			Assert.equal(result.status, playback.status)
		end
	end)
end
