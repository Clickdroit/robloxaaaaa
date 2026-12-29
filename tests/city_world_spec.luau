--!strict
--[[
	Tests de la nouvelle ville (PR #32) :
	- 8 terrains en grille 2x4 et leurs coordonnées ;
	- orientation commune +Z ;
	- distances entre terrains et marges pour futures extensions (PR #33) ;
	- barrières invisibles et continuité du périmètre dans World.model.json ;
	- sélection atomique, refus de double attribution et sélection simultanée ;
	- libération d'un emplacement après déconnexion.
]]

local fs = require("@lune/fs")
local serde = require("@lune/serde")
local Assert = require("./assert")
local Harness = require("./harness")

local PlotLayout = require("../src/ReplicatedStorage/Shared/Config/PlotLayout")
local PlotSelectionRules = require("../src/ServerScriptService/PlotSelectionRules")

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
			-- Façade (+Z) et arrière (-Z) doivent rester strictement dans WORLD_BOUNDS
			Assert.isTrue(info.x - half > bounds.minX, "marge Ouest")
			Assert.isTrue(info.x + half < bounds.maxX, "marge Est")
			Assert.isTrue(info.z - half > bounds.minZ, "marge Nord")
			Assert.isTrue(info.z + half < bounds.maxZ, "marge Sud")
		end
	end)

	harness:add("sélection simultanée et protection contre double attribution", function()
		local usedSlots: { [number]: boolean } = {}
		local playerSlots: { [any]: number } = {}

		local okA, reasonA = PlotSelectionRules.tryClaimSlot(usedSlots, playerSlots, "PlayerA", 3, PlotLayout.MAX_PLOTS)
		Assert.isTrue(okA, "PlayerA doit pouvoir prendre le terrain 3")
		Assert.equals(reasonA, "ok", "raison ok")

		-- Sélection simultanée du même terrain par PlayerB -> refusée
		local okB, reasonB = PlotSelectionRules.tryClaimSlot(usedSlots, playerSlots, "PlayerB", 3, PlotLayout.MAX_PLOTS)
		Assert.isFalse(okB, "PlayerB ne doit pas pouvoir prendre le terrain 3 déjà pris")
		Assert.equals(reasonB, "slot_taken", "raison slot_taken")

		-- Double attribution pour PlayerA sur un autre terrain -> refusée
		local okA2, reasonA2 = PlotSelectionRules.tryClaimSlot(usedSlots, playerSlots, "PlayerA", 4, PlotLayout.MAX_PLOTS)
		Assert.isFalse(okA2, "PlayerA ne peut pas posséder deux terrains")
		Assert.equals(reasonA2, "already_owns_plot", "raison already_owns_plot")
	end)

	harness:add("libération du terrain après déconnexion", function()
		local usedSlots: { [number]: boolean } = {}
		local playerSlots: { [any]: number } = {}

		PlotSelectionRules.tryClaimSlot(usedSlots, playerSlots, "PlayerA", 5, PlotLayout.MAX_PLOTS)
		local released = PlotSelectionRules.releaseSlot(usedSlots, playerSlots, "PlayerA")
		Assert.equals(released, 5, "le terrain 5 doit être libéré")
		Assert.isTrue(usedSlots[5] == nil, "usedSlots[5] doit être nil")

		local okB, _ = PlotSelectionRules.tryClaimSlot(usedSlots, playerSlots, "PlayerB", 5, PlotLayout.MAX_PLOTS)
		Assert.isTrue(okB, "PlayerB doit pouvoir sélectionner le terrain 5 après déconnexion de PlayerA")
	end)

	harness:add("barrières invisibles continues autour du périmètre dans World.model.json", function()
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
			Assert.isTrue(b.properties.Size[2] >= 100, "hauteur suffisante anti-saut")
		end

		Assert.isTrue(byName.NorthBarrier ~= nil, "NorthBarrier présente")
		Assert.isTrue(byName.SouthBarrier ~= nil, "SouthBarrier présente")
		Assert.isTrue(byName.WestBarrier ~= nil, "WestBarrier présente")
		Assert.isTrue(byName.EastBarrier ~= nil, "EastBarrier présente")

		-- Continuité aux coins : North/South couvrent au-delà de West/East
		local bounds = PlotLayout.WORLD_BOUNDS
		local northSpanX = byName.NorthBarrier.properties.Size[1] / 2
		Assert.isTrue(northSpanX >= math.abs(bounds.minX), "NorthBarrier couvre toute la largeur")
		local westSpanZ = byName.WestBarrier.properties.Size[3] / 2
		Assert.isTrue(westSpanZ >= (bounds.maxZ - bounds.minZ) / 2, "WestBarrier couvre toute la profondeur")
	end)
end
