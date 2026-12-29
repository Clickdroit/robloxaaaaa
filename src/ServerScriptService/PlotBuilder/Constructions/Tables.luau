--!strict
--[[
	PlotBuilder.Constructions.Tables (module serveur)
	Constructeur des tables et chaises de la salle, enregistré sous l'identifiant "tables"
	dans ConstructionBuilder par PlotBuilder. Deux tables bistrot posées sur la dalle ; leurs
	repères clients (Table1, Table2) sont ajoutés dans le dossier « TableSpots ». Le module ne
	décide de rien : l'achat et le prix sont gérés par ConstructionSlotService.
]]

local TableSet = require(script.Parent.Parent:WaitForChild("TableSet"))
local ConstructionBuilder = require(script.Parent.Parent.Parent:WaitForChild("ConstructionBuilder"))

local Tables = {}

Tables.MODEL_NAME = "Tables"

local POSITIONS = {
	{ x = -7.5, z = -0.5 },
	{ x = -3.0, z = -6.5 },
}

function Tables.build(context: ConstructionBuilder.BuildContext): ConstructionBuilder.BuildResult
	local plot = context.plot :: Model
	local center = context.center :: Vector3
	local model = Instance.new("Model")
	model.Name = Tables.MODEL_NAME

	-- Les tables sont enfants du modèle « Tables » : elles font partie de l'hologramme et
	-- de l'animation progressive de la construction.
	for index, pos in POSITIONS do
		TableSet.buildTable(plot, center, pos.x, pos.z, index, TableSet.SLAB_FLOOR_Y, false, model)
	end

	model.Parent = plot
	return { instance = model }
end

return Tables
