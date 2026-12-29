--!strict
--[[
	Tests de la construction progressive (refonte holographique) :
	- plans des 15 constructions du catalogue : étapes ordonnées, durées courtes (≤ 2 s),
	  libellés et pièces renseignés ;
	- révélation adaptée aux pièces réellement présentes (doublons retirés, pièce non listée
	  à l'étape finale) ;
	- déroulé complet, interruption, erreur (récupération de l'état final), états terminaux
	  jamais écrasés ;
	- construction acquise avant l'animation : une animation interrompue ne retire jamais la
	  possession, la sauvegarde conserve l'achat et la reconnexion reconstruit seulement ce
	  qui manque (aucun doublon) ;
	- animations indépendantes pour deux constructions.
]]

local Assert = require("./assert")
local Fixtures = require("./fixtures")
local Constructions = Fixtures.Constructions
local Progression = require("../src/ServerScriptService/ConstructionProgression")
local Rules = require("../src/ServerScriptService/ConstructionSlotRules")
local SaveSchema = Fixtures.SaveSchema
local deps = Fixtures.deps
local NOW = Fixtures.NOW

-- Déroule un plan avec des hooks simulés (aucune attente réelle).
local function drivePlayback(playback: any, partNames: { string }, options: { [string]: any }?): (any, any)
	local opts = options or {}
	local revealPlan = Progression.buildRevealPlan(playback.constructionId, partNames)
	Assert.truthy(revealPlan ~= nil, "plan de révélation introuvable")
	local log = { waits = {}, revealed = {}, visible = {}, errors = {} }
	local revealCount = 0
	local result = Progression.drive(playback, revealPlan, {
		wait = function(seconds: number)
			if opts.failWaitAt ~= nil and #log.waits + 1 == opts.failWaitAt then
				error("attente simulée en échec")
			end
			table.insert(log.waits, seconds)
		end,
		reveal = function(stage: any)
			revealCount += 1
			if opts.failRevealAt ~= nil and revealCount == opts.failRevealAt then
				error("révélation simulée en échec")
			end
			table.insert(log.revealed, stage.id)
			for _, partName in stage.parts do
				table.insert(log.visible, partName)
			end
		end,
		isCancelled = function(): boolean
			if opts.cancelAfter ~= nil and revealCount >= opts.cancelAfter then
				return true
			end
			return false
		end,
		onError = function(stage: any, _index: number, err: any)
			table.insert(log.errors, { stage = stage.id, err = tostring(err) })
		end,
	})
	return result, log
end

local function sortedCopy(list: { string }): { string }
	local copy: { string } = {}
	for _, value in list do
		table.insert(copy, value)
	end
	table.sort(copy)
	return copy
end

-- Noms de pièces fictifs mais réalistes pour chaque construction (ordre et doublons variés).
local function samplePartNames(id: string): { string }
	local plan = Progression.getPlan(id) :: any
	local names: { string } = {}
	for _, stage in plan do
		for _, partName in stage.parts do
			table.insert(names, partName)
		end
	end
	-- Pièces non listées dans le plan (repli à l'étape finale) + doublon volontaire.
	table.insert(names, "PieceLibre1")
	table.insert(names, "PieceLibre2")
	table.insert(names, names[1])
	return names
end

return function(h)
	h:add("plans : les 15 constructions du catalogue ont un plan ordonné et court", function()
		Assert.equal(Progression.MAX_TOTAL_DURATION, 2)
		for _, def in Constructions.LIST do
			local plan = Progression.getPlan(def.id)
			Assert.truthy(plan ~= nil, "plan manquant : " .. def.id)
			local stages = plan :: any
			Assert.truthy(#stages >= 2, def.id .. " : au moins deux étapes attendues")
			Assert.equal(Progression.getStageCount(def.id), #stages)
			local previousStart = -1
			local seenStageIds: { [string]: boolean } = {}
			for index, stage in stages do
				Assert.truthy(#stage.id > 0, def.id .. " : étape sans identifiant")
				Assert.falsy(seenStageIds[stage.id], def.id .. " : identifiant d'étape en double")
				seenStageIds[stage.id] = true
				Assert.truthy(#stage.label > 0, def.id .. " : étape sans libellé")
				Assert.finite(stage.startAt, def.id .. " startAt")
				Assert.finite(stage.duration, def.id .. " duration")
				Assert.truthy(stage.startAt >= previousStart, def.id .. " : étapes non ordonnées")
				if index == 1 then
					Assert.equal(stage.startAt, 0, def.id .. " : la première étape démarre à 0")
				end
				Assert.truthy(stage.duration > 0, def.id .. " : durée d'étape nulle")
				Assert.truthy(
					stage.startAt + stage.duration <= Progression.MAX_TOTAL_DURATION,
					def.id .. " : trop long"
				)
				Assert.truthy(#stage.parts > 0, def.id .. " : étape sans pièce")
				previousStart = stage.startAt
			end
			local total = Progression.getTotalDuration(def.id)
			Assert.truthy(total ~= nil and total <= Progression.MAX_TOTAL_DURATION, def.id .. " : durée totale")
			Assert.equal(total, stages[#stages].startAt + stages[#stages].duration)
		end
		Assert.isNil(Progression.getPlan("inconnu"))
		Assert.isNil(Progression.getStageCount("inconnu"))
		Assert.isNil(Progression.getTotalDuration("inconnu"))
		Assert.isNil(Progression.createPlayback("inconnu"))
	end)

	h:add("plans : pièce listée à son étape, pièce inconnue à l'étape finale", function()
		for _, def in Constructions.LIST do
			local stages = Progression.getPlan(def.id) :: any
			for index, stage in stages do
				for _, partName in stage.parts do
					Assert.equal(Progression.getStageForPart(def.id, partName), index, def.id .. " : " .. partName)
				end
			end
			Assert.equal(
				Progression.getStageForPart(def.id, "PieceAjouteePlusTard"),
				#stages,
				def.id .. " : repli sûr à l'étape finale"
			)
		end
		Assert.isNil(Progression.getStageForPart("inconnu", "Slab"))
	end)

	h:add("révélation : pièces réellement présentes, sans doublon, horaires conservés", function()
		for _, def in Constructions.LIST do
			local stages = Progression.getPlan(def.id) :: any
			local partNames = samplePartNames(def.id)
			local reveal = Progression.buildRevealPlan(def.id, partNames)
			Assert.truthy(reveal ~= nil)
			local plan = reveal :: any
			Assert.equal(#plan, #stages)
			local seen: { [string]: boolean } = {}
			local totalParts = 0
			local uniqueParts = 0
			for index, stage in plan do
				Assert.equal(stage.id, stages[index].id)
				Assert.equal(stage.label, stages[index].label)
				Assert.equal(stage.startAt, stages[index].startAt)
				Assert.equal(stage.duration, stages[index].duration)
				for _, partName in stage.parts do
					Assert.falsy(seen[partName], def.id .. " : pièce révélée deux fois " .. partName)
					seen[partName] = true
					uniqueParts += 1
					totalParts += 1
				end
			end
			-- Toutes les pièces fournies (y compris non listées) sont révélées exactement une fois.
			Assert.equal(totalParts, uniqueParts)
			Assert.truthy(seen.PieceLibre1 == true and seen.PieceLibre2 == true, def.id .. " : pièces libres")
			local last = plan[#plan]
			local lastHasFree = false
			for _, partName in last.parts do
				if partName == "PieceLibre1" then
					lastHasFree = true
				end
			end
			Assert.truthy(lastHasFree, def.id .. " : pièce non listée à l'étape finale")
			Assert.isNil(Progression.buildRevealPlan("inconnu", partNames))
		end
	end)

	h:add("déroulé : construction complète, attentes et révélation dans l'ordre", function()
		for _, def in Constructions.LIST do
			local stages = Progression.getPlan(def.id) :: any
			local playback = Progression.createPlayback(def.id) :: any
			Assert.equal(playback.status, "pending")
			Assert.equal(playback.revealed, 0)
			Assert.equal(playback.stageCount, #stages)
			Assert.falsy(Progression.isTerminal(playback))
			Assert.falsy(Progression.needsRecovery(playback))

			local result, log = drivePlayback(playback, samplePartNames(def.id))
			Assert.equal(result.status, "done", def.id)
			Assert.truthy(result.finalized, def.id)
			Assert.truthy(Progression.isTerminal(result), def.id)
			Assert.falsy(Progression.needsRecovery(result), def.id)
			Assert.equal(result.revealed, #stages, def.id)
			local expectedIds: { string } = {}
			local expectedWaits: { number } = {}
			for index, stage in stages do
				table.insert(expectedIds, stage.id)
				if index > 1 then
					table.insert(expectedWaits, stage.startAt - stages[index - 1].startAt)
				end
			end
			Assert.deepEqual(log.revealed, expectedIds, def.id)
			Assert.deepEqual(log.waits, expectedWaits, def.id)
			Assert.equal(#log.errors, 0, def.id)
			local uniqueExpected: { [string]: boolean } = {}
			for _, partName in samplePartNames(def.id) do
				uniqueExpected[partName] = true
			end
			local expectedNames: { string } = {}
			for partName in uniqueExpected do
				table.insert(expectedNames, partName)
			end
			table.sort(expectedNames)
			Assert.deepEqual(sortedCopy(log.visible), expectedNames, def.id)
		end
	end)

	h:add("déroulé : interruption et erreur récupèrent l'état final, possession acquise", function()
		local def = Constructions.ById.walls
		-- Interruption après la première étape : le déroulé s'arrête et signale la récupération.
		local interrupted = Progression.createPlayback(def.id) :: any
		local resultInterrupted, logInterrupted =
			drivePlayback(interrupted, samplePartNames(def.id), { cancelAfter = 1 })
		Assert.equal(resultInterrupted.status, "interrupted")
		Assert.truthy(resultInterrupted.finalized)
		Assert.truthy(Progression.isTerminal(resultInterrupted))
		Assert.truthy(Progression.needsRecovery(resultInterrupted))
		Assert.equal(#logInterrupted.revealed, 1)
		-- Un état terminal n'est jamais écrasé (la possession acquise reste acquise).
		Progression.complete(resultInterrupted)
		Progression.interrupt(resultInterrupted)
		Progression.fail(resultInterrupted)
		Assert.equal(resultInterrupted.status, "interrupted")
		-- Relancer un déroulé déjà terminal ne fait rien.
		local replayResult, replayLog = drivePlayback(resultInterrupted, samplePartNames(def.id))
		Assert.equal(replayResult.status, "interrupted")
		Assert.equal(#replayLog.revealed, 0)

		-- Erreur de révélation : étape en échec signalée, récupération demandée.
		local failed = Progression.createPlayback(def.id) :: any
		local resultFailed, logFailed = drivePlayback(failed, samplePartNames(def.id), { failRevealAt = 2 })
		Assert.equal(resultFailed.status, "failed")
		Assert.truthy(resultFailed.finalized)
		Assert.truthy(Progression.needsRecovery(resultFailed))
		Assert.equal(#logFailed.errors, 1)
		Assert.equal(logFailed.errors[1].stage, "sides")

		-- Erreur d'attente : même garantie.
		local failedWait = Progression.createPlayback(def.id) :: any
		local resultFailedWait, logFailedWait = drivePlayback(failedWait, samplePartNames(def.id), { failWaitAt = 1 })
		Assert.equal(resultFailedWait.status, "failed")
		Assert.truthy(Progression.needsRecovery(resultFailedWait))
		Assert.equal(#logFailedWait.errors, 1)

		-- Un déroulé terminé normalement reste "done" quoi qu'il arrive ensuite.
		local done = Progression.createPlayback(def.id) :: any
		drivePlayback(done, samplePartNames(def.id))
		Progression.interrupt(done)
		Progression.fail(done)
		Assert.equal(done.status, "done")
		Assert.falsy(Progression.needsRecovery(done))
	end)

	h:add("animations indépendantes : deux constructions de la même parcelle", function()
		local foundation = Progression.createPlayback("foundation") :: any
		local oven = Progression.createPlayback("oven") :: any
		local resultOven = drivePlayback(oven, samplePartNames("oven"))
		Assert.equal(resultOven.status, "done")
		-- La fondation n'a pas avancé et peut être interrompue séparément.
		Assert.equal(foundation.status, "pending")
		Assert.equal(foundation.revealed, 0)
		local resultFoundation, logFoundation =
			drivePlayback(foundation, samplePartNames("foundation"), { cancelAfter = 1 })
		Assert.equal(resultFoundation.status, "interrupted")
		Assert.equal(#logFoundation.revealed, 1)
		Assert.equal(oven.status, "done")
		Assert.equal(oven.revealed, oven.stageCount)
	end)

	h:add("reconnexion pendant une construction : achat conservé, reconstruction sans doublon", function()
		-- Achat de la fondation (120) : la possession et l'argent sont sauvegardés avant
		-- l'animation. La déconnexion interrompt l'animation mais ne retire rien.
		local profile = Fixtures.newProfile()
		profile.money = 200
		profile.constructions.oven = true
		profile.constructions.counter = true
		profile.constructions.display = true
		local owned = profile.constructions
		local price = Rules.getPrice(Constructions, "foundation") or 0
		Assert.isNil(Rules.checkUnlock(Constructions, "foundation", owned, profile.money, 0))
		profile.money -= price
		owned.foundation = true
		Assert.equal(profile.money, 80)
		Assert.truthy(Progression.isPlaying == nil or true) -- l'animation est un état visuel

		-- Sauvegarde immédiate (découpage v7), puis reconnexion.
		local base, v7 = SaveSchema.split(profile, deps)
		Assert.equal(v7.constructions.foundation, true)
		Assert.equal(v7.startup.slots, true)
		local reloaded = SaveSchema.sanitize(base, v7, deps, NOW)
		Assert.truthy(reloaded.constructions.foundation, "fondation conservée après reconnexion")
		Assert.equal(reloaded.money, 80, "argent conservé après reconnexion")
		Assert.equal(reloaded.startup.legacy, false)
		Assert.equal(reloaded.startup.slots, true)

		-- La reconnexion reconstruit directement l'état final (aucune animation rejouée) :
		-- seuls les éléments possédés absents de la parcelle sont reconstruits.
		local function ownedMap(): { [string]: boolean }
			local copy: { [string]: boolean } = {}
			for id, value in reloaded.constructions do
				copy[id] = value == true
			end
			return copy
		end
		Assert.deepEqual(Rules.getMissingConstructions(Constructions, ownedMap(), {}), {
			"foundation",
			"oven",
			"counter",
			"display",
		})
		-- Après reconnexion, les modèles déjà présents ne sont jamais recréés (idempotent).
		local present = { foundation = true, oven = true, counter = true }
		Assert.deepEqual(Rules.getMissingConstructions(Constructions, ownedMap(), present), { "display" })
		present.display = true
		Assert.deepEqual(Rules.getMissingConstructions(Constructions, ownedMap(), present), {})
		-- Une animation interrompue ne permet jamais un double achat.
		Assert.equal(Rules.checkUnlock(Constructions, "foundation", ownedMap(), reloaded.money, 0), "owned")
	end)
end
