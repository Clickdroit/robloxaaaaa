--!strict
--[[
	PlotBuilder.Decor.Pergolas (module serveur)
	Construit les deux pergolas latérales en bois avec poutres, chevrons, vignes et guirlandes lumineuses.
	Tout est décoratif (sans collision ni ombre) ; un seul projecteur par pergola éclaire la zone,
	les guirlandes ne portent pas de lumière ponctuelle redondante.
	Ne décide de rien : aucun gameplay ici.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))

local Pergolas = {}

local COLOR_WOOD_DARK = Common.COLOR_WOOD_DARK
local COLOR_WOOD_MED = Common.COLOR_WOOD_MED
local COLOR_IRON = Common.COLOR_IRON
local COLOR_FOLIAGE_A = Common.COLOR_FOLIAGE_A
local COLOR_FOLIAGE_B = Common.COLOR_FOLIAGE_B
local COLOR_NEON_WARM = Common.COLOR_NEON_WARM
local COLOR_TERRACOTTA = Common.COLOR_TERRACOTTA
local PLOT_TOP = Common.PLOT_TOP

-- Construit deux pergolas latérales en bois (laissant la travée centrale du four à ciel ouvert).
function Pergolas.buildPergolas(plot: Model, center: Vector3)
	local pergolas = Instance.new("Model")
	pergolas.Name = "Pergolas"

	-- Raccourcis locaux : position relative au centre de la parcelle.
	local function part(
		name: string,
		size: Vector3,
		offset: Vector3,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?
	): Part
		return Common.createPart(pergolas, name, size, center + offset, color, material, shape)
	end
	local function partCF(name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material): Part
		return Common.createPartCF(pergolas, name, size, cf, color, material)
	end
	local function cyl(
		name: string,
		diameter: number,
		height: number,
		offset: Vector3,
		color: Color3,
		material: Enum.Material
	): Part
		return Common.createUprightCylinder(pergolas, name, diameter, height, center + offset, color, material)
	end

	for _, side in { -1, 1 } do
		local tag = if side < 0 then "W" else "E"
		local outerX = side * 15.0
		local innerX = side * 7.6
		local midX = (outerX + innerX) / 2
		local spanW = math.abs(outerX - innerX)

		-- Poutre longitudinale côté mur.
		part(
			"LedgerBeam" .. tag,
			Vector3.new(0.45, 0.52, 11.4),
			Vector3.new(outerX, PLOT_TOP + 6.95, -8.3),
			COLOR_WOOD_DARK,
			Enum.Material.Wood
		)
		-- Chevrons en porte-à-faux au-dessus de la terrasse et du comptoir.
		for i = 0, 4 do
			local rz = -12.8 + i * 2.35
			part(
				"Rafter" .. tag .. (i + 1),
				Vector3.new(spanW, 0.42, 0.36),
				Vector3.new(midX, PLOT_TOP + 7.15, rz),
				COLOR_WOOD_DARK,
				Enum.Material.Wood
			)
		end
		-- Lisses supérieures longitudinales.
		for _, frac in { 0.25, 0.65, 0.96 } do
			local lx = outerX + (innerX - outerX) * frac
			part(
				"Purlin" .. tag,
				Vector3.new(0.28, 0.24, 11.2),
				Vector3.new(lx, PLOT_TOP + 7.45, -8.1),
				COLOR_WOOD_MED,
				Enum.Material.Wood
			)
		end
		-- Contrefiches inclinées depuis le mur latéral (aucun poteau gênant au sol à droite).
		for _, bz in { -12.2, -3.2 } do
			partCF(
				"Brace" .. tag,
				Vector3.new(0.32, 3.6, 0.32),
				CFrame.new(center + Vector3.new(side * 13.7, PLOT_TOP + 5.75, bz))
					* CFrame.Angles(0, 0, side * math.rad(42)),
				COLOR_WOOD_DARK,
				Enum.Material.Wood
			)
		end
		-- Touffes de vigne grimpante sur la pergola.
		for i, vz in { -11.6, -7.8, -4.2 } do
			local vx = side * (9.2 + (i % 2) * 2.6)
			local col = if i % 2 == 0 then COLOR_FOLIAGE_A else COLOR_FOLIAGE_B
			part(
				"Vine" .. tag .. i,
				Vector3.new(2.2, 0.42, 1.5),
				Vector3.new(vx, PLOT_TOP + 7.58, vz),
				col,
				Enum.Material.Grass
			)
		end
		-- Guirlandes lumineuses : ampoules néon seules (le projecteur de la pergola éclaire déjà la zone).
		local garlandX = side * 10.4
		local garlandY = PLOT_TOP + 6.9
		Common.createStringLights(
			pergolas,
			"StringLights" .. tag .. "A",
			center + Vector3.new(garlandX, garlandY, -12.6),
			center + Vector3.new(garlandX, garlandY, -8.2),
			5,
			0.45,
			COLOR_NEON_WARM,
			false
		)
		Common.createStringLights(
			pergolas,
			"StringLights" .. tag .. "B",
			center + Vector3.new(garlandX, garlandY, -8.2),
			center + Vector3.new(garlandX, garlandY, -3.8),
			5,
			0.45,
			COLOR_NEON_WARM,
			false
		)

		-- Projecteur doux orienté vers le bas sous le chevron central (portée et angle réduits).
		local lampBar = part(
			"LampBar" .. tag,
			Vector3.new(2.0, 0.14, 0.34),
			Vector3.new(midX, PLOT_TOP + 6.86, -8.1),
			COLOR_WOOD_DARK,
			Enum.Material.Wood
		)
		Common.addSpotLight(lampBar, "PergolaSpot", Color3.fromRGB(255, 214, 146), 0.9, 13, 70)

		-- Jardinières suspendues (pot + feuillage) près des poutres.
		for i, hz in { -10.8, -5.6 } do
			local hx = side * 12.6
			part(
				"HangingChain" .. tag .. i,
				Vector3.new(0.06, 0.42, 0.06),
				Vector3.new(hx, PLOT_TOP + 6.98, hz),
				COLOR_IRON,
				Enum.Material.Metal
			)
			cyl(
				"HangingPot" .. tag .. i,
				0.72,
				0.44,
				Vector3.new(hx, PLOT_TOP + 6.56, hz),
				COLOR_TERRACOTTA,
				Enum.Material.Brick
			)
			part(
				"HangingFoliage" .. tag .. i,
				Vector3.new(0.92, 0.72, 0.92),
				Vector3.new(hx, PLOT_TOP + 6.22, hz),
				COLOR_FOLIAGE_A,
				Enum.Material.Grass,
				Enum.PartType.Ball
			)
		end

		-- Contrefiches décoratives sous la poutre longitudinale.
		for i, cz in { -12.0, -8.3, -4.6 } do
			part(
				"BeamCorbel" .. tag .. i,
				Vector3.new(0.62, 0.36, 0.5),
				Vector3.new(outerX, PLOT_TOP + 6.56, cz),
				COLOR_WOOD_DARK,
				Enum.Material.Wood
			)
		end
	end

	pergolas.Parent = plot
end

return Pergolas
