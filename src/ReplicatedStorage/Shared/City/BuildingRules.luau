--!strict
--[[
	City.BuildingRules
	Logique pure des bâtiments accessibles (aucune API Roblox) : découpage de la
	barrière sud pour ouvrir les passages, emprises, validations (entrées/sorties,
	absence de chevauchement avec les parcelles et leurs extensions).
	Utilisée par BuildingInteriorService (serveur) et les tests Lune.
]]

local BuildingRules = {}

export type Rect = { minX: number, maxX: number, minZ: number, maxZ: number }

local EPSILON = 1e-6

local function rectOverlap(a: Rect, b: Rect): boolean
	return a.minX < b.maxX - EPSILON
		and a.maxX > b.minX + EPSILON
		and a.minZ < b.maxZ - EPSILON
		and a.maxZ > b.minZ + EPSILON
end

BuildingRules.rectOverlap = rectOverlap

-- Emprise extérieure d'un bâtiment (fond sur la façade avant, côté ville).
function BuildingRules.getFootprint(building: any): Rect
	local half = building.width * 0.5
	return {
		minX = building.centerX - half,
		maxX = building.centerX + half,
		minZ = building.frontZ,
		maxZ = building.frontZ + building.depth,
	}
end

-- Emprise du passage couvert (trottoir -> porte).
function BuildingRules.getPassageRect(building: any): Rect
	local half = building.passage.width * 0.5
	return {
		minX = building.centerX - half,
		maxX = building.centerX + half,
		minZ = building.passage.startZ,
		maxZ = building.passage.endZ,
	}
end

-- Emprise intérieure praticable (murs épais retirés).
function BuildingRules.getInteriorRect(building: any, config: any): Rect
	local wall = config.wallThickness or 1.2
	local back = config.backWallThickness or 0.8
	local half = building.width * 0.5
	return {
		minX = building.centerX - half + wall,
		maxX = building.centerX + half - wall,
		minZ = building.frontZ + wall,
		maxZ = building.frontZ + building.depth - back,
	}
end

-- Ouvertures de la barrière sud, triées par x croissant.
function BuildingRules.getOpenings(config: any): { any }
	local openings: { any } = {}
	for _, building in config.buildings do
		local half = building.passage.width * 0.5
		table.insert(openings, {
			id = building.id,
			centerX = building.centerX,
			width = building.passage.width,
			minX = building.centerX - half,
			maxX = building.centerX + half,
			height = building.passage.height,
		})
	end
	table.sort(openings, function(a: any, b: any)
		return a.minX < b.minX
	end)
	return openings
end

-- Découpe la barrière sud en segments pleins autour des ouvertures, plus un
-- « linteau » invisible au-dessus de chaque passage (anti-saut).
function BuildingRules.getBarrierSegments(config: any): { main: { Rect }, upper: { any } }
	local barrier = config.barrier
	local openings = BuildingRules.getOpenings(config)
	local main: { Rect } = {}
	local upper: { any } = {}
	local cursor = barrier.minX
	for _, opening in openings do
		if opening.minX > cursor + EPSILON then
			table.insert(main, { minX = cursor, maxX = opening.minX, minZ = barrier.minZ, maxZ = barrier.maxZ })
		end
		cursor = math.max(cursor, opening.maxX)
		table.insert(upper, {
			id = opening.id,
			minX = opening.minX,
			maxX = opening.maxX,
			minZ = barrier.minZ,
			maxZ = barrier.maxZ,
			yMin = opening.height,
			yMax = barrier.height,
		})
	end
	if barrier.maxX > cursor + EPSILON then
		table.insert(main, { minX = cursor, maxX = barrier.maxX, minZ = barrier.minZ, maxZ = barrier.maxZ })
	end
	return { main = main, upper = upper }
end

-- Vrai si le point (x, z) est dans le rectangle.
function BuildingRules.contains(r: Rect, x: number, z: number): boolean
	return x >= r.minX - EPSILON and x <= r.maxX + EPSILON and z >= r.minZ - EPSILON and z <= r.maxZ + EPSILON
end

-- Rectangles des parcelles avec leurs marges d'extension futures (PR #33).
function BuildingRules.getPlotRects(plots: any, margin: number): { Rect }
	local rects: { Rect } = {}
	for _, center in plots.centers do
		local hx = (plots.extensionHalfX or plots.plotHalf) + margin
		local hz = (plots.extensionHalfZ or plots.plotHalf) + margin
		table.insert(rects, { minX = center.x - hx, maxX = center.x + hx, minZ = center.z - hz, maxZ = center.z + hz })
	end
	return rects
end

