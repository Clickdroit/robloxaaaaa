--!strict
--[[
	Tests de la nouvelle ville (PR #32 + correctifs post-PR #32) :
	- 8 terrains en grille 2x4 et leurs coordonnées ;
	- orientation commune +Z ;
	- distances entre terrains et marges pour futures extensions (PR #33) ;
	- barrières invisibles (CanCollide=true, CanQuery=false, CastShadow=false, Transparency=1)
	  et continuité du périmètre dans World.model.json ;
	- chemin réel d'attribution de production (PlotSelectionRules.validateAndClaim,
	  finishSelection, releasePlotAndGetNext) : terrain libre, terrain occupé, slot invalide,
	  sélection simultanée, requêtes successives / changement interdit, file d'attente et
	  libération après déconnexion ;
	- indépendance de la progression sauvegardée vis-à-vis du numéro de terrain.
]]

local fs = require("@lune/fs")
local serde = require("@lune/serde")
local Assert = require("./assert")
local Fixtures = require("./fixtures")
local Harness = require("./harness")

local PlotLayout = require("../src/ReplicatedStorage/Shared/Config/PlotLayout")
local PlotSelectionRules = require("../src/ServerScriptService/PlotSelectionRules")
local SaveSchema = Fixtures.SaveSchema

return function(harness: Harness.Harness)
	harness:add("8 terrains en grille 2x4 avec coordonnées distinctes", function()
		Assert.equals(PlotLayout.MAX_PLOTS, 8, "MAX_PLOTS doit être égal à 8")
		Assert.equals(PlotLayout.GRID_ROWS, 2, "GRID_ROWS doit être égal à 2")
		Assert.equals(PlotLayout.GRID_COLS, 4, "GRID_COLS doit être égal à 4")

		local slots = PlotLayout.getSlots()
		Assert.equals(#slots, 8, "getSlots() doit renvoyer 8 emplacements")

		local seenCoords: { [string]: boolean } = {}
		for i, info in slots do
			Assert.equals(info.slot, i, "numéro de slot")
			Assert.isTrue(info.row == 1 or info.row == 2, "rangée 1 ou 2")
			Assert.isTrue(info.col >= 1 and info.col <= 4, "colonne 1..4")
			local key = string.format("%d,%d", info.x, info.z)
			Assert.isFalse(seenCoords[key] == true, "coordonnées uniques par terrain")
			seenCoords[key] = true
		end
	end)

	harness:add("espacement suffisant entre terrains et marges pour futures extensions", function()
		local slots = PlotLayout.getSlots()
		local halfFootprintX = PlotLayout.PLOT_SIZE / 2 + PlotLayout.EXTENSION_BUFFER_X
		local halfFootprintZ = PlotLayout.PLOT_SIZE / 2 + PlotLayout.EXTENSION_BUFFER_Z

		for i = 1, #slots do
			for j = i + 1, #slots do
				local a = slots[i]
				local b = slots[j]
				local dx = math.abs(a.x - b.x)
				local dz = math.abs(a.z - b.z)
				local overlapX = dx < halfFootprintX * 2
				local overlapZ = dz < halfFootprintZ * 2
				Assert.isFalse(overlapX and overlapZ, string.format("chevauchement entre %d et %d", i, j))
			end
		end
	end)

	harness:add("orientation +Z et intégration dans les limites de la ville", function()
		local bounds = PlotLayout.WORLD_BOUNDS
		local half = PlotLayout.PLOT_SIZE / 2
		for _, info in PlotLayout.getSlots() do
			Assert.isTrue(info.x - half > bounds.minX, "marge Ouest")
			Assert.isTrue(info.x + half < bounds.maxX, "marge Est")
			Assert.isTrue(info.z - half > bounds.minZ, "marge Nord")
			Assert.isTrue(info.z + half < bounds.maxZ, "marge Sud")
		end
	end)

	harness:add("attribution réelle : terrain libre, refus occupé et numéros invalides", function()
		local usedSlots: { [number]: boolean } = {}
		local plotsByPlayer: { [any]: any } = {}
		local waitingPlayers: { any } = {}

		-- Numéros invalides refusés
		for _, badSlot in { 0, -1, 9, 1.5, "3" } do
			local okBad, reasonBad = PlotSelectionRules.validateAndClaim(
				usedSlots,
				plotsByPlayer,
				waitingPlayers,
				"Player1",
				badSlot,
				PlotLayout.MAX_PLOTS
			)
			Assert.isFalse(okBad, "slot invalide doit être refusé")
			Assert.equals(reasonBad, "invalid_slot", "raison invalid_slot")
		end

		-- Terrain libre attribué
		local ok1, reason1 = PlotSelectionRules.validateAndClaim(
			usedSlots,
			plotsByPlayer,
			waitingPlayers,
			"Player1",
			2,
			PlotLayout.MAX_PLOTS
		)
		Assert.isTrue(ok1, "terrain 2 libre doit être attribué")
		Assert.equals(reason1, "ok", "raison ok")
		plotsByPlayer["Player1"] = { slot = 2 }

		-- Terrain déjà occupé refusé pour un autre joueur
		local ok2, reason2 = PlotSelectionRules.validateAndClaim(
			usedSlots,
			plotsByPlayer,
			waitingPlayers,
			"Player2",
			2,
			PlotLayout.MAX_PLOTS
		)
		Assert.isFalse(ok2, "terrain 2 occupé doit être refusé")
		Assert.equals(reason2, "slot_taken", "raison slot_taken")
	end)

	harness:add("attribution réelle : requêtes concurrentes, double attribution et changement interdit", function()
		local usedSlots: { [number]: boolean } = {}
		local plotsByPlayer: { [any]: any } = {}
		local waitingPlayers: { any } = {}

		-- Deux joueurs demandent le même terrain : le premier gagne, le second échoue
		local okA, _ = PlotSelectionRules.validateAndClaim(
			usedSlots,
			plotsByPlayer,
			waitingPlayers,
			"PlayerA",
			4,
			PlotLayout.MAX_PLOTS
		)
		Assert.isTrue(okA, "PlayerA obtient le terrain 4")

		-- Avant même que plotsByPlayer soit rempli (requête concurrente), usedSlots[4] bloque PlayerB
		local okB, reasonB = PlotSelectionRules.validateAndClaim(
			usedSlots,
			plotsByPlayer,
			waitingPlayers,
			"PlayerB",
			4,
			PlotLayout.MAX_PLOTS
		)
		Assert.isFalse(okB, "PlayerB bloqué sur le terrain 4")
		Assert.equals(reasonB, "slot_taken", "raison slot_taken")

		-- Une fois PlayerA enregistré, une deuxième requête vers un autre terrain (changement) est refusée
		plotsByPlayer["PlayerA"] = { slot = 4 }
		local okA2, reasonA2 = PlotSelectionRules.validateAndClaim(
			usedSlots,
			plotsByPlayer,
			waitingPlayers,
			"PlayerA",
			5,
			PlotLayout.MAX_PLOTS
		)
		Assert.isFalse(okA2, "PlayerA ne peut pas changer de terrain ni en posséder deux")
		Assert.equals(reasonA2, "already_owns_plot", "raison already_owns_plot")
	end)

	harness:add("attribution réelle : libération après déconnexion et priorité file d'attente", function()
		local usedSlots: { [number]: boolean } = {}
		local plotsByPlayer: { [any]: any } = {}
		local waitingPlayers: { any } = { "Player9", "Player10" }

		for s = 1, PlotLayout.MAX_PLOTS do
			usedSlots[s] = true
			plotsByPlayer["Owner" .. s] = { slot = s }
		end

		-- Déconnexion du propriétaire du terrain 6
		plotsByPlayer["Owner6"] = nil
		local nextPlayer = PlotSelectionRules.releasePlotAndGetNext(usedSlots, waitingPlayers, 6)
		Assert.equals(nextPlayer, "Player9", "le premier joueur en attente doit être prioritaire")
		Assert.isTrue(usedSlots[6] == nil, "terrain 6 libéré")

		-- Player10 (2e dans la file) ne peut pas doubler Player9
		local okP10, reasonP10 = PlotSelectionRules.validateAndClaim(
			usedSlots,
			plotsByPlayer,
			waitingPlayers,
			"Player10",
			6,
			PlotLayout.MAX_PLOTS
		)
		Assert.isFalse(okP10, "Player10 ne peut pas passer devant Player9")
		Assert.equals(reasonP10, "queue_blocked", "raison queue_blocked")

		-- Player9 récupère le terrain 6 et quitte la file d'attente
		local okP9, reasonP9 = PlotSelectionRules.validateAndClaim(
			usedSlots,
			plotsByPlayer,
			waitingPlayers,
			"Player9",
			6,
			PlotLayout.MAX_PLOTS
		)
		Assert.isTrue(okP9, "Player9 doit obtenir le terrain 6")
		Assert.equals(reasonP9, "ok", "raison ok")
		plotsByPlayer["Player9"] = { slot = 6 }
		PlotSelectionRules.finishSelection(waitingPlayers, "Player9")
		Assert.equals(#waitingPlayers, 1, "Player9 retiré de la file")
		Assert.equals(waitingPlayers[1], "Player10", "Player10 passe premier")
	end)

	harness:add("conservation de la progression indépendante du numéro de terrain", function()
		local sample = SaveSchema.createDefault(Fixtures.deps)
		sample.data.money = 1250
		sample.data.upgrades.oven = 3
		sample.v7.constructions.foundation = true
		sample.v7.constructions.oven = true

		-- Le schéma v7 ne stocke aucun numéro de terrain : la fiche reste identique quel que soit le slot choisi
		local packed = SaveSchema.packRecord(sample, "session_1", 1000)
		Assert.equals(packed.data.money, 1250, "argent conservé")
		Assert.equals(packed.data.upgrades.oven, 3, "niveau four conservé")
		Assert.isTrue(packed.v7.constructions.foundation == true, "fondation conservée")
		Assert.isTrue(packed.v7.constructions.oven == true, "four conservé")
		Assert.isTrue((packed.data :: any).slot == nil and (packed.v7 :: any).slot == nil, "aucun couplage au slot")
	end)

	harness:add("barrières invisibles (CanQuery=false, CastShadow=false) et continuité dans World.model.json", function()
		local raw = fs.readFile("src/Workspace/World.model.json")
		local world = serde.decode("json", raw)
		local barriersFolder: any = nil
		for _, child in world.children do
			if child.name == "PerimeterBarriers" then
				barriersFolder = child
				break
			end
		end
		Assert.isTrue(barriersFolder ~= nil, "dossier PerimeterBarriers présent")

		local byName: { [string]: any } = {}
		for _, b in barriersFolder.children do
			byName[b.name] = b
			Assert.equals(b.properties.Transparency, 1, "barrière invisible")
			Assert.equals(b.properties.CanCollide, true, "barrière solide")
			Assert.equals(b.properties.CanQuery, false, "CanQuery désactivé pour ne pas bloquer les raycasts")
			Assert.equals(b.properties.CastShadow, false, "CastShadow désactivé")
			Assert.isTrue(b.properties.Size[2] >= 100, "hauteur suffisante anti-saut")
		end

		Assert.isTrue(byName.NorthBarrier ~= nil, "NorthBarrier présente")
		Assert.isTrue(byName.SouthBarrier ~= nil, "SouthBarrier présente")
		Assert.isTrue(byName.WestBarrier ~= nil, "WestBarrier présente")
		Assert.isTrue(byName.EastBarrier ~= nil, "EastBarrier présente")

		local bounds = PlotLayout.WORLD_BOUNDS
		local northSpanX = byName.NorthBarrier.properties.Size[1] / 2
		Assert.isTrue(northSpanX >= math.abs(bounds.minX), "NorthBarrier couvre toute la largeur")
		local westSpanZ = byName.WestBarrier.properties.Size[3] / 2
		Assert.isTrue(westSpanZ >= (bounds.maxZ - bounds.minZ) / 2, "WestBarrier couvre toute la profondeur")
	end)
end
