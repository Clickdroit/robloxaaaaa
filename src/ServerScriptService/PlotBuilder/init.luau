--!strict
--[[
	PlotBuilder (module serveur)
	Construit l'architecture complète d'une parcelle pizzeria italienne :
	- terrasse dallée, cuisine couverte avec façade toscane et toit en tuiles
	- pergolas latérales en bois avec vignes et guirlandes suspendues
	- grand four à pizza napolitain (4 paliers visuels pour l'étape 4)
	- comptoir de préparation en marbre, espace repas bistrot et arche d'entrée
	Le code est réparti en modules :
	- Common : palette, mesures et fonctions de construction communes
	- Decor : sol, façade arrière, murs, pergolas, entrée et comptoir
	- Terrace : tables et chaises bistrot
	- Oven : four, présentoir, enseigne et paliers visuels
	Il ne décide de rien : l'argent et les achats sont gérés par TycoonServer.
]]

local Common = require(script:WaitForChild("Common"))
local Decor = require(script:WaitForChild("Decor"))
local Oven = require(script:WaitForChild("Oven"))
local Terrace = require(script:WaitForChild("Terrace"))

local PLOT_TOP = Common.PLOT_TOP
local SPAWN_Z = Common.SPAWN_Z

local PlotBuilder = {}

export type PlotVisuals = Common.PlotVisuals
export type Upgrades = Common.Upgrades

PlotBuilder.makeSignText = Oven.makeSignText
PlotBuilder.setPizzaVisible = Oven.setPizzaVisible
PlotBuilder.updateOvenLook = Oven.updateOvenLook

-- Construit la parcelle complète autour de "center", avec les niveaux du joueur.
function PlotBuilder.buildPlot(
	ownerName: string,
	plotName: string,
	center: Vector3,
	upgrades: Upgrades
): (Model, PlotVisuals)
	local plot = Instance.new("Model")
	plot.Name = plotName

	-- 1. Sol principal, pavage cuisine, terrasse bois et allée centrale (sans Z-fighting).
	Decor.buildGround(plot, center)

	-- 2. Bâtiment arrière, murs latéraux/bas, pergolas et entrée italienne.
	Decor.buildBackFacade(plot, center)
	Decor.buildSideAndFrontWalls(plot, center)
	Decor.buildPergolas(plot, center)
	Decor.buildEntranceGate(plot, center)

	-- 3. Comptoir de service (droite) et terrasse bistrot (gauche).
	Decor.buildCounter(plot, center)
	Terrace.buildDiningTerrace(plot, center)

	-- 4. Le four à pizza napolitain (au centre de la cour cuisine).
	local visuals = Oven.createOven(plot, center, ownerName, upgrades)

	return plot, visuals
end

-- Position où le joueur apparaît sur sa parcelle (devant le four).
function PlotBuilder.getSpawnPosition(center: Vector3): Vector3
	return center + Vector3.new(0, PLOT_TOP + 4, SPAWN_Z)
end

return PlotBuilder
