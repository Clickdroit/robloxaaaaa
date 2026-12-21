--!strict
--[[
	PlotBuilder.Decor (module serveur)
	Assemble les éléments d'architecture de la parcelle pizzeria :
	- Ground : sol, allée centrale et bordures
	- Facade : façade arrière toscane et toit en tuiles
	- Walls : piliers, murs latéraux et murets avant
	- Pergolas : pergolas latérales en bois
	- Entrance : arche d'entrée, auvent et jardinières
	- Counter : comptoir de préparation en marbre
	Chaque élément est construit par un module voisin. Ne décide de rien.
]]

local Ground = require(script:WaitForChild("Ground"))
local Facade = require(script:WaitForChild("Facade"))
local Walls = require(script:WaitForChild("Walls"))
local Pergolas = require(script:WaitForChild("Pergolas"))
local Entrance = require(script:WaitForChild("Entrance"))
local Counter = require(script:WaitForChild("Counter"))

local Decor = {}

Decor.buildGround = Ground.buildGround
Decor.buildBackFacade = Facade.buildBackFacade
Decor.buildSideAndFrontWalls = Walls.buildSideAndFrontWalls
Decor.buildPergolas = Pergolas.buildPergolas
Decor.buildEntranceGate = Entrance.buildEntranceGate
Decor.buildCounter = Counter.buildCounter

return Decor
