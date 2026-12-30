--!strict
--[[
	City.BuildingInteriorService (module serveur)
	Rend trois bâtiments décoratifs de la rangée sud accessibles sans téléportation :
	- MERCATO (Res_S3, commerce) : épicerie de quartier ;
	- TOUR HORIZON (Tower_S4, bureaux) : hall d'accueil et ascenseurs ;
	- LES JARDINS (Res_S5, résidence) : hall d'entrée, boîtes aux lettres, escalier.
	Pour chaque bâtiment :
	- la barrière invisible sud est découpée (BuildingRules.getBarrierSegments) pour
	  ouvrir un passage couvert de 12 studs entre le trottoir sud et la porte, avec
	  un linteau invisible au-dessus du passage (anti-saut) ;
	- le bloc massif du rez-de-chaussée est retiré puis remplacé par une façade
	  vitrée, une porte ouverte en verre, un intérieur meublé et éclairé ;
	- les éclairages intérieurs (2 PointLight par bâtiment) suivent le cycle
	  jour/nuit via DayNightService.registerConsumer.
	Aucune interaction complexe : les bâtiments sont uniquement explorables.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local CityRules = Shared:WaitForChild("City")
local BuildingRules = require(CityRules:WaitForChild("BuildingRules"))
local DayNightRules = require(CityRules:WaitForChild("DayNightRules"))
local DayNightService = require(script.Parent:WaitForChild("DayNightService"))
local CityModels = require(script.Parent:WaitForChild("CityModels"))

local CityConfig = Config.City
local BuildingInteriorService = {}

local started = false
local interiorsFolder: Folder? = nil
local lights: { any } = {}

-- Palette partagée des intérieurs.
local COL_CREAM = Color3.fromRGB(238, 230, 214)
local COL_WOOD = Color3.fromRGB(142, 96, 58)
local COL_WOOD_DARK = Color3.fromRGB(92, 62, 40)
local COL_STONE = Color3.fromRGB(206, 202, 194)
local COL_STONE_DARK = Color3.fromRGB(142, 140, 136)
local COL_METAL = Color3.fromRGB(154, 160, 168)
local COL_METAL_DARK = Color3.fromRGB(74, 80, 90)
local COL_GLASS = Color3.fromRGB(150, 190, 214)
local COL_PLANT = Color3.fromRGB(72, 138, 84)
local COL_PLANT_DARK = Color3.fromRGB(52, 106, 66)
local COL_POT = Color3.fromRGB(176, 116, 84)
local COL_WARM_LIGHT = Color3.fromRGB(255, 226, 176)
local COL_NEON = Color3.fromRGB(255, 236, 198)

local function ensureFolder(parent: Instance, name: string): Folder
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

-- Crée une pièce décorative (ancrée, sans collision par défaut).
local function box(
	parent: Instance,
	name: string,
	x: number,
	y: number,
	z: number,
	sx: number,
	sy: number,
	sz: number,
	color: Color3,
	material: Enum.Material?,
	collide: boolean?,
	extra: { [string]: any }?
): Part
	local props: { [string]: any } = {
		Name = name,
		Size = Vector3.new(sx, sy, sz),
		CFrame = CFrame.new(x, y, z),
		Color = color,
		Material = material or Enum.Material.SmoothPlastic,
		CanCollide = collide == true,
	}
	if extra then
		for key, value in extra do
			props[key] = value
		end
	end
	return CityModels.makePart(parent, props)
end

-- Panneau d'enseigne lisible des deux faces (la face visible dépend de l'orientation).
local function addSign(part: BasePart, title: string, subtitle: string, accent: Color3)
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = Instance.new("SurfaceGui")
		gui.Name = "SignGui"
		gui.Face = face
		gui.CanvasSize = Vector2.new(720, 180)
		gui.LightInfluence = 0
		gui.Parent = part

		local bg = Instance.new("Frame")
		bg.Name = "Panel"
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
		bg.BorderSizePixel = 0
		bg.Parent = gui

		local stroke = Instance.new("UIStroke")
		stroke.Color = accent
		stroke.Thickness = 4
		stroke.Parent = bg

		local titleLabel = Instance.new("TextLabel")
		titleLabel.Name = "Title"
		titleLabel.BackgroundTransparency = 1
		titleLabel.Position = UDim2.fromScale(0.04, 0.06)
		titleLabel.Size = UDim2.fromScale(0.92, 0.58)
		titleLabel.Font = Enum.Font.GothamBlack
		titleLabel.Text = title
		titleLabel.TextScaled = true
		titleLabel.TextColor3 = Color3.fromRGB(255, 240, 214)
		titleLabel.Parent = bg

		local subLabel = Instance.new("TextLabel")
		subLabel.Name = "Subtitle"
		subLabel.BackgroundTransparency = 1
		subLabel.Position = UDim2.fromScale(0.04, 0.64)
		subLabel.Size = UDim2.fromScale(0.92, 0.28)
		subLabel.Font = Enum.Font.GothamMedium
		subLabel.Text = subtitle
		subLabel.TextScaled = true
		subLabel.TextColor3 = accent
		subLabel.Parent = bg
	end
end

-- Plante en pot réutilisable (pot + feuillage).
local function addPlant(parent: Instance, x: number, y: number, z: number, scale: number?)
	local s = scale or 1
	box(parent, "PlantPot", x, y + 0.55 * s, z, 1.3 * s, 1.1 * s, 1.3 * s, COL_POT, Enum.Material.Concrete, true)
	box(parent, "PlantFoliage", x, y + 1.9 * s, z, 2.1 * s, 1.9 * s, 2.1 * s, COL_PLANT, Enum.Material.Grass, false)
	box(
		parent,
		"PlantFoliageTop",
		x + 0.2 * s,
		y + 2.9 * s,
		z - 0.15 * s,
		1.3 * s,
		1.1 * s,
		1.3 * s,
		COL_PLANT_DARK,
		Enum.Material.Grass,
		false
	)
end

-- Lampadaire suspendu intérieur + PointLight (2 par bâtiment au maximum).
local function addPendantLight(
	parent: Instance,
	folderLights: { any },
	x: number,
	ceilY: number,
	z: number,
	drop: number,
	range: number,
	baseBrightness: number
)
	box(parent, "LampCord", x, ceilY - drop * 0.5, z, 0.12, drop, 0.12, COL_METAL_DARK, Enum.Material.Metal, false)
	local shade =
		box(parent, "LampShade", x, ceilY - drop - 0.25, z, 1.5, 0.5, 1.5, COL_METAL_DARK, Enum.Material.Metal, false)
	local bulb =
		box(parent, "LampBulb", x, ceilY - drop - 0.58, z, 0.9, 0.22, 0.9, COL_WARM_LIGHT, Enum.Material.Neon, false)
	local light = Instance.new("PointLight")
	light.Name = "InteriorLight"
	light.Color = COL_WARM_LIGHT
	light.Brightness = baseBrightness
	light.Range = range
	light.Shadows = false
	light.Enabled = true
	light.Parent = bulb
	table.insert(folderLights, { light = light, fixture = shade, baseBrightness = baseBrightness, baseRange = range })
end

------------------------------------------------------------------------------
-- Coque commune : sol, murs, façade vitrée, porte ouverte, enseigne, passage
------------------------------------------------------------------------------

type Shell = {
	building: any,
	folder: Folder,
	style: any,
	floorY: number,
	ceilY: number,
	xInMin: number,
	xInMax: number,
	zInMin: number,
	zInMax: number,
	cx: number,
	zF: number,
	zB: number,
	depth: number,
	width: number,
	height: number,
}

local function buildShell(building: any, ruleConfig: any, style: any): Shell
	local folder = Instance.new("Folder")
	folder.Name = "Interior_" .. building.id
	folder.Parent = interiorsFolder

	local cx = building.centerX
	local width = building.width
	local depth = building.depth
	local zF = building.frontZ
	local zB = zF + depth
	local height = building.height
	local half = width * 0.5
	local xL = cx - half
	local xR = cx + half
	local wallT = ruleConfig.wallThickness
	local backT = ruleConfig.backWallThickness
	local floorY = 0.25
	local ceilY = height - 0.4
	local xInMin = xL + wallT
	local xInMax = xR - wallT
	local zInMin = zF + wallT
	local zInMax = zB - backT
	local doorW = 4.2
	local doorH = 6.6

	-- 1. Sol et plafond.
	box(
		folder,
		"Floor",
		cx,
		floorY * 0.5,
		(zF + zB) * 0.5,
		width,
		floorY,
		depth,
		style.floorColor,
		style.floorMaterial,
		true
	)
	box(
		folder,
		"Ceiling",
		cx,
		height - 0.2,
		(zF + zB) * 0.5,
		width,
		0.4,
		depth,
		style.ceilingColor,
		Enum.Material.Plaster,
		false
	)

	-- 2. Murs latéraux et mur du fond.
	box(
		folder,
		"WallLeft",
		xL + wallT * 0.5,
		ceilY * 0.5,
		(zF + zB) * 0.5,
		wallT,
		ceilY,
		depth,
		style.wallColor,
		style.wallMaterial,
		true
	)
	box(
		folder,
		"WallRight",
		xR - wallT * 0.5,
		ceilY * 0.5,
		(zF + zB) * 0.5,
		wallT,
		ceilY,
		depth,
		style.wallColor,
		style.wallMaterial,
		true
	)
	box(
		folder,
		"WallBack",
		cx,
		ceilY * 0.5,
		zB - backT * 0.5,
		width,
		ceilY,
		backT,
		style.wallColor,
		style.wallMaterial,
		true
	)

	-- 3. Façade avant : piliers d'angle, montants de porte, allèges, linteaux, vitrines.
	local pillar = 1.0
	local jamb = 0.9
	box(
		folder,
		"PillarLeft",
		xL + pillar * 0.5,
		ceilY * 0.5,
		zF + wallT * 0.5,
		pillar,
		ceilY,
		wallT,
		style.trimColor,
		Enum.Material.Concrete,
		true
	)
	box(
		folder,
		"PillarRight",
		xR - pillar * 0.5,
		ceilY * 0.5,
		zF + wallT * 0.5,
		pillar,
		ceilY,
		wallT,
		style.trimColor,
		Enum.Material.Concrete,
		true
	)
	local jambL = cx - doorW * 0.5 - jamb
	local jambR = cx + doorW * 0.5
	box(
		folder,
		"DoorJambLeft",
		jambL + jamb * 0.5,
		ceilY * 0.5,
		zF + wallT * 0.5,
		jamb,
		ceilY,
		wallT,
		style.trimColor,
		Enum.Material.Concrete,
		true
	)
	box(
		folder,
		"DoorJambRight",
		jambR + jamb * 0.5,
		ceilY * 0.5,
		zF + wallT * 0.5,
		jamb,
		ceilY,
		wallT,
		style.trimColor,
		Enum.Material.Concrete,
		true
	)
	box(
		folder,
		"DoorHeader",
		cx,
		(doorH + ceilY) * 0.5,
		zF + wallT * 0.5,
		doorW,
		ceilY - doorH,
		wallT,
		style.trimColor,
		Enum.Material.Concrete,
		true
	)

	-- Baies vitrées de part et d'autre de la porte.
	local bays = {
		{ from = xL + pillar, to = jambL },
		{ from = jambR + jamb, to = xR - pillar },
	}
	local sillH = 1.1
	local glassTop = 6.3
	for bayIndex, bay in bays do
		local bayW = bay.to - bay.from
		local bayCx = (bay.from + bay.to) * 0.5
		-- Allège et linteau.
		box(
			folder,
			"Sill" .. bayIndex,
			bayCx,
			sillH * 0.5,
			zF + wallT * 0.5,
			bayW,
			sillH,
			wallT,
			style.wallColor,
			style.wallMaterial,
			true
		)
		box(
			folder,
			"Lintel" .. bayIndex,
			bayCx,
			(glassTop + ceilY) * 0.5,
			zF + wallT * 0.5,
			bayW,
			ceilY - glassTop,
			wallT,
			style.wallColor,
			style.wallMaterial,
			true
		)
		-- Vitrine (verre solide : on ne traverse pas par la fenêtre).
		local glass = box(
			folder,
			"WindowGlass" .. bayIndex,
			bayCx,
			(sillH + glassTop) * 0.5,
			zF + wallT * 0.5,
			bayW - 0.2,
			glassTop - sillH,
			0.25,
			style.glassColor,
			Enum.Material.Glass,
			true,
			{ Transparency = 0.35 }
		)
		glass.CastShadow = false
		-- Meneaux verticaux et traverse.
		local mullions = math.max(1, math.floor(bayW / 4.2))
		for m = 1, mullions - 1 do
			local mx = bay.from + bayW * (m / mullions)
			box(
				folder,
				"Mullion" .. bayIndex .. "_" .. m,
				mx,
				(sillH + glassTop) * 0.5,
				zF + wallT * 0.5,
				0.22,
				glassTop - sillH,
				0.36,
				style.trimColor,
				Enum.Material.Metal,
				false
			)
		end
		box(
			folder,
			"Transom" .. bayIndex,
			bayCx,
			3.85,
			zF + wallT * 0.5,
			bayW,
			0.16,
			0.36,
			style.trimColor,
			Enum.Material.Metal,
			false
		)
		box(
			folder,
			"SillTrim" .. bayIndex,
			bayCx,
			sillH + 0.06,
			zF + wallT * 0.5,
			bayW,
			0.12,
			wallT + 0.3,
			style.trimColor,
			Enum.Material.Concrete,
			false
		)
	end

	-- 4. Encadrement de porte, seuil et battants de verre ouverts (passage libre).
	box(
		folder,
		"DoorFrameLeft",
		cx - doorW * 0.5 + 0.12,
		doorH * 0.5,
		zF + wallT * 0.5,
		0.24,
		doorH,
		wallT + 0.16,
		style.trimColor,
		Enum.Material.Metal,
		false
	)
	box(
		folder,
		"DoorFrameRight",
		cx + doorW * 0.5 - 0.12,
		doorH * 0.5,
		zF + wallT * 0.5,
		0.24,
		doorH,
		wallT + 0.16,
		style.trimColor,
		Enum.Material.Metal,
		false
	)
	box(
		folder,
		"DoorFrameTop",
		cx,
		doorH - 0.12,
		zF + wallT * 0.5,
		doorW,
		0.24,
		wallT + 0.16,
		style.trimColor,
		Enum.Material.Metal,
		false
	)
	box(
		folder,
		"DoorThreshold",
		cx,
		floorY + 0.03,
		zF + wallT * 0.5,
		doorW - 0.3,
		0.06,
		wallT + 0.3,
		COL_STONE_DARK,
		Enum.Material.Concrete,
		false
	)
	local leafW = 1.95
	local leafH = doorH - 0.3
	local hingeZ = zF + wallT + 0.18
	for _, sign in { 1, -1 } do
		local side = -sign
		local hingeX = cx + side * (doorW * 0.5 - 0.14)
		local leafCF = CFrame.new(hingeX, floorY + leafH * 0.5 + 0.05, hingeZ)
			* CFrame.Angles(0, math.rad(102 * sign), 0)
			* CFrame.new(-side * leafW * 0.5, 0, 0)
		box(folder, "GlassDoorLeaf", 0, 0, 0, leafW, leafH, 0.12, COL_GLASS, Enum.Material.Glass, false, {
			CFrame = leafCF,
			Transparency = 0.3,
		})
		box(folder, "DoorHandle", 0, 0, 0, 0.1, 1.2, 0.16, COL_METAL, Enum.Material.Metal, false, {
			CFrame = leafCF * CFrame.new(side * (leafW * 0.5 - 0.25), -0.2, 0),
		})
	end

	-- 5. Auvent et enseigne au-dessus de la porte (côté ville, -Z).
	local canopyY = doorH + 0.25
	box(folder, "Canopy", cx, canopyY, zF - 0.85, doorW + 3.4, 0.3, 1.9, COL_METAL_DARK, Enum.Material.Metal, false)
	box(
		folder,
		"CanopyGlow",
		cx,
		canopyY - 0.2,
		zF - 0.85,
		doorW + 1.8,
		0.08,
		0.45,
		COL_NEON,
		Enum.Material.Neon,
		false
	)
	local signW = math.min(12.5, width - 8)
	local signY = doorH + 1.55
	local sign = box(
		folder,
		"ShopSign",
		cx,
		signY,
		zF - 0.22,
		signW,
		1.9,
		0.36,
		Color3.fromRGB(24, 24, 30),
		Enum.Material.SmoothPlastic,
		false
	)
	addSign(sign, building.title, building.subtitle, style.accent)

	-- 6. Passage couvert : dallage, murs latéraux, piliers, toiture, bandeaux lumineux.
	local passage = building.passage
	local pw = passage.width
	local pzStart = passage.startZ
	local pzEnd = passage.endZ
	local pzCenter = (pzStart + pzEnd) * 0.5
	local pzLen = pzEnd - pzStart
	box(folder, "PassageFloor", cx, 0.12, pzCenter, pw, 0.24, pzLen + 0.2, COL_STONE, Enum.Material.Slate, true)
	local sideW = 0.6
	local sideH = passage.height
	local sideZ = (pzStart + 0.5 + pzEnd) * 0.5
	local sideLen = pzEnd - (pzStart + 0.5)
	for _, side in { -1, 1 } do
		local sx = cx + side * (pw * 0.5 - sideW * 0.5)
		box(
			folder,
			"PassageWall",
			sx,
			sideH * 0.5,
			sideZ,
			sideW,
			sideH,
			sideLen,
			style.trimColor,
			Enum.Material.Brick,
			true
		)
		-- Pilier avant et chaperon.
		box(
			folder,
			"PassagePillar",
			cx + side * (pw * 0.5 - 0.45),
			sideH * 0.5,
			pzStart + 0.5,
			0.9,
			sideH,
			0.9,
			style.trimColor,
			Enum.Material.Concrete,
			true
		)
		box(
			folder,
			"PassageCap",
			sx,
			sideH + 0.12,
			sideZ,
			sideW + 0.3,
			0.24,
			sideLen + 0.2,
			style.trimColor,
			Enum.Material.Concrete,
			false
		)
	end
	box(
		folder,
		"PassageRoof",
		cx,
		sideH + 0.4,
		pzCenter,
		pw + 0.5,
		0.3,
		pzLen + 0.3,
		COL_METAL_DARK,
		Enum.Material.Metal,
		false
	)
	box(
		folder,
		"PassageLightFront",
		cx,
		sideH - 0.08,
		pzStart + 2.4,
		pw - 2.8,
		0.12,
		0.4,
		COL_NEON,
		Enum.Material.Neon,
		false
	)
	box(
		folder,
		"PassageLightBack",
		cx,
		sideH - 0.08,
		pzEnd - 2.2,
		pw - 2.8,
		0.12,
		0.4,
		COL_NEON,
		Enum.Material.Neon,
		false
	)

	return {
		building = building,
		folder = folder,
		style = style,
		floorY = floorY,
		ceilY = ceilY,
		xInMin = xInMin,
		xInMax = xInMax,
		zInMin = zInMin,
		zInMax = zInMax,
		cx = cx,
		zF = zF,
		zB = zB,
		depth = depth,
		width = width,
		height = height,
	}
end

------------------------------------------------------------------------------
-- Intérieurs
------------------------------------------------------------------------------

-- Commerce : épicerie de quartier (rayonnages, comptoir, caisse, vitrine, paniers).
local function buildCommerce(shell: Shell)
	local f = shell.folder
	local cx = shell.cx
	local zInMin, zInMax = shell.zInMin, shell.zInMax
	local xInMin, xInMax = shell.xInMin, shell.xInMax
	local fy = shell.floorY
	local ceilY = shell.ceilY
	local style = shell.style

	-- Tapis d'entrée et plinthes.
	box(
		f,
		"DoorMat",
		cx,
		fy + 0.025,
		zInMin + 1.1,
		3.4,
		0.05,
		1.5,
		Color3.fromRGB(146, 52, 46),
		Enum.Material.Fabric,
		false
	)
	box(
		f,
		"BaseboardBack",
		cx,
		fy + 0.22,
		zInMax - 0.06,
		xInMax - xInMin,
		0.44,
		0.12,
		COL_WOOD_DARK,
		Enum.Material.Wood,
		false
	)
	box(
		f,
		"BaseboardLeft",
		xInMin + 0.06,
		fy + 0.22,
		(zInMin + zInMax) * 0.5,
		0.12,
		0.44,
		zInMax - zInMin,
		COL_WOOD_DARK,
		Enum.Material.Wood,
		false
	)
	box(
		f,
		"BaseboardRight",
		xInMax - 0.06,
		fy + 0.22,
		(zInMin + zInMax) * 0.5,
		0.12,
		0.44,
		zInMax - zInMin,
		COL_WOOD_DARK,
		Enum.Material.Wood,
		false
	)

	-- Rayonnages adossés au mur du fond (3 unités).
	local productColors = {
		Color3.fromRGB(204, 72, 62),
		Color3.fromRGB(232, 190, 78),
		Color3.fromRGB(84, 150, 92),
		Color3.fromRGB(70, 118, 178),
		Color3.fromRGB(232, 148, 72),
		Color3.fromRGB(160, 108, 176),
	}
	local shelfZ = zInMax - 0.75
	local unitW = 7.6
	for unit = -1, 1 do
		local ux = cx + unit * 9.4
		box(
			f,
			"ShelfBack" .. unit,
			ux,
			fy + 2.9,
			shelfZ + 0.35,
			unitW,
			5.3,
			0.2,
			COL_WOOD_DARK,
			Enum.Material.Wood,
			false
		)
		box(
			f,
			"ShelfSide" .. unit .. "L",
			ux - unitW * 0.5,
			fy + 2.9,
			shelfZ,
			0.22,
			5.3,
			1.0,
			COL_WOOD,
			Enum.Material.Wood,
			true
		)
		box(
			f,
			"ShelfSide" .. unit .. "R",
			ux + unitW * 0.5,
			fy + 2.9,
			shelfZ,
			0.22,
			5.3,
			1.0,
			COL_WOOD,
			Enum.Material.Wood,
			true
		)
		for level = 0, 4 do
			local sy = fy + 0.55 + level * 1.08
			box(
				f,
				"ShelfBoard" .. unit .. "_" .. level,
				ux,
				sy,
				shelfZ,
				unitW,
				0.12,
				1.05,
				COL_WOOD,
				Enum.Material.Wood,
				true
			)
			-- Produits variés sur chaque étagère (petits cartons et bocaux).
			for slot = 1, 5 do
				local px = ux - unitW * 0.5 + 0.85 + (slot - 1) * 1.45
				local color = productColors[((unit + level * 2 + slot) % #productColors) + 1]
				if (slot + level + unit) % 3 == 0 then
					box(f, "Jar", px, sy + 0.32, shelfZ, 0.46, 0.52, 0.46, color, Enum.Material.SmoothPlastic, false, {
						Shape = Enum.PartType.Cylinder,
						CFrame = CFrame.new(px, sy + 0.32, shelfZ) * CFrame.Angles(0, 0, math.rad(90)),
					})
				else
					box(f, "Box", px, sy + 0.3, shelfZ, 0.82, 0.48, 0.62, color, Enum.Material.SmoothPlastic, false)
				end
			end
		end
	end

	-- Comptoir de caisse à droite de l'entrée (corridor central libre).
	local counterX = cx + 10.5
	local counterZ = zInMin + 7.2
	box(f, "CounterBody", counterX, fy + 0.62, counterZ, 5.2, 1.24, 1.9, COL_WOOD, Enum.Material.WoodPlanks, true)
	box(
		f,
		"CounterFront",
		counterX,
		fy + 0.62,
		counterZ - 0.98,
		5.24,
		1.0,
		0.12,
		style.accent,
		Enum.Material.SmoothPlastic,
		false
	)
	box(f, "CounterTop", counterX, fy + 1.32, counterZ, 5.5, 0.16, 2.15, COL_STONE, Enum.Material.Marble, true)
	-- Caisse enregistreuse.
	box(
		f,
		"RegisterBase",
		counterX + 1.1,
		fy + 1.62,
		counterZ,
		1.2,
		0.44,
		0.9,
		COL_METAL_DARK,
		Enum.Material.SmoothPlastic,
		false
	)
	box(
		f,
		"RegisterScreen",
		counterX + 1.1,
		fy + 2.0,
		counterZ + 0.12,
		0.8,
		0.5,
		0.12,
		Color3.fromRGB(92, 208, 168),
		Enum.Material.Neon,
		false
	)
	box(f, "Scale", counterX - 1.2, fy + 1.52, counterZ, 0.8, 0.2, 0.7, COL_METAL, Enum.Material.Metal, false)
	box(
		f,
		"BasketStack",
		counterX - 0.2,
		fy + 1.68,
		counterZ - 0.4,
		0.9,
		0.5,
		0.6,
		Color3.fromRGB(214, 92, 64),
		Enum.Material.SmoothPlastic,
		false
	)

	-- Îlot central avec cagettes de fruits et légumes.
	local islandX = cx - 5.5
	local islandZ = zInMin + 11.5
	box(f, "IslandBody", islandX, fy + 0.5, islandZ, 6.4, 1.0, 2.6, COL_WOOD, Enum.Material.WoodPlanks, true)
	box(f, "IslandTop", islandX, fy + 1.06, islandZ, 6.7, 0.14, 2.9, COL_WOOD_DARK, Enum.Material.Wood, true)
	local produceColors = {
		Color3.fromRGB(214, 62, 52),
		Color3.fromRGB(236, 176, 52),
		Color3.fromRGB(104, 168, 72),
		Color3.fromRGB(240, 128, 62),
	}
	for crate = 0, 2 do
		local crateX = islandX - 2.0 + crate * 2.0
		box(
			f,
			"Crate",
			crateX,
			fy + 1.24,
			islandZ,
			1.6,
			0.34,
			1.8,
			Color3.fromRGB(184, 146, 96),
			Enum.Material.Wood,
			false
		)
		for item = 1, 4 do
			local ix = crateX - 0.5 + ((item - 1) % 2) * 1.0
			local iz = islandZ - 0.42 + (if item <= 2 then 0 else 0.84)
			box(
				f,
				"Produce",
				ix,
				fy + 1.56,
				iz,
				0.46,
				0.34,
				0.46,
				produceColors[(crate + item) % #produceColors + 1],
				Enum.Material.SmoothPlastic,
				false
			)
		end
	end

	-- Vitrine réfrigérée contre le mur gauche.
	local fridgeX = xInMin + 1.0
	local fridgeZ = zInMin + 8.5
	box(
		f,
		"FridgeBody",
		fridgeX,
		fy + 1.65,
		fridgeZ,
		1.5,
		3.3,
		4.6,
		Color3.fromRGB(226, 232, 236),
		Enum.Material.Metal,
		true
	)
	box(
		f,
		"FridgeGlass",
		fridgeX + 0.78,
		fy + 1.7,
		fridgeZ,
		0.1,
		2.5,
		4.0,
		Color3.fromRGB(168, 208, 226),
		Enum.Material.Glass,
		true,
		{ Transparency = 0.35 }
	)
	for level = 0, 2 do
		box(
			f,
			"FridgeShelf",
			fridgeX + 0.2,
			fy + 0.75 + level * 0.8,
			fridgeZ,
			0.9,
			0.08,
			4.0,
			COL_METAL,
			Enum.Material.Metal,
			false
		)
		for bottle = 0, 4 do
			local bz = fridgeZ - 1.6 + bottle * 0.8
			box(
				f,
				"Bottle",
				fridgeX + 0.2,
				fy + 1.08 + level * 0.8,
				bz,
				0.28,
				0.56,
				0.28,
				produceColors[(bottle + level) % #produceColors + 1],
				Enum.Material.SmoothPlastic,
				false
			)
		end
	end

	-- Présentoirs derrière les vitrines (côté rue).
	box(
		f,
		"WindowDisplayLeft",
		cx - 10.5,
		fy + 0.55,
		zInMin + 0.95,
		6.2,
		1.1,
		1.1,
		COL_WOOD,
		Enum.Material.WoodPlanks,
		true
	)
	box(
		f,
		"WindowDisplayRight",
		cx + 10.5,
		fy + 0.55,
		zInMin + 0.95,
		6.2,
		1.1,
		1.1,
		COL_WOOD,
		Enum.Material.WoodPlanks,
		true
	)
	for i = 0, 3 do
		local dx = cx - 13.2 + i * 1.8
		box(
			f,
			"DisplayGoodsL",
			dx,
			fy + 1.42,
			zInMin + 0.95,
			0.7,
			0.62,
			0.6,
			productColors[(i + 1) % #productColors + 1],
			Enum.Material.SmoothPlastic,
			false
		)
		box(
			f,
			"DisplayGoodsR",
			cx + 13.2 - i * 1.8,
			fy + 1.42,
			zInMin + 0.95,
			0.7,
			0.62,
			0.6,
			productColors[(i + 3) % #productColors + 1],
			Enum.Material.SmoothPlastic,
			false
		)
	end

	-- Plantes et paniers près de la porte.
	addPlant(f, cx - 4.6, fy, zInMin + 2.6, 0.95)
	addPlant(f, cx + 4.6, fy, zInMin + 2.6, 0.95)
	box(
		f,
		"BasketA",
		cx - 7.4,
		fy + 0.42,
		zInMin + 4.4,
		1.0,
		0.8,
		1.0,
		Color3.fromRGB(196, 84, 58),
		Enum.Material.SmoothPlastic,
		true
	)
	box(
		f,
		"BasketB",
		cx - 8.6,
		fy + 0.36,
		zInMin + 4.9,
		0.9,
		0.68,
		0.9,
		Color3.fromRGB(212, 150, 64),
		Enum.Material.SmoothPlastic,
		true
	)

	-- Éclairage : 2 suspensions à ampoule chaude.
	addPendantLight(f, lights, cx - 5.5, ceilY, zInMin + 7.5, 2.0, 34, 1.8)
	addPendantLight(f, lights, cx + 4.5, ceilY, zInMin + 19.0, 2.0, 34, 1.8)
end

-- Bureaux : hall d'accueil, banque d'ascenseurs, salle d'attente.
local function buildOffice(shell: Shell)
	local f = shell.folder
	local cx = shell.cx
	local zInMin, zInMax = shell.zInMin, shell.zInMax
	local xInMin, xInMax = shell.xInMin, shell.xInMax
	local fy = shell.floorY
	local ceilY = shell.ceilY
	local style = shell.style

	-- Tapis et bandes de sol.
	box(
		f,
		"EntryMat",
		cx,
		fy + 0.025,
		zInMin + 1.2,
		3.8,
		0.05,
		1.7,
		Color3.fromRGB(48, 54, 66),
		Enum.Material.Fabric,
		false
	)
	box(
		f,
		"FloorInlay",
		cx,
		fy + 0.02,
		zInMin + 10.5,
		3.0,
		0.04,
		15.0,
		Color3.fromRGB(112, 118, 128),
		Enum.Material.Marble,
		false
	)

	-- Banque d'ascenseurs sur le mur du fond (3 portes métalliques).
	local elevatorZ = zInMax - 0.18
	for i = -1, 1 do
		local ex = cx + i * 6.4
		box(f, "ElevatorFrame" .. i, ex, fy + 2.9, elevatorZ, 3.2, 5.4, 0.3, COL_METAL_DARK, Enum.Material.Metal, false)
		box(
			f,
			"ElevatorDoor" .. i,
			ex,
			fy + 2.75,
			elevatorZ - 0.14,
			2.6,
			5.1,
			0.12,
			COL_METAL,
			Enum.Material.Metal,
			false
		)
		box(
			f,
			"ElevatorSeam" .. i,
			ex,
			fy + 2.75,
			elevatorZ - 0.21,
			0.06,
			5.0,
			0.04,
			COL_METAL_DARK,
			Enum.Material.Metal,
			false
		)
		box(
			f,
			"ElevatorDisplay" .. i,
			ex,
			fy + 5.75,
			elevatorZ - 0.2,
			1.2,
			0.34,
			0.08,
			Color3.fromRGB(255, 196, 96),
			Enum.Material.Neon,
			false
		)
		box(
			f,
			"ElevatorCall" .. i,
			ex + 1.9,
			fy + 1.5,
			elevatorZ - 0.2,
			0.34,
			0.5,
			0.1,
			COL_METAL_DARK,
			Enum.Material.Metal,
			false
		)
		box(
			f,
			"ElevatorCallButton" .. i,
			ex + 1.9,
			fy + 1.56,
			elevatorZ - 0.26,
			0.16,
			0.16,
			0.06,
			Color3.fromRGB(255, 208, 110),
			Enum.Material.Neon,
			false
		)
	end
	-- Enseigne lumineuse au-dessus des ascenseurs.
	local logo = box(
		f,
		"LobbyLogo",
		cx,
		ceilY - 1.25,
		elevatorZ - 0.25,
		11.0,
		1.5,
		0.22,
		Color3.fromRGB(24, 26, 32),
		Enum.Material.SmoothPlastic,
		false
	)
	addSign(logo, "HORIZON", "ESPACE BUREAUX", style.accent)

	-- Banque d'accueil à droite du passage central.
	local deskX = cx + 9.2
	local deskZ = zInMin + 8.8
	box(f, "ReceptionBody", deskX, fy + 0.58, deskZ, 8.2, 1.16, 2.2, COL_WOOD_DARK, Enum.Material.WoodPlanks, true)
	box(f, "ReceptionFront", deskX, fy + 0.62, deskZ - 1.13, 8.24, 1.0, 0.1, style.accent, Enum.Material.Marble, false)
	box(
		f,
		"ReceptionTop",
		deskX,
		fy + 1.24,
		deskZ,
		8.5,
		0.16,
		2.5,
		Color3.fromRGB(236, 232, 224),
		Enum.Material.Marble,
		true
	)
	box(
		f,
		"ReceptionMonitor",
		deskX - 1.6,
		fy + 1.72,
		deskZ,
		1.1,
		0.7,
		0.14,
		Color3.fromRGB(56, 66, 82),
		Enum.Material.SmoothPlastic,
		false
	)
	box(
		f,
		"ReceptionMonitorGlow",
		deskX - 1.6,
		fy + 1.72,
		deskZ - 0.09,
		0.9,
		0.5,
		0.04,
		Color3.fromRGB(96, 178, 238),
		Enum.Material.Neon,
		false
	)
	box(
		f,
		"ReceptionBell",
		deskX + 1.4,
		fy + 1.4,
		deskZ,
		0.34,
		0.22,
		0.34,
		Color3.fromRGB(224, 184, 84),
		Enum.Material.Metal,
		false
	)
	box(
		f,
		"ReceptionChairSeat",
		deskX,
		fy + 0.72,
		deskZ + 1.6,
		1.2,
		0.2,
		1.1,
		Color3.fromRGB(44, 48, 58),
		Enum.Material.Fabric,
		true
	)
	box(
		f,
		"ReceptionChairBack",
		deskX,
		fy + 1.4,
		deskZ + 2.12,
		1.2,
		1.2,
		0.18,
		Color3.fromRGB(44, 48, 58),
		Enum.Material.Fabric,
		true
	)
	box(
		f,
		"ReceptionChairPost",
		deskX,
		fy + 0.36,
		deskZ + 1.6,
		0.22,
		0.72,
		0.22,
		COL_METAL_DARK,
		Enum.Material.Metal,
		false
	)

	-- Salle d'attente à gauche : deux canapés, table basse, plantes, cadres.
	local waitX = xInMin + 3.2
	for index, wz in { zInMin + 9.0, zInMin + 16.0 } do
		box(
			f,
			"SofaSeat" .. index,
			waitX,
			fy + 0.62,
			wz,
			2.2,
			0.62,
			5.0,
			Color3.fromRGB(58, 66, 84),
			Enum.Material.Fabric,
			true
		)
		box(
			f,
			"SofaBack" .. index,
			waitX - 0.95,
			fy + 1.32,
			wz,
			0.32,
			1.5,
			5.0,
			Color3.fromRGB(46, 54, 72),
			Enum.Material.Fabric,
			true
		)
		box(
			f,
			"SofaArmA" .. index,
			waitX,
			fy + 0.95,
			wz - 2.55,
			2.2,
			1.0,
			0.3,
			Color3.fromRGB(46, 54, 72),
			Enum.Material.Fabric,
			true
		)
		box(
			f,
			"SofaArmB" .. index,
			waitX,
			fy + 0.95,
			wz + 2.55,
			2.2,
			1.0,
			0.3,
			Color3.fromRGB(46, 54, 72),
			Enum.Material.Fabric,
			true
		)
	end
	box(f, "CoffeeTableTop", waitX + 2.9, fy + 0.62, zInMin + 12.5, 1.6, 0.14, 3.4, COL_WOOD, Enum.Material.Wood, true)
	box(
		f,
		"CoffeeTableLegA",
		waitX + 2.9,
		fy + 0.32,
		zInMin + 11.2,
		0.3,
		0.6,
		0.3,
		COL_METAL_DARK,
		Enum.Material.Metal,
		false
	)
	box(
		f,
		"CoffeeTableLegB",
		waitX + 2.9,
		fy + 0.32,
		zInMin + 13.8,
		0.3,
		0.6,
		0.3,
		COL_METAL_DARK,
		Enum.Material.Metal,
		false
	)
	box(
		f,
		"Magazine",
		waitX + 2.9,
		fy + 0.73,
		zInMin + 12.2,
		0.9,
		0.06,
		1.1,
		Color3.fromRGB(212, 86, 68),
		Enum.Material.SmoothPlastic,
		false
	)

	-- Plantes et œuvres murales.
	addPlant(f, xInMin + 1.6, fy, zInMin + 3.2, 1.1)
	addPlant(f, xInMax - 1.6, fy, zInMin + 3.2, 1.1)
	addPlant(f, xInMin + 1.6, fy, zInMax - 2.2, 1.2)
	local artColors = {
		Color3.fromRGB(212, 92, 72),
		Color3.fromRGB(76, 132, 186),
		Color3.fromRGB(228, 186, 86),
	}
	for index, az in { zInMin + 6.0, zInMin + 13.0, zInMin + 20.0 } do
		box(
			f,
			"WallArt" .. index,
			xInMin + 0.14,
			fy + 4.2,
			az,
			0.12,
			2.0,
			3.4,
			artColors[index],
			Enum.Material.SmoothPlastic,
			false
		)
		box(
			f,
			"WallArtFrame" .. index,
			xInMin + 0.1,
			fy + 4.2,
			az,
			0.1,
			2.3,
			3.7,
			COL_WOOD_DARK,
			Enum.Material.Wood,
			false
		)
	end

	-- Plafond : caissons lumineux (décor Neon, sans source lumineuse supplémentaire).
	for row = 0, 1 do
		for col = -1, 1 do
			box(
				f,
				"CeilPanel",
				cx + col * 8.5,
				ceilY - 0.06,
				zInMin + 6.5 + row * 11.5,
				3.2,
				0.1,
				1.4,
				Color3.fromRGB(244, 240, 226),
				Enum.Material.Neon,
				false
			)
		end
	end
	-- Éclairage : 2 points lumineux (accueil et attente).
	addPendantLight(f, lights, cx + 7.5, ceilY, zInMin + 6.5, 0.6, 36, 1.9)
	addPendantLight(f, lights, cx - 8.5, ceilY, zInMin + 14.5, 0.6, 36, 1.9)
end

-- Résidence : hall d'entrée, boîtes aux lettres, ascenseur, escalier et palier.
local function buildResidence(shell: Shell)
	local f = shell.folder
	local cx = shell.cx
	local zInMin, zInMax = shell.zInMin, shell.zInMax
	local xInMin, xInMax = shell.xInMin, shell.xInMax
	local fy = shell.floorY
	local ceilY = shell.ceilY
	local style = shell.style

	-- Damier d'entrée (carreaux clairs et sombres sur le passage central).
	for row = 0, 5 do
		for col = 0, 1 do
			local tx = cx - 1.2 + col * 2.4
			local tz = zInMin + 1.0 + row * 2.4
			local color = if (row + col) % 2 == 0 then Color3.fromRGB(226, 220, 206) else Color3.fromRGB(88, 96, 102)
			box(f, "Tile", tx, fy + 0.02, tz, 2.35, 0.04, 2.35, color, Enum.Material.Slate, false)
		end
	end
	box(
		f,
		"EntryMat",
		cx,
		fy + 0.045,
		zInMin + 1.0,
		3.2,
		0.05,
		1.4,
		Color3.fromRGB(128, 56, 48),
		Enum.Material.Fabric,
		false
	)
	box(
		f,
		"BaseboardBack",
		cx,
		fy + 0.24,
		zInMax - 0.06,
		xInMax - xInMin,
		0.48,
		0.12,
		COL_WOOD_DARK,
		Enum.Material.Wood,
		false
	)
	box(
		f,
		"BaseboardRight",
		xInMax - 0.06,
		fy + 0.24,
		(zInMin + zInMax) * 0.5,
		0.12,
		0.48,
		zInMax - zInMin,
		COL_WOOD_DARK,
		Enum.Material.Wood,
		false
	)
	box(
		f,
		"WallPanelRight",
		xInMax - 0.05,
		fy + 1.7,
		(zInMin + zInMax) * 0.5,
		0.1,
		2.6,
		zInMax - zInMin - 2.0,
		Color3.fromRGB(206, 214, 196),
		Enum.Material.Plaster,
		false
	)

	-- Boîtes aux lettres sur le mur droit (3 colonnes x 4 rangées).
	local boxBackX = xInMax - 0.22
	local mailZ = zInMin + 7.4
	box(f, "MailBackboard", boxBackX, fy + 2.1, mailZ, 0.16, 3.4, 3.6, COL_WOOD_DARK, Enum.Material.Wood, false)
	for row = 0, 3 do
		for col = 0, 2 do
			local my = fy + 0.85 + row * 0.78
			local mz = mailZ - 1.1 + col * 1.1
			box(f, "Mailbox", boxBackX - 0.24, my, mz, 0.34, 0.62, 0.95, COL_METAL, Enum.Material.Metal, false)
			box(
				f,
				"MailboxSlot",
				boxBackX - 0.42,
				my + 0.12,
				mz,
				0.04,
				0.08,
				0.6,
				Color3.fromRGB(40, 44, 52),
				Enum.Material.SmoothPlastic,
				false
			)
			box(
				f,
				"MailboxNumber",
				boxBackX - 0.42,
				my - 0.1,
				mz,
				0.04,
				0.16,
				0.34,
				Color3.fromRGB(238, 226, 186),
				Enum.Material.SmoothPlastic,
				false
			)
		end
	end

	-- Ascenseur sur le mur du fond, à droite du centre.
	local elevX = cx + 5.0
	local elevZ = zInMax - 0.18
	box(f, "ElevatorFrame", elevX, fy + 2.8, elevZ, 3.3, 5.2, 0.3, COL_WOOD_DARK, Enum.Material.Wood, false)
	box(f, "ElevatorDoor", elevX, fy + 2.65, elevZ - 0.14, 2.7, 4.9, 0.12, COL_METAL, Enum.Material.Metal, false)
	box(f, "ElevatorSeam", elevX, fy + 2.65, elevZ - 0.21, 0.06, 4.8, 0.04, COL_METAL_DARK, Enum.Material.Metal, false)
	box(
		f,
		"ElevatorDisplay",
		elevX,
		fy + 5.55,
		elevZ - 0.2,
		1.2,
		0.32,
		0.08,
		Color3.fromRGB(255, 198, 104),
		Enum.Material.Neon,
		false
	)
	box(
		f,
		"ElevatorCall",
		elevX + 1.95,
		fy + 1.45,
		elevZ - 0.2,
		0.34,
		0.5,
		0.1,
		COL_METAL_DARK,
		Enum.Material.Metal,
		false
	)
	box(
		f,
		"ElevatorCallButton",
		elevX + 1.95,
		fy + 1.5,
		elevZ - 0.26,
		0.16,
		0.16,
		0.06,
		Color3.fromRGB(255, 212, 120),
		Enum.Material.Neon,
		false
	)

	-- Escalier le long du mur gauche : 10 marches de 0,4 stud (montée douce),
	-- palier à 4,25 studs et porte d'appartement décorative.
	local stairX0 = xInMin
	local stairW = 4.0
	local stairX = stairX0 + stairW * 0.5
	local stairZ0 = zInMin + 8.0
	local stepRise = 0.4
	local stepRun = 1.15
	local stepCount = 10
	for i = 1, stepCount do
		local topY = fy + i * stepRise
		local zc = stairZ0 + (i - 0.5) * stepRun
		box(
			f,
			"StairStep" .. i,
			stairX,
			(fy + topY) * 0.5,
			zc,
			stairW,
			topY - fy,
			stepRun,
			COL_STONE,
			Enum.Material.Concrete,
			true
		)
		-- Contremarche décorative plus foncée.
		box(
			f,
			"StairNose" .. i,
			stairX,
			topY - 0.03,
			zc - stepRun * 0.5 + 0.06,
			stairW,
			0.06,
			0.12,
			COL_STONE_DARK,
			Enum.Material.Concrete,
			false
		)
	end
	local stairEndZ = stairZ0 + stepCount * stepRun
	local landingTop = fy + stepCount * stepRise
	local landingDepth = 3.4
	local landingZ = stairEndZ + landingDepth * 0.5
	box(
		f,
		"Landing",
		stairX,
		landingTop - 0.15,
		landingZ,
		stairW,
		0.3,
		landingDepth,
		COL_STONE,
		Enum.Material.Concrete,
		true
	)
	-- Garde-corps côté pièce (ouvert) : poteaux et lisses à chaque marche.
	local railX = stairX0 + stairW - 0.1
	for i = 1, stepCount do
		local topY = fy + i * stepRise
		local zc = stairZ0 + (i - 0.5) * stepRun
		box(f, "RailPost" .. i, railX, topY + 0.5, zc, 0.1, 1.0, 0.1, COL_METAL_DARK, Enum.Material.Metal, true)
		box(f, "RailBar" .. i, railX, topY + 0.95, zc, 0.12, 0.08, stepRun, COL_WOOD_DARK, Enum.Material.Wood, true)
	end
	-- Garde-corps du palier (côté pièce et côté fond).
	box(
		f,
		"LandingRailInner",
		railX,
		landingTop + 0.95,
		landingZ,
		0.12,
		0.1,
		landingDepth,
		COL_WOOD_DARK,
		Enum.Material.Wood,
		true
	)
	box(
		f,
		"LandingRailPostA",
		railX,
		landingTop + 0.5,
		stairEndZ + 0.15,
		0.1,
		1.0,
		0.1,
		COL_METAL_DARK,
		Enum.Material.Metal,
		true
	)
	box(
		f,
		"LandingRailPostB",
		railX,
		landingTop + 0.5,
		stairEndZ + landingDepth - 0.15,
		0.1,
		1.0,
		0.1,
		COL_METAL_DARK,
		Enum.Material.Metal,
		true
	)
	box(
		f,
		"LandingRailBack",
		stairX,
		landingTop + 0.95,
		stairEndZ + landingDepth - 0.08,
		stairW,
		0.1,
		0.12,
		COL_WOOD_DARK,
		Enum.Material.Wood,
		true
	)
	box(
		f,
		"LandingRailBackPostA",
		stairX - stairW * 0.5 + 0.1,
		landingTop + 0.5,
		stairEndZ + landingDepth - 0.08,
		0.1,
		1.0,
		0.1,
		COL_METAL_DARK,
		Enum.Material.Metal,
		true
	)
	box(
		f,
		"LandingRailBackPostB",
		stairX + stairW * 0.5 - 0.1,
		landingTop + 0.5,
		stairEndZ + landingDepth - 0.08,
		0.1,
		1.0,
		0.1,
		COL_METAL_DARK,
		Enum.Material.Metal,
		true
	)
	-- Porte d'appartement décorative sur le mur gauche du palier (fermée, sans interaction).
	local doorZ = landingZ
	box(
		f,
		"ApartmentDoorFrame",
		xInMin + 0.08,
		landingTop + 1.5,
		doorZ,
		0.18,
		3.1,
		2.3,
		COL_WOOD_DARK,
		Enum.Material.Wood,
		false
	)
	box(
		f,
		"ApartmentDoor",
		xInMin + 0.2,
		landingTop + 1.45,
		doorZ,
		0.14,
		2.8,
		1.9,
		Color3.fromRGB(110, 74, 48),
		Enum.Material.WoodPlanks,
		false
	)
	box(
		f,
		"ApartmentDoorHandle",
		xInMin + 0.3,
		landingTop + 1.35,
		doorZ - 0.75,
		0.1,
		0.18,
		0.24,
		Color3.fromRGB(214, 178, 92),
		Enum.Material.Metal,
		false
	)
	box(
		f,
		"ApartmentDoorNumber",
		xInMin + 0.29,
		landingTop + 2.3,
		doorZ,
		0.06,
		0.34,
		0.5,
		Color3.fromRGB(232, 214, 160),
		Enum.Material.SmoothPlastic,
		false
	)

	-- Banc d'attente, console et plantes à droite.
	local benchX = xInMax - 2.0
	local benchZ = zInMin + 13.5
	box(f, "HallBenchSeat", benchX, fy + 0.62, benchZ, 1.6, 0.18, 4.4, COL_WOOD, Enum.Material.Wood, true)
	box(f, "HallBenchBack", benchX + 0.68, fy + 1.2, benchZ, 0.16, 1.2, 4.4, COL_WOOD, Enum.Material.Wood, true)
	box(f, "HallBenchLegA", benchX, fy + 0.28, benchZ - 1.8, 1.3, 0.56, 0.2, COL_METAL_DARK, Enum.Material.Metal, false)
	box(f, "HallBenchLegB", benchX, fy + 0.28, benchZ + 1.8, 1.3, 0.56, 0.2, COL_METAL_DARK, Enum.Material.Metal, false)
	box(
		f,
		"ConsoleTop",
		benchX + 0.15,
		fy + 1.02,
		zInMin + 19.4,
		1.1,
		0.12,
		2.6,
		COL_WOOD_DARK,
		Enum.Material.Wood,
		true
	)
	box(
		f,
		"ConsoleLegA",
		benchX + 0.15,
		fy + 0.5,
		zInMin + 18.3,
		0.9,
		1.0,
		0.16,
		COL_WOOD_DARK,
		Enum.Material.Wood,
		false
	)
	box(
		f,
		"ConsoleLegB",
		benchX + 0.15,
		fy + 0.5,
		zInMin + 20.5,
		0.9,
		1.0,
		0.16,
		COL_WOOD_DARK,
		Enum.Material.Wood,
		false
	)
	box(
		f,
		"ConsoleVase",
		benchX + 0.15,
		fy + 1.34,
		zInMin + 19.4,
		0.4,
		0.54,
		0.4,
		Color3.fromRGB(186, 120, 92),
		Enum.Material.SmoothPlastic,
		false
	)
	box(
		f,
		"ConsoleFlowers",
		benchX + 0.15,
		fy + 1.78,
		zInMin + 19.4,
		0.66,
		0.44,
		0.66,
		Color3.fromRGB(212, 104, 122),
		Enum.Material.Grass,
		false
	)

	addPlant(f, cx - 4.6, fy, zInMin + 2.6, 0.95)
	addPlant(f, cx + 4.6, fy, zInMin + 2.6, 0.95)
	addPlant(f, xInMax - 1.5, fy, zInMax - 2.0, 1.15)

	-- Panneau d'affichage de la résidence sur le mur droit, au-dessus des boîtes.
	local board = box(
		f,
		"NoticeBoard",
		xInMax - 0.16,
		fy + 4.6,
		mailZ,
		0.14,
		1.5,
		3.6,
		Color3.fromRGB(24, 26, 30),
		Enum.Material.SmoothPlastic,
		false
	)
	addSign(board, "LES JARDINS", "RÉSIDENCE · HALL B", style.accent)

	-- Éclairage : 2 suspensions.
	addPendantLight(f, lights, cx - 5.5, ceilY, zInMin + 6.0, 1.8, 34, 1.8)
	addPendantLight(f, lights, cx + 5.5, ceilY, zInMin + 17.0, 1.8, 34, 1.8)
end

local BUILDERS: { [string]: (Shell) -> () } = {
	commerce = buildCommerce,
	office = buildOffice,
	residence = buildResidence,
}

local STYLES: { [string]: any } = {
	commerce = {
		floorColor = Color3.fromRGB(158, 116, 78),
		floorMaterial = Enum.Material.WoodPlanks,
		ceilingColor = COL_CREAM,
		wallColor = Color3.fromRGB(236, 224, 198),
		wallMaterial = Enum.Material.Plaster,
		trimColor = Color3.fromRGB(168, 88, 62),
		glassColor = COL_GLASS,
		accent = Color3.fromRGB(236, 172, 84),
	},
	office = {
		floorColor = Color3.fromRGB(186, 190, 198),
		floorMaterial = Enum.Material.Marble,
		ceilingColor = Color3.fromRGB(236, 238, 242),
		wallColor = Color3.fromRGB(74, 86, 104),
		wallMaterial = Enum.Material.Concrete,
		trimColor = Color3.fromRGB(52, 60, 74),
		glassColor = Color3.fromRGB(140, 184, 214),
		accent = Color3.fromRGB(96, 176, 232),
	},
	residence = {
		floorColor = Color3.fromRGB(214, 204, 184),
		floorMaterial = Enum.Material.Slate,
		ceilingColor = Color3.fromRGB(240, 234, 222),
		wallColor = Color3.fromRGB(224, 214, 194),
		wallMaterial = Enum.Material.Plaster,
		trimColor = Color3.fromRGB(110, 132, 108),
		glassColor = Color3.fromRGB(152, 196, 190),
		accent = Color3.fromRGB(186, 208, 148),
	},
}

------------------------------------------------------------------------------
-- Barrière sud et éclairage
------------------------------------------------------------------------------

-- Découpe la barrière sud existante autour des passages (aucune barrière recréée
-- de zéro : les segments sont des clones de la barrière d'origine).
local function splitSouthBarrier(ruleConfig: any)
	local world = Workspace:FindFirstChild("World")
	local barriers = world and world:FindFirstChild("PerimeterBarriers")
	local south = barriers and barriers:FindFirstChild("SouthBarrier")
	if not south or not south:IsA("BasePart") then
		warn("BuildingInteriorService : SouthBarrier introuvable")
		return
	end
	local original = south
	local segments = BuildingRules.getBarrierSegments(ruleConfig)
	local barrier = ruleConfig.barrier
	local template = original:Clone()
	for index, segment in segments.main do
		local target = if index == 1 then original else template:Clone()
		if index > 1 then
			target.Name = "SouthBarrier_" .. index
			target.Parent = barriers
		end
		local width = segment.maxX - segment.minX
		target.Size = Vector3.new(width, barrier.height, barrier.maxZ - barrier.minZ)
		target.CFrame =
			CFrame.new((segment.minX + segment.maxX) * 0.5, barrier.centerY, (barrier.minZ + barrier.maxZ) * 0.5)
		target.Transparency = 1
		target.CanCollide = true
		target.CanQuery = false
		target.CastShadow = false
	end
	for index, upper in segments.upper do
		local piece = template:Clone()
		piece.Name = "SouthBarrier_Upper_" .. index
		piece.Size = Vector3.new(upper.maxX - upper.minX, upper.yMax - upper.yMin, upper.maxZ - upper.minZ)
		piece.CFrame = CFrame.new(
			(upper.minX + upper.maxX) * 0.5,
			(upper.yMin + upper.yMax) * 0.5,
			(upper.minZ + upper.maxZ) * 0.5
		)
		piece.Transparency = 1
		piece.CanCollide = true
		piece.CanQuery = false
		piece.CastShadow = false
		piece.Parent = barriers
	end
	template:Destroy()
end

-- Applique le niveau d'éclairage intérieur (jour : tamisé, soir/nuit : vif).
local function applyInteriorLighting(state: DayNightRules.State)
	local config = CityConfig.DayNight
	local level = state.interiorLevel
	local enabled = DayNightRules.isInteriorLit(level, config)
	local target = if enabled then math.max(0.1, level) else 0
	for _, entry in lights do
		local light: PointLight = entry.light
		if light.Enabled ~= enabled then
			light.Enabled = enabled
		end
		local brightness = target * entry.baseBrightness
		if math.abs(light.Brightness - brightness) > 0.01 then
			light.Brightness = brightness
		end
		local fixture: BasePart = entry.fixture
		if fixture.Parent then
			local glow = if enabled then 0.35 + 0.65 * level else 0.15
			fixture.Color = Color3.new(glow, glow * 0.86, glow * 0.62)
		end
	end
end

function BuildingInteriorService.init()
	if started then
		return
	end
	started = true
	lights = {}

	local buildingsConfig = CityConfig.Buildings
	local ruleConfig: any = {
		wallThickness = buildingsConfig.wallThickness,
		backWallThickness = buildingsConfig.backWallThickness,
		plotMargin = buildingsConfig.plotMargin,
		sidewalk = buildingsConfig.sidewalk,
		barrier = buildingsConfig.barrier,
		buildings = buildingsConfig.buildings,
		plots = CityConfig.PLOTS,
	}
	for _, err in BuildingRules.validateConfig(ruleConfig) do
		warn("BuildingInteriorService : " .. err)
	end

	local world = Workspace:WaitForChild("World")
	local cityBuildings = world:WaitForChild("CityBuildings")
	local cityFolder = ensureFolder(Workspace, "City")
	interiorsFolder = ensureFolder(cityFolder, "Buildings")

	splitSouthBarrier(ruleConfig)

	for _, building in buildingsConfig.buildings do
		local model = cityBuildings:FindFirstChild(building.modelName)
		local builder = BUILDERS[building.kind]
		local style = STYLES[building.kind]
		if not (model and model:IsA("Model") and builder and style) then
			warn("BuildingInteriorService : modèle ou style introuvable pour " .. tostring(building.id))
			continue
		end
		-- Retire le bloc massif du rez-de-chaussée (remplacé par l'intérieur).
		local solid = model:FindFirstChild(building.removePart)
		if solid and solid:IsA("BasePart") then
			solid:Destroy()
		else
			warn(string.format("BuildingInteriorService : %s.%s introuvable", building.modelName, building.removePart))
		end
		local shell = buildShell(building, ruleConfig, style)
		builder(shell)
	end

	-- Les éclairages intérieurs suivent le cycle jour/nuit (état initial immédiat).
	DayNightService.registerConsumer("buildingInteriors", applyInteriorLighting)
end

-- Supprime les intérieurs créés (nettoyage) sans toucher aux bâtiments d'origine.
function BuildingInteriorService.destroyAll()
	if interiorsFolder then
		interiorsFolder:Destroy()
		interiorsFolder = nil
	end
	lights = {}
	started = false
end

return BuildingInteriorService
