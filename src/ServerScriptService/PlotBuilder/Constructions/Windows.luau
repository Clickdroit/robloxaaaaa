--!strict
--[[
	PlotBuilder.Constructions.Windows (module serveur)
	Constructeur des fenêtres de la salle, enregistré sous l'identifiant "windows" dans
	ConstructionBuilder par PlotBuilder. Cadres en bois et vitres claires posés sur les murs
	latéraux et le mur du fond (décoratifs : aucune collision). Le module ne décide de rien :
	l'achat et le prix sont gérés par ConstructionSlotService.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))
local ConstructionBuilder = require(script.Parent.Parent.Parent:WaitForChild("ConstructionBuilder"))

local Windows = {}

Windows.MODEL_NAME = "Windows"

local SLAB_TOP = Common.PLOT_TOP + 0.3
local COLOR_FRAME = Common.COLOR_WOOD_DARK
local COLOR_GLASS = Color3.fromRGB(188, 222, 236)
local WINDOW_Y = SLAB_TOP + 3.7

function Windows.build(context: ConstructionBuilder.BuildContext): ConstructionBuilder.BuildResult
	local plot = context.plot :: Model
	local center = context.center :: Vector3
	local model = Instance.new("Model")
	model.Name = Windows.MODEL_NAME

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

	-- 1. Murs latéraux (x = ±12) : deux fenêtres par côté, cadres légèrement en relief.
	for _, side in { -1, 1 } do
		local label = if side < 0 then "West" else "East"
		local frameX = side * 12.04
		local glassX = side * 12.02
		for _, spec in { { suffix = "A", z = -8.5 }, { suffix = "B", z = -2.5 } } do
			decor(
				"Frame" .. label .. spec.suffix,
				Vector3.new(0.16, 2.8, 2.5),
				frameX,
				WINDOW_Y,
				spec.z,
				COLOR_FRAME,
				Enum.Material.Wood,
				0
			)
			decor(
				"Glass" .. label .. spec.suffix,
				Vector3.new(0.06, 2.3, 2.0),
				glassX,
				WINDOW_Y,
				spec.z,
				COLOR_GLASS,
				Enum.Material.Glass,
				0.45
			)
			decor(
				"Sill" .. label .. spec.suffix,
				Vector3.new(0.34, 0.16, 2.8),
				frameX,
				WINDOW_Y - 1.45,
				spec.z,
				Common.COLOR_STONE_TRIM,
				Enum.Material.Marble
			)
		end
	end

	-- 2. Mur du fond (z = -14) : deux fenêtres au-dessus du plan de travail.
	local backZ = -14.05
	for _, spec in { { suffix = "A", x = -4.0 }, { suffix = "B", x = 4.0 } } do
		decor(
			"FrameNorth" .. spec.suffix,
			Vector3.new(2.5, 2.8, 0.16),
			spec.x,
			WINDOW_Y,
			backZ,
			COLOR_FRAME,
			Enum.Material.Wood,
			0
		)
		decor(
			"GlassNorth" .. spec.suffix,
			Vector3.new(2.0, 2.3, 0.06),
			spec.x,
			WINDOW_Y,
			backZ + 0.02,
			COLOR_GLASS,
			Enum.Material.Glass,
			0.45
		)
		decor(
			"SillNorth" .. spec.suffix,
			Vector3.new(2.8, 0.16, 0.34),
			spec.x,
			WINDOW_Y - 1.45,
			backZ,
			Common.COLOR_STONE_TRIM,
			Enum.Material.Marble
		)
	end

	model.Parent = plot
	return { instance = model }
end

return Windows
