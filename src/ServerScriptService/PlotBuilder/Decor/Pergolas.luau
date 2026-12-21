--!strict
--[[
	PlotBuilder.Decor.Pergolas (module serveur)
	Construit les deux pergolas latérales en bois avec poutres, chevrons, vignes et guirlandes lumineuses.
	Ne décide de rien : aucun gameplay ici.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))

local Pergolas = {}

local COLOR_WOOD_DARK = Common.COLOR_WOOD_DARK
local COLOR_WOOD_MED = Common.COLOR_WOOD_MED
local COLOR_IRON = Common.COLOR_IRON
local COLOR_WARM_LAMP = Common.COLOR_WARM_LAMP
local COLOR_FOLIAGE_A = Common.COLOR_FOLIAGE_A
local COLOR_FOLIAGE_B = Common.COLOR_FOLIAGE_B
local PLOT_TOP = Common.PLOT_TOP

-- Construit deux pergolas latérales en bois (laissant la travée centrale du four à ciel ouvert).
function Pergolas.buildPergolas(plot: Model, center: Vector3)
	local pergolas = Instance.new("Model")
	pergolas.Name = "Pergolas"

	for _, side in { -1, 1 } do
		local tag = if side < 0 then "W" else "E"
		local outerX = side * 15.0
		local innerX = side * 7.6
		local midX = (outerX + innerX) / 2
		local spanW = math.abs(outerX - innerX)

		-- Poutre longitudinale côté mur.
		Common.createPart(
			pergolas,
			"LedgerBeam" .. tag,
			Vector3.new(0.45, 0.52, 11.4),
			center + Vector3.new(outerX, PLOT_TOP + 6.95, -8.3),
			COLOR_WOOD_DARK,
			Enum.Material.Wood,
			nil,
			false
		)
		-- Chevrons en porte-à-faux au-dessus de la terrasse et du comptoir.
		for i = 0, 4 do
			local rz = -12.8 + i * 2.35
			Common.createPart(
				pergolas,
				"Rafter" .. tag .. (i + 1),
				Vector3.new(spanW, 0.42, 0.36),
				center + Vector3.new(midX, PLOT_TOP + 7.15, rz),
				COLOR_WOOD_DARK,
				Enum.Material.Wood,
				nil,
				false
			)
		end
		-- Lisses supérieures longitudinales.
		for _, frac in { 0.25, 0.65, 0.96 } do
			local lx = outerX + (innerX - outerX) * frac
			Common.createPart(
				pergolas,
				"Purlin" .. tag,
				Vector3.new(0.28, 0.24, 11.2),
				center + Vector3.new(lx, PLOT_TOP + 7.45, -8.1),
				COLOR_WOOD_MED,
				Enum.Material.Wood,
				nil,
				false
			)
		end
		-- Contrefiches inclinées depuis le mur latéral (aucun poteau gênant au sol à droite).
		for _, bz in { -12.2, -3.2 } do
			Common.createPartCF(
				pergolas,
				"Brace" .. tag,
				Vector3.new(0.32, 3.6, 0.32),
				CFrame.new(center + Vector3.new(side * 13.7, PLOT_TOP + 5.75, bz))
					* CFrame.Angles(0, 0, side * math.rad(42)),
				COLOR_WOOD_DARK,
				Enum.Material.Wood,
				nil,
				false
			)
		end
		-- Touffes de vigne grimpante sur la pergola.
		for i, vz in { -11.6, -7.8, -4.2 } do
			local vx = side * (9.2 + (i % 2) * 2.6)
			local col = if i % 2 == 0 then COLOR_FOLIAGE_A else COLOR_FOLIAGE_B
			Common.createPart(
				pergolas,
				"Vine" .. tag .. i,
				Vector3.new(2.2, 0.42, 1.5),
				center + Vector3.new(vx, PLOT_TOP + 7.58, vz),
				col,
				Enum.Material.Grass,
				nil,
				false
			)
		end
		-- Petites ampoules chaudes suspendues sous les lisses.
		for i = 0, 2 do
			local gz = -11.2 + i * 3.1
			local gx = side * 9.8
			Common.createPart(
				pergolas,
				"Cord" .. tag .. i,
				Vector3.new(0.06, 0.45, 0.06),
				center + Vector3.new(gx, PLOT_TOP + 6.72, gz),
				COLOR_IRON,
				Enum.Material.Metal,
				nil,
				false
			)
			local bulb = Common.createPart(
				pergolas,
				"Bulb" .. tag .. i,
				Vector3.new(0.34, 0.34, 0.34),
				center + Vector3.new(gx, PLOT_TOP + 6.45, gz),
				COLOR_WARM_LAMP,
				Enum.Material.Neon,
				Enum.PartType.Ball,
				false
			)
			if i == 1 then
				Common.addPointLight(bulb, "PergolaGlow", Color3.fromRGB(255, 214, 140), 0.55, 11)
			end
		end
	end

	pergolas.Parent = plot
end

return Pergolas
