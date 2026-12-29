--!strict
--[[
	PlotBuilder.Constructions.Door (module serveur)
	Constructeur de la porte d'entrée, enregistré sous l'identifiant "door" dans
	ConstructionBuilder par PlotBuilder. Double battant vitré dans l'ouverture du mur avant
	(décoratif, sans collision : les clients et le joueur passent librement). Le module ne
	décide de rien : l'achat et le prix sont gérés par ConstructionSlotService.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))
local ConstructionBuilder = require(script.Parent.Parent.Parent:WaitForChild("ConstructionBuilder"))

local Door = {}

Door.MODEL_NAME = "Door"

local SLAB_TOP = Common.PLOT_TOP + 0.3
local FRONT_Z = 2.75
local COLOR_FRAME = Common.COLOR_WOOD_DARK
local COLOR_GLASS = Color3.fromRGB(196, 228, 238)
local COLOR_HANDLE = Common.COLOR_TRIM_GOLD

function Door.build(context: ConstructionBuilder.BuildContext): ConstructionBuilder.BuildResult
	local plot = context.plot :: Model
	local center = context.center :: Vector3
	local model = Instance.new("Model")
	model.Name = Door.MODEL_NAME

	local function at(x: number, y: number, z: number): Vector3
		return center + Vector3.new(x, y, z)
	end
	local function decor(
		name: string,
		size: Vector3,
		x: number,
		y: number,
		z: number,
		color: Color3,
		material: Enum.Material,
		transparency: number?
	): Part
		local part = Common.createPart(model, name, size, at(x, y, z), color, material)
		if transparency then
			part.Transparency = transparency
		end
		return part
	end

	local doorZ = FRONT_Z + 0.12

	-- 1. Cadre de la porte (montants et linteau) dans l'ouverture du mur avant.
	decor("FrameWest", Vector3.new(0.32, 5.5, 0.4), -2.7, SLAB_TOP + 2.75, doorZ, COLOR_FRAME, Enum.Material.Wood)
	decor("FrameEast", Vector3.new(0.32, 5.5, 0.4), 2.7, SLAB_TOP + 2.75, doorZ, COLOR_FRAME, Enum.Material.Wood)
	decor("FrameTop", Vector3.new(5.72, 0.34, 0.44), 0, SLAB_TOP + 5.62, doorZ, COLOR_FRAME, Enum.Material.Wood)

	-- 2. Double battant vitré (verre teinté + poignées dorées), légèrement entrouvert.
	for _, side in { -1, 1 } do
		local label = if side < 0 then "West" else "East"
		decor(
			"Glass" .. label,
			Vector3.new(2.3, 4.8, 0.1),
			side * 1.28,
			SLAB_TOP + 2.6,
			doorZ + 0.05,
			COLOR_GLASS,
			Enum.Material.Glass,
			0.45
		)
		decor(
			"Handle" .. label,
			Vector3.new(0.14, 0.7, 0.2),
			side * 0.28,
			SLAB_TOP + 2.6,
			doorZ + 0.16,
			COLOR_HANDLE,
			Enum.Material.Metal
		)
	end

	-- 3. Tapis de bienvenue devant l'entrée (décoratif).
	decor(
		"WelcomeMat",
		Vector3.new(4.4, 0.05, 1.5),
		0,
		SLAB_TOP + 0.03,
		FRONT_Z + 1.9,
		Common.COLOR_ITALY_RED,
		Enum.Material.Fabric
	)

	model.Parent = plot
	return { instance = model }
end

return Door
