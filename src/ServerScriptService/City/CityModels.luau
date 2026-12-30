--!strict
--[[
	City.CityModels (module serveur)
	Fabrique les modèles réutilisables de la ville vivante :
	- véhicules décoratifs (berline : châssis, cabine vitrée, toit, roues, phares,
	  feux arrière, pare-chocs), origine au sol, avant vers -Z ;
	- piétons R6 fins (torse, tête, cheveux, bras, jambes, accessoires variés :
	  casquette, sac à dos), origine aux pieds, avant vers -Z.
	Toutes les pièces sont ancrées, sans collision ni requête physique : le
	déplacement est purement visuel (calcul déterministe côté client), ce qui
	n'impose aucune réplication de CFrame et n'influence pas la physique du jeu.
]]

local CityModels = {}

local function makePart(parent: Instance, props: { [string]: any }): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Material = Enum.Material.SmoothPlastic
	for key, value in props do
		(part :: any)[key] = value
	end
	part.Parent = parent
	return part
end

CityModels.makePart = makePart

local COLOR_DARK = Color3.fromRGB(38, 40, 46)
local COLOR_TIRE = Color3.fromRGB(24, 24, 27)
local COLOR_HEADLIGHT = Color3.fromRGB(255, 240, 196)
local COLOR_TAILLIGHT = Color3.fromRGB(214, 44, 36)
local COLOR_GLASS = Color3.fromRGB(54, 74, 96)

local SHIRTS = {
	Color3.fromRGB(186, 74, 62),
	Color3.fromRGB(72, 122, 176),
	Color3.fromRGB(88, 148, 104),
	Color3.fromRGB(210, 154, 74),
	Color3.fromRGB(140, 96, 162),
	Color3.fromRGB(214, 206, 190),
	Color3.fromRGB(62, 96, 112),
}
local PANTS = {
	Color3.fromRGB(58, 70, 96),
	Color3.fromRGB(72, 66, 60),
	Color3.fromRGB(46, 48, 54),
	Color3.fromRGB(92, 84, 72),
}
local SKINS = {
	Color3.fromRGB(240, 200, 170),
	Color3.fromRGB(214, 168, 132),
	Color3.fromRGB(168, 118, 86),
	Color3.fromRGB(118, 82, 60),
}
local HAIRS = {
	Color3.fromRGB(58, 40, 28),
	Color3.fromRGB(98, 68, 42),
	Color3.fromRGB(28, 26, 26),
	Color3.fromRGB(150, 116, 74),
	Color3.fromRGB(188, 180, 168),
}
local ACCENTS = {
	Color3.fromRGB(196, 60, 52),
	Color3.fromRGB(56, 112, 168),
	Color3.fromRGB(230, 190, 64),
	Color3.fromRGB(64, 140, 96),
}