-- Liste les erreurs d'un bâtiment (vide = valide).
function BuildingRules.validateBuilding(building: any, config: any): { string }
	local errors: { string } = {}
	local id = tostring(building.id)
	local footprint = BuildingRules.getFootprint(building)
	local passage = BuildingRules.getPassageRect(building)
	local interior = BuildingRules.getInteriorRect(building, config)
	local barrier = config.barrier

	-- 1. Aucun chevauchement avec les parcelles ni leurs extensions futures.
	local plotRects = BuildingRules.getPlotRects(config.plots, config.plotMargin or 2)
	for index, plotRect in plotRects do
		if rectOverlap(footprint, plotRect) then
			table.insert(errors, string.format("%s : emprise en chevauchement avec la parcelle %d", id, index))
		end
		if rectOverlap(passage, plotRect) then
			table.insert(errors, string.format("%s : passage en chevauchement avec la parcelle %d", id, index))
		end
	end

	-- 2. Ouverture dans la barrière sud, passage traversant la barrière.
	local half = building.passage.width * 0.5
	if building.centerX - half < barrier.minX or building.centerX + half > barrier.maxX then
		table.insert(errors, string.format("%s : ouverture hors de la barrière sud", id))
	end
	if building.passage.width < 8 then
		table.insert(errors, string.format("%s : passage trop étroit", id))
	end
	if building.passage.startZ > building.frontZ then
		table.insert(errors, string.format("%s : passage ne rejoint pas la façade", id))
	end
	if building.passage.startZ > barrier.maxZ or building.passage.endZ < barrier.minZ then
		table.insert(errors, string.format("%s : passage hors de la barrière", id))
	end
	if building.passage.height < 7 or building.passage.height > barrier.height - 100 then
		table.insert(errors, string.format("%s : hauteur de passage incompatible avec la barrière", id))
	end

	-- 3. Points d'entrée et de sortie sur le trottoir sud, alignés avec la porte.
	local sidewalk = config.sidewalk
	if not BuildingRules.contains(sidewalk, building.entry.x, building.entry.z) then
		table.insert(errors, string.format("%s : point d'entrée hors trottoir sud", id))
	end
	if not BuildingRules.contains(sidewalk, building.exitPoint.x, building.exitPoint.z) then
		table.insert(errors, string.format("%s : point de sortie hors trottoir sud", id))
	end
	if
		math.abs(building.entry.x - building.centerX) > EPSILON
		or math.abs(building.exitPoint.x - building.centerX) > EPSILON
	then
		table.insert(errors, string.format("%s : entrée/sortie non alignées sur le passage", id))
	end
	-- Le trajet début du passage -> porte doit rester dans l'ouverture (aucun mur invisible).
	local passageRect = BuildingRules.getPassageRect(building)
	if building.entry.z > passageRect.minZ then
		table.insert(errors, string.format("%s : entrée située après le début du passage", id))
	end
	if passageRect.maxZ < building.frontZ then
		table.insert(errors, string.format("%s : passage trop court pour atteindre la porte", id))
	end
	for _, z in { passageRect.minZ, building.frontZ - 0.5, building.frontZ } do
		if not BuildingRules.contains(passageRect, building.centerX, z) then
			table.insert(errors, string.format("%s : trajet entrée->porte hors passage", id))
			break
		end
	end
	if math.abs(building.door.x - building.centerX) > EPSILON then
		table.insert(errors, string.format("%s : porte non centrée sur le passage", id))
	end
	if building.door.z ~= building.frontZ then
		table.insert(errors, string.format("%s : porte hors de la façade avant", id))
	end

	-- 4. Intérieur cohérent : point d'apparition dans la pièce, pièce dans le bâtiment.
	if not BuildingRules.contains(interior, building.interiorSpawn.x, building.interiorSpawn.z) then
		table.insert(errors, string.format("%s : point d'apparition hors de l'intérieur", id))
	end
	if interior.maxX - interior.minX < 12 or interior.maxZ - interior.minZ < 10 then
		table.insert(errors, string.format("%s : intérieur trop petit", id))
	end
	if
		not BuildingRules.contains(footprint, interior.minX, interior.minZ)
		or not BuildingRules.contains(footprint, interior.maxX, interior.maxZ)
	then
		table.insert(errors, string.format("%s : intérieur hors de l'emprise", id))
	end
	if building.height < 8 or building.height > 12 then
		table.insert(errors, string.format("%s : hauteur de rez-de-chaussée inhabituelle", id))
	end
	return errors
end

-- Valide toute la configuration des bâtiments accessibles.
function BuildingRules.validateConfig(config: any): { string }
	local errors: { string } = {}
	if #config.buildings < 1 then
		table.insert(errors, "aucun bâtiment accessible")
	end
	local seenId: { [string]: boolean } = {}
	for _, building in config.buildings do
		if seenId[building.id] then
			table.insert(errors, string.format("identifiant de bâtiment dupliqué : %s", tostring(building.id)))
		end
		seenId[building.id] = true
		for _, err in BuildingRules.validateBuilding(building, config) do
			table.insert(errors, err)
		end
	end
	local openings = BuildingRules.getOpenings(config)
	for i = 1, #openings - 1 do
		if openings[i].maxX > openings[i + 1].minX then
			table.insert(
				errors,
				string.format("ouvertures qui se chevauchent : %s / %s", openings[i].id, openings[i + 1].id)
			)
		end
	end
	return errors
end

-- Assemble la configuration complète attendue par les règles à partir de Config.City.
-- Partagée par BuildingInteriorService et les tests, pour tester exactement ce que le service utilise.
function BuildingRules.buildConfig(cityConfig: any): any
	local buildings = cityConfig.Buildings
	return {
		wallThickness = buildings.wallThickness,
		backWallThickness = buildings.backWallThickness,
		plotMargin = buildings.plotMargin,
		sidewalk = buildings.sidewalk,
		barrier = buildings.barrier,
		buildings = buildings.buildings,
		plots = cityConfig.PLOTS,
	}
end

return BuildingRules
