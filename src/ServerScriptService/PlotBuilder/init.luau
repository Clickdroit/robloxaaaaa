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
	- Foundation : dalle de la pizzeria (constructeur enregistré dans ConstructionBuilder)
	- Constructions : murs, four, comptoir et présentoir du chantier (constructeurs enregistrés
	  dans ConstructionBuilder)
	- StartupSite : terrain vide et chantier des nouveaux joueurs (refonte tycoon)
	Deux sortes de parcelles : le restaurant complet (buildPlot, anciens joueurs) et le
	terrain vide du chantier (buildStartupPlot, nouveaux joueurs).
	Il ne décide de rien : l'argent et les achats sont gérés par TycoonServer.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local Common = require(script:WaitForChild("Common"))
local Decor = require(script:WaitForChild("Decor"))
local Oven = require(script:WaitForChild("Oven"))
local Terrace = require(script:WaitForChild("Terrace"))
local CustomerSpots = require(script:WaitForChild("CustomerSpots"))
local Foundation = require(script:WaitForChild("Foundation"))
local StartupSite = require(script:WaitForChild("StartupSite"))
local ConstructionsFolder = script:WaitForChild("Constructions")
local ConstructionWalls = require(ConstructionsFolder:WaitForChild("Walls"))
local ConstructionOven = require(ConstructionsFolder:WaitForChild("Oven"))
local ConstructionCounter = require(ConstructionsFolder:WaitForChild("Counter"))
local ConstructionDisplay = require(ConstructionsFolder:WaitForChild("Display"))
local ConstructionBuilder = require(script.Parent:WaitForChild("ConstructionBuilder"))

local PLOT_TOP = Common.PLOT_TOP
local SPAWN_Z = Common.SPAWN_Z

local PlotBuilder = {}

-- Registre des constructeurs d'éléments : configuré avec les identifiants du catalogue.
-- Les modules de construction des étapes suivantes s'y enregistrent via ConstructionBuilder.register.
ConstructionBuilder.configure(Config.Constructions.ids)
ConstructionBuilder.register("foundation", Foundation.build)
ConstructionBuilder.register("walls", ConstructionWalls.build)
ConstructionBuilder.register("oven", ConstructionOven.build)
ConstructionBuilder.register("counter", ConstructionCounter.build)
ConstructionBuilder.register("display", ConstructionDisplay.build)

export type PlotVisuals = Common.PlotVisuals
export type Upgrades = Common.Upgrades

PlotBuilder.makeSignText = Oven.makeSignText
PlotBuilder.setPizzaVisible = Oven.setPizzaVisible
PlotBuilder.setPizzaOrder = Oven.setPizzaOrder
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

	-- 3. Comptoir de service (droite) et terrasse bistrot (gauche) : 2 tables au niveau 1,
	--    puis une table de plus par niveau de l'amélioration « Terrasse ».
	Decor.buildCounter(plot, center)
	local terraceLevel = if upgrades.terrace then upgrades.terrace else 1
	Terrace.buildDiningTerrace(plot, center, Config.getTerraceTables(terraceLevel))

	-- 4. Le four à pizza napolitain (au centre de la cour cuisine).
	local visuals = Oven.createOven(plot, center, ownerName, upgrades)

	-- 5. Repères d'accueil des clients (entrée, comptoir, tables de la terrasse).
	CustomerSpots.build(plot, center)

	return plot, visuals
end

-- Construit le terrain vide d'un nouveau joueur (chantier de lancement) : sol nu et décor
-- de chantier. Les repères des contrats sont posés ensuite par StartupSite (StartupService).
function PlotBuilder.buildStartupPlot(_ownerName: string, plotName: string, center: Vector3): Model
	local plot = Instance.new("Model")
	plot.Name = plotName
	StartupSite.prepareGround(plot, center)
	return plot
end

-- Ajoute une table de terrasse (amélioration « Terrasse ») et son repère client.
-- Renvoie true si la table a bien été ajoutée (false si elle existe déjà ou index inconnu).
function PlotBuilder.addDiningTable(plot: Model, center: Vector3, index: number): boolean
	local tableModel = Terrace.buildDiningTable(plot, center, index)
	if not tableModel then
		return false
	end
	CustomerSpots.addTableSpot(plot, tableModel, index)
	return true
end

-- Position où le joueur apparaît sur sa parcelle (devant le four).
function PlotBuilder.getSpawnPosition(center: Vector3): Vector3
	return center + Vector3.new(0, PLOT_TOP + 4, SPAWN_Z)
end

return PlotBuilder