-- Construit une berline décorative. `color` = { r, g, b } (0..1).
function CityModels.buildVehicle(vehicleId: string, color: { r: number, g: number, b: number }, seed: number): Model
	local model = Instance.new("Model")
	model.Name = "Vehicle_" .. vehicleId

	local body = Color3.new(color.r, color.g, color.b)
	local root = makePart(model, {
		Name = "Root",
		Size = Vector3.new(1, 1, 1),
		CFrame = CFrame.new(0, 0, 0),
		Transparency = 1,
	})

	-- Châssis et bas de caisse (avant vers -Z).
	makePart(model, {
		Name = "Chassis",
		Size = Vector3.new(1.9, 0.82, 4.4),
		CFrame = CFrame.new(0, 0.88, 0),
		Color = body,
		CastShadow = true,
	})
	makePart(model, {
		Name = "Skirt",
		Size = Vector3.new(1.94, 0.26, 4.46),
		CFrame = CFrame.new(0, 0.52, 0),
		Color = COLOR_DARK,
	})
	-- Habitacle vitré et toit peint.
	makePart(model, {
		Name = "Cabin",
		Size = Vector3.new(1.68, 0.7, 2.15),
		CFrame = CFrame.new(0, 1.62, 0.2),
		Color = COLOR_GLASS,
		Material = Enum.Material.Glass,
		Transparency = 0.12,
		CastShadow = true,
	})
	makePart(model, {
		Name = "Roof",
		Size = Vector3.new(1.72, 0.16, 1.5),
		CFrame = CFrame.new(0, 2.03, 0.22),
		Color = body,
	})

	-- Roues (cylindres d'axe X).
	local wheelPositions = {
		{ -0.92, -1.36 },
		{ 0.92, -1.36 },
		{ -0.92, 1.36 },
		{ 0.92, 1.36 },
	}
	for index, pos in wheelPositions do
		makePart(model, {
			Name = "Wheel" .. index,
			Size = Vector3.new(0.34, 0.82, 0.82),
			Shape = Enum.PartType.Cylinder,
			CFrame = CFrame.new(pos[1], 0.41, pos[2]),
			Color = COLOR_TIRE,
			Material = Enum.Material.Rubber,
		})
		makePart(model, {
			Name = "Hub" .. index,
			Size = Vector3.new(0.36, 0.34, 0.34),
			Shape = Enum.PartType.Cylinder,
			CFrame = CFrame.new(pos[1], 0.41, pos[2]),
			Color = Color3.fromRGB(172, 176, 182),
			Material = Enum.Material.Metal,
		})
	end

	-- Phares, feux arrière, pare-chocs, calandre.
	for _, x in { -0.6, 0.6 } do
		makePart(model, {
			Name = "Headlight",
			Size = Vector3.new(0.36, 0.2, 0.1),
			CFrame = CFrame.new(x, 0.98, -2.17),
			Color = COLOR_HEADLIGHT,
			Material = Enum.Material.Neon,
		})
		makePart(model, {
			Name = "Taillight",
			Size = Vector3.new(0.4, 0.18, 0.1),
			CFrame = CFrame.new(x, 0.98, 2.17),
			Color = COLOR_TAILLIGHT,
			Material = Enum.Material.Neon,
		})
	end
	makePart(model, {
		Name = "FrontBumper",
		Size = Vector3.new(1.96, 0.22, 0.18),
		CFrame = CFrame.new(0, 0.5, -2.24),
		Color = COLOR_DARK,
	})
	makePart(model, {
		Name = "RearBumper",
		Size = Vector3.new(1.96, 0.22, 0.18),
		CFrame = CFrame.new(0, 0.5, 2.24),
		Color = COLOR_DARK,
	})
	makePart(model, {
		Name = "Grille",
		Size = Vector3.new(0.9, 0.22, 0.08),
		CFrame = CFrame.new(0, 0.9, -2.21),
		Color = COLOR_DARK,
		Material = Enum.Material.Metal,
	})
	-- Petit détail de variante : galerie de toit sur un véhicule sur quatre.
	if seed % 4 == 0 then
		makePart(model, {
			Name = "RoofRack",
			Size = Vector3.new(1.4, 0.08, 1.3),
			CFrame = CFrame.new(0, 2.16, 0.22),
			Color = COLOR_DARK,
			Material = Enum.Material.Metal,
		})
	end

	model.PrimaryPart = root
	model:SetAttribute("Seed", seed)
	return model
end

-- Construit un piéton R6 fin (origine aux pieds, avant vers -Z).
function CityModels.buildPedestrian(pedestrianId: string, seed: number): Model
	local model = Instance.new("Model")
	model.Name = "Pedestrian_" .. pedestrianId

	local shirt = SHIRTS[((seed - 1) % #SHIRTS) + 1]
	local pants = PANTS[((seed * 3 - 1) % #PANTS) + 1]
	local skin = SKINS[((seed * 5 - 1) % #SKINS) + 1]
	local hair = HAIRS[((seed * 7 - 1) % #HAIRS) + 1]
	local accent = ACCENTS[((seed * 11 - 1) % #ACCENTS) + 1]

	local root = makePart(model, {
		Name = "Root",
		Size = Vector3.new(1, 1, 1),
		CFrame = CFrame.new(0, 0, 0),
		Transparency = 1,
	})
	-- Torse, tête, cheveux.
	makePart(model, {
		Name = "Torso",
		Size = Vector3.new(1.2, 2.0, 0.8),
		CFrame = CFrame.new(0, 3.0, 0),
		Color = shirt,
	})
	makePart(model, {
		Name = "Head",
		Size = Vector3.new(1.08, 1.08, 1.08),
		CFrame = CFrame.new(0, 4.56, 0),
		Color = skin,
	})
	makePart(model, {
		Name = "Hair",
		Size = Vector3.new(1.14, 0.3, 1.14),
		CFrame = CFrame.new(0, 5.12, 0.03),
		Color = hair,
	})
	-- Bras et jambes (positions animées côté client).
	makePart(model, {
		Name = "LeftArm",
		Size = Vector3.new(0.42, 1.92, 0.58),
		CFrame = CFrame.new(-0.81, 3.0, 0),
		Color = shirt,
	})
	makePart(model, {
		Name = "RightArm",
		Size = Vector3.new(0.42, 1.92, 0.58),
		CFrame = CFrame.new(0.81, 3.0, 0),
		Color = shirt,
	})
	makePart(model, {
		Name = "LeftLeg",
		Size = Vector3.new(0.55, 2.0, 0.62),
		CFrame = CFrame.new(-0.31, 1.0, 0),
		Color = pants,
	})
	makePart(model, {
		Name = "RightLeg",
		Size = Vector3.new(0.55, 2.0, 0.62),
		CFrame = CFrame.new(0.31, 1.0, 0),
		Color = pants,
	})
	-- Chaussures.
	makePart(model, {
		Name = "LeftShoe",
		Size = Vector3.new(0.58, 0.22, 0.82),
		CFrame = CFrame.new(-0.31, 0.11, -0.08),
		Color = COLOR_DARK,
	})
	makePart(model, {
		Name = "RightShoe",
		Size = Vector3.new(0.58, 0.22, 0.82),
		CFrame = CFrame.new(0.31, 0.11, -0.08),
		Color = COLOR_DARK,
	})
	-- Accessoires variés selon la graine.
	if seed % 4 == 0 then
		makePart(model, {
			Name = "Cap",
			Size = Vector3.new(1.16, 0.2, 1.16),
			CFrame = CFrame.new(0, 5.22, 0.02),
			Color = accent,
		})
		makePart(model, {
			Name = "CapVisor",
			Size = Vector3.new(0.96, 0.1, 0.52),
			CFrame = CFrame.new(0, 5.16, -0.72),
			Color = accent,
		})
	elseif seed % 4 == 1 then
		-- Écharpe.
		makePart(model, {
			Name = "Scarf",
			Size = Vector3.new(1.26, 0.22, 0.86),
			CFrame = CFrame.new(0, 4.02, 0),
			Color = accent,
		})
	end
	if seed % 3 == 0 then
		makePart(model, {
			Name = "Backpack",
			Size = Vector3.new(0.82, 0.95, 0.32),
			CFrame = CFrame.new(0, 3.15, 0.56),
			Color = accent,
		})
	end

	model.PrimaryPart = root
	model:SetAttribute("Seed", seed)
	return model
end

return CityModels
