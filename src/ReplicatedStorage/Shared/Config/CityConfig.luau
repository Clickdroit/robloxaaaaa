--!strict
--[[
	Config.CityConfig
	Paramètres de la ville vivante (PR #34) : circulation, piétons, cycle jour/nuit,
	emplacements des bâtiments accessibles et point d'extension pour la météo future.
	Module pur (aucune API Roblox) : partagé serveur + client et testable hors Studio.

	Les coordonnées sont celles de la ville actuelle (World.model.json, PR #32/#33) :
	- routes : avenue principale z = -23, boulevard sud z = 81, rocade nord z = -96,
	  rues transversales x = -68 et x = 68, rocades latérales x = -138 et x = 138 ;
	- trottoirs : bandes avant/arrière des deux rangées de parcelles, trottoir sud
	  z = 90,5..101,5 et place centrale ;
	- parcelles : grille 2x4 (PlotLayout), centres x = -102/-34/34/102, z = -58/48.
]]

local CityConfig = {}

------------------------------------------------------------------------------
-- Parcelles (miroir de PlotLayout pour les tests de non-chevauchement)
------------------------------------------------------------------------------

-- Emprise d'une parcelle construite (32 x 32) et marges d'extension futures (PR #33).
CityConfig.PLOTS = {
	plotHalf = 16,
	extensionHalfX = 24,
	extensionHalfZ = 26,
	centers = {
		{ x = -102, z = -58 },
		{ x = -34, z = -58 },
		{ x = 34, z = -58 },
		{ x = 102, z = -58 },
		{ x = -102, z = 48 },
		{ x = -34, z = 48 },
		{ x = 34, z = 48 },
		{ x = 102, z = 48 },
	},
}

-- Limites de la zone jouable (périmètre intérieur des barrières invisibles).
CityConfig.WORLD_BOUNDS = {
	minX = -152,
	maxX = 152,
	minZ = -108,
	maxZ = 102,
}

------------------------------------------------------------------------------
-- 1. Circulation (TrafficService)
------------------------------------------------------------------------------

-- Rectangles des chaussées (identiques aux parts du dossier World.Roads).
-- [1] = x minimal, [2] = x maximal, [3] = z minimal, [4] = z maximal.
CityConfig.Traffic = {
	maxVehicles = 8, -- plafond de véhicules simultanés sur le serveur
	defaultSpeed = 20, -- studs par seconde
	minGap = 36, -- distance minimale entre deux véhicules d'un même itinéraire
	defaultRespawnDelay = 8, -- secondes avant réapparition (itinéraire ouvert)
	cornerRadius = 4, -- rayon d'arrondi des virages
	fadeDistance = 10, -- fondu d'apparition/disparition en bout d'itinéraire ouvert
	vehicleHalfWidth = 0.95, -- demi-largeur d'un véhicule (marge de sécurité)
	updateInterval = 1 / 60, -- pas de la boucle client (60 Hz)
	roads = {
		{ id = "north_perimeter", minX = -152, maxX = 152, minZ = -104, maxZ = -88 },
		{ id = "main_avenue", minX = -152, maxX = 152, minZ = -35, maxZ = -11 },
		{ id = "south_boulevard", minX = -152, maxX = 152, minZ = 71, maxZ = 91 },
		{ id = "west_perimeter", minX = -146, maxX = -130, minZ = -104, maxZ = 91 },
		{ id = "east_perimeter", minX = 130, maxX = 146, minZ = -104, maxZ = 91 },
		{ id = "west_cross", minX = -74, maxX = -62, minZ = -104, maxZ = 91 },
		{ id = "east_cross", minX = 62, maxX = 74, minZ = -104, maxZ = 91 },
	},
	intersections = {
		{ id = "nw", x = -138, z = -96, halfX = 8, halfZ = 8 },
		{ id = "ne", x = 138, z = -96, halfX = 8, halfZ = 8 },
		{ id = "se", x = 138, z = 81, halfX = 8, halfZ = 10 },
		{ id = "sw", x = -138, z = 81, halfX = 8, halfZ = 10 },
		{ id = "main_west_cross", x = -68, z = -23, halfX = 6, halfZ = 12 },
		{ id = "main_east_cross", x = 68, z = -23, halfX = 6, halfZ = 12 },
		{ id = "south_west_cross", x = -68, z = 81, halfX = 6, halfZ = 10 },
		{ id = "south_east_cross", x = 68, z = 81, halfX = 6, halfZ = 10 },
	},
	-- Itinéraires (sens de circulation à droite) :
	-- - perimeter : boucle extérieure dans le sens anti-horaire (virages à gauche) ;
	-- - center : boucle intérieure dans le sens horaire (virages à droite) ;
	-- - express : ligne ouverte sur la voie ouest de l'avenue principale (réapparition).
	routes = {
		{
			id = "perimeter",
			kind = "loop",
			speed = 22,
			vehicleCount = 3,
			colorStart = 1,
			waypoints = {
				{ x = 141.5, z = 83.2 }, -- sud-est : boulevard sud -> rocade est
				{ x = 141.5, z = -99.5 }, -- nord-est : rocade est -> rocade nord
				{ x = -141.5, z = -99.5 }, -- nord-ouest : rocade nord -> rocade ouest
				{ x = -141.5, z = 83.2 }, -- sud-ouest : rocade ouest -> boulevard sud
			},
		},
		{
			id = "center",
			kind = "loop",
			speed = 18,
			vehicleCount = 2,
			colorStart = 4,
			waypoints = {
				{ x = 65.5, z = -19.5 }, -- avenue principale -> rue transversale est
				{ x = 65.5, z = 78.8 }, -- rue est -> boulevard sud
				{ x = -65.5, z = 78.8 }, -- boulevard sud -> rue transversale ouest
				{ x = -65.5, z = -19.5 }, -- rue ouest -> avenue principale
			},
		},
		{
			id = "express",
			kind = "line",
			speed = 20,
			vehicleCount = 2,
			respawnDelay = 8,
			colorStart = 6,
			waypoints = {
				{ x = 124, z = -26.5 },
				{ x = -124, z = -26.5 },
			},
		},
	},
	-- Teintes des véhicules (assorties aux voitures garées de la ville).
	colors = {
		{ r = 0.72, g = 0.22, b = 0.20 }, -- rouge brique
		{ r = 0.18, g = 0.36, b = 0.58 }, -- bleu nuit
		{ r = 0.86, g = 0.84, b = 0.78 }, -- blanc cassé
		{ r = 0.20, g = 0.46, b = 0.34 }, -- vert forêt
		{ r = 0.82, g = 0.62, b = 0.18 }, -- jaune taxi
		{ r = 0.42, g = 0.44, b = 0.48 }, -- gris argent
		{ r = 0.52, g = 0.28, b = 0.48 }, -- prune
		{ r = 0.16, g = 0.17, b = 0.20 }, -- noir
	},
}

------------------------------------------------------------------------------
-- 2. Piétons (PedestrianService)
------------------------------------------------------------------------------

local function rect(minX: number, maxX: number, minZ: number, maxZ: number)
	return { minX = minX, maxX = maxX, minZ = minZ, maxZ = maxZ }
end

CityConfig.Pedestrians = {
	maxPedestrians = 12, -- plafond de PNJ de ville
	walkSpeed = 5.5, -- studs par seconde
	bodyHalf = 1.05, -- demi-emprise latérale du PNJ (marge obstacles / trottoirs)
	maxStepSeconds = 0.5, -- dt client maximal avant blocage (anti-téléport)
	maxWaitSeconds = 6, -- attente maximale sur un point d'intérêt
	updateInterval = 1 / 30, -- tic de la boucle d'animation client
	-- Dimensions du rig R6 fin (voir CityModels.buildPedestrian / CityController) :
	-- origine aux pieds, personnage tourné vers -Z.
	rig = {
		armX = 0.81,
		armCenterY = 3.0,
		armPivotY = 3.9,
		legX = 0.31,
		legCenterY = 1.0,
		hipY = 2.0,
		walkFrequency = 8.5,
		legSwing = 0.5,
		armSwing = 0.35,
	},
	-- Zones marchables (trottoirs, passages piétons sur l'avenue centrale, place).
	walkable = {
		-- Trottoirs avant rangée 1 (z = -41,5..-34,5)
		rect(-128, -76, -41.5, -34.5),
		rect(-62, -6, -41.5, -34.5),
		rect(6, 62, -41.5, -34.5),
		rect(76, 128, -41.5, -34.5),
		-- Traversée de l'avenue centrale (aucun véhicule) au niveau du trottoir
		rect(-7, 7, -41.5, -34.5),
		-- Trottoirs avant rangée 2 (z = 64,5..71,5)
		rect(-128, -76, 64.5, 71.5),
		rect(-62, -6, 64.5, 71.5),
		rect(6, 62, 64.5, 71.5),
		rect(76, 128, 64.5, 71.5),
		rect(-7, 7, 64.5, 71.5),
		-- Trottoirs arrière rangée 2 (z = 18..24)
		rect(-62, -6, 18, 24),
		rect(6, 62, 18, 24),
		rect(-7, 7, 18, 24),
		-- Place centrale
		rect(-62, 62, -10.5, 18.5),
		-- Trottoir sud (devant les bâtiments accessibles)
		rect(-152, 152, 90.5, 101.5),
	},
	-- Obstacles fixes (bancs, arbres, lampadaires) : rectangles [x, z, demiX, demiZ].
	obstacles = {
		-- Bancs de la place
		{ -14, 9.5, 2.5, 1.2 },
		{ 14, 9.5, 2.5, 1.2 },
		{ -14, -8, 2.5, 1.2 },
		{ 14, -8, 2.5, 1.2 },
		-- Arbres de la place (x = +/-52, +/-24 ; z = 10 et -3)
		{ -52, 10, 1.8, 1.8 },
		{ -24, 10, 1.8, 1.8 },
		{ 24, 10, 1.8, 1.8 },
		{ 52, 10, 1.8, 1.8 },
		{ -52, -3, 1.8, 1.8 },
		{ -24, -3, 1.8, 1.8 },
		{ 24, -3, 1.8, 1.8 },
		{ 52, -3, 1.8, 1.8 },
		-- Arbres des angles de trottoirs
		{ -125, -38.5, 1.8, 1.8 },
		{ 125, -38.5, 1.8, 1.8 },
		{ -125, 67.5, 1.8, 1.8 },
		{ 125, 67.5, 1.8, 1.8 },
		-- Arbres du trottoir sud
		{ -85, 96, 1.8, 1.8 },
		{ -18, 96, 1.8, 1.8 },
		{ 18.5, 96, 1.8, 1.8 },
		{ 85, 96, 1.8, 1.8 },
		-- Lampadaires (x = +/-16, +/-52, +/-84, +/-120 ; z = -36 et 65)
		{ -120, -36, 0.5, 0.5 },
		{ -84, -36, 0.5, 0.5 },
		{ -52, -36, 0.5, 0.5 },
		{ -16, -36, 0.5, 0.5 },
		{ 16, -36, 0.5, 0.5 },
		{ 52, -36, 0.5, 0.5 },
		{ 84, -36, 0.5, 0.5 },
		{ 120, -36, 0.5, 0.5 },
		{ -120, 65, 0.5, 0.5 },
		{ -84, 65, 0.5, 0.5 },
		{ -52, 65, 0.5, 0.5 },
		{ -16, 65, 0.5, 0.5 },
		{ 16, 65, 0.5, 0.5 },
		{ 52, 65, 0.5, 0.5 },
		{ 84, 65, 0.5, 0.5 },
		{ 120, 65, 0.5, 0.5 },
	},
	-- Itinéraires en boucle sur les trottoirs ; `wait` = arrêt (secondes) au point.
	routes = {
		{
			id = "plaza_ring",
			y = 0.25,
			startFraction = 0.05,
			waypoints = {
				{ x = -10, z = -8, wait = 0 },
				{ x = 10, z = -8, wait = 0 },
				{ x = 10, z = 16, wait = 2.5 },
				{ x = -10, z = 16, wait = 2.5 },
			},
		},
		{
			id = "row1_front_west",
			y = 0.2,
			startFraction = 0.15,
			waypoints = {
				{ x = -121, z = -40.25, wait = 0 },
				{ x = -102, z = -40.25, wait = 3 }, -- devant le terrain 1
				{ x = -79, z = -40.25, wait = 0 },
				{ x = -79, z = -37.85, wait = 0 },
				{ x = -121, z = -37.85, wait = 0 },
			},
		},
		{
			id = "row1_front_center",
			y = 0.2,
			startFraction = 0.4,
			waypoints = {
				{ x = -58, z = -40.25, wait = 0 },
				{ x = -34, z = -40.25, wait = 2.5 }, -- devant le terrain 2
				{ x = 34, z = -40.25, wait = 2.5 }, -- devant le terrain 3
				{ x = 58, z = -40.25, wait = 0 },
				{ x = 58, z = -37.85, wait = 0 },
				{ x = -58, z = -37.85, wait = 0 },
			},
		},
		{
			id = "row1_front_east",
			y = 0.2,
			startFraction = 0.7,
			waypoints = {
				{ x = 121, z = -40.25, wait = 0 },
				{ x = 102, z = -40.25, wait = 3 }, -- devant le terrain 4
				{ x = 79, z = -40.25, wait = 0 },
				{ x = 79, z = -37.85, wait = 0 },
				{ x = 121, z = -37.85, wait = 0 },
			},
		},
		{
			id = "row2_front_west",
			y = 0.2,
			startFraction = 0.2,
			waypoints = {
				{ x = -121, z = 66.7, wait = 0 },
				{ x = -102, z = 66.7, wait = 2.5 }, -- devant le terrain 5
				{ x = -79, z = 66.7, wait = 0 },
				{ x = -79, z = 69.1, wait = 0 },
				{ x = -121, z = 69.1, wait = 0 },
			},
		},
		{
			id = "row2_front_center",
			y = 0.2,
			startFraction = 0.55,
			waypoints = {
				{ x = -58, z = 66.7, wait = 0 },
				{ x = -34, z = 66.7, wait = 2.5 }, -- devant le terrain 6
				{ x = 34, z = 66.7, wait = 2.5 }, -- devant le terrain 7
				{ x = 58, z = 66.7, wait = 0 },
				{ x = 58, z = 69.1, wait = 0 },
				{ x = -58, z = 69.1, wait = 0 },
			},
		},
		{
			id = "row2_front_east",
			y = 0.2,
			startFraction = 0.8,
			waypoints = {
				{ x = 121, z = 66.7, wait = 0 },
				{ x = 102, z = 66.7, wait = 2.5 }, -- devant le terrain 8
				{ x = 79, z = 66.7, wait = 0 },
				{ x = 79, z = 69.1, wait = 0 },
				{ x = 121, z = 69.1, wait = 0 },
			},
		},
		{
			id = "row2_back_center",
			y = 0.2,
			startFraction = 0.3,
			waypoints = {
				{ x = -58, z = 19.3, wait = 0 },
				{ x = 0, z = 19.3, wait = 2 },
				{ x = 58, z = 19.3, wait = 0 },
				{ x = 58, z = 21.7, wait = 0 },
				{ x = -58, z = 21.7, wait = 0 },
			},
		},
		{
			id = "shops_promenade",
			y = 0.2,
			startFraction = 0.1,
			waypoints = {
				{ x = -48, z = 99.9, wait = 0 },
				{ x = -26, z = 99.9, wait = 3.5 }, -- vitrine MERCATO
				{ x = 26, z = 99.9, wait = 3.5 }, -- accueil TOUR HORIZON
				{ x = 78, z = 99.9, wait = 3.5 }, -- hall LES JARDINS
				{ x = 100, z = 99.9, wait = 0 },
				{ x = 100, z = 92.8, wait = 0 },
				{ x = -48, z = 92.8, wait = 0 },
			},
		},
		{
			id = "shops_west",
			y = 0.2,
			startFraction = 0.65,
			waypoints = {
				{ x = -140, z = 99.9, wait = 0 },
				{ x = -115, z = 99.9, wait = 2 },
				{ x = -52, z = 99.9, wait = 0 },
				{ x = -52, z = 92.8, wait = 0 },
				{ x = -140, z = 92.8, wait = 0 },
			},
		},
	},
}

------------------------------------------------------------------------------
-- 3. Cycle jour/nuit (DayNightService)
------------------------------------------------------------------------------

-- Durées en secondes : jour 10 min (matin 2 min + journée 4 min + soir 4 min),
-- nuit 5 min, cycle complet 15 min. Modifiables ici sans toucher aux services.
local DAY_DURATION = 600
local NIGHT_DURATION = 300

-- Images clés du cycle (t en secondes depuis le lever du jour, 0..900).
-- Chaque image décrit l'éclairage complet ; DayNightRules interpole linéairement.
-- La dernière image (t = 900) doit être identique à la première (boucle sans saut).
local KEYFRAMES = {
	{
		t = 0, -- lever du jour (matin)
		clockTime = 6.0,
		brightness = 1.4,
		ambient = { 0.34, 0.30, 0.32 },
		outdoorAmbient = { 0.52, 0.46, 0.44 },
		colorShiftTop = { 1.0, 0.78, 0.58 },
		colorShiftBottom = { 0.42, 0.38, 0.42 },
		atmosphereDensity = 0.34,
		atmosphereOffset = 0.10,
		atmosphereColor = { 0.98, 0.82, 0.68 },
		atmosphereDecay = { 0.78, 0.60, 0.48 },
		atmosphereGlare = 0.35,
		atmosphereHaze = 1.5,
		lampLevel = 0.55,
		interiorLevel = 0.70,
		nightFactor = 0.55,
	},
	{
		t = 120, -- journée (fin du matin)
		clockTime = 8.2,
		brightness = 2.55,
		ambient = { 0.38, 0.36, 0.35 },
		outdoorAmbient = { 0.62, 0.60, 0.57 },
		colorShiftTop = { 1.0, 0.96, 0.88 },
		colorShiftBottom = { 0.55, 0.57, 0.60 },
		atmosphereDensity = 0.24,
		atmosphereOffset = 0.16,
		atmosphereColor = { 0.95, 0.90, 0.83 },
		atmosphereDecay = { 0.86, 0.72, 0.58 },
		atmosphereGlare = 0.20,
		atmosphereHaze = 1.1,
		lampLevel = 0,
		interiorLevel = 0.25,
		nightFactor = 0,
	},
	{
		t = 360, -- début du soir
		clockTime = 17.2,
		brightness = 2.25,
		ambient = { 0.36, 0.32, 0.30 },
		outdoorAmbient = { 0.60, 0.54, 0.48 },
		colorShiftTop = { 1.0, 0.88, 0.72 },
		colorShiftBottom = { 0.50, 0.48, 0.50 },
		atmosphereDensity = 0.28,
		atmosphereOffset = 0.12,
		atmosphereColor = { 0.96, 0.86, 0.72 },
		atmosphereDecay = { 0.86, 0.66, 0.48 },
		atmosphereGlare = 0.30,
		atmosphereHaze = 1.25,
		lampLevel = 0,
		interiorLevel = 0.25,
		nightFactor = 0.10,
	},
	{
		t = 480, -- coucher du soleil
		clockTime = 18.6,
		brightness = 1.35,
		ambient = { 0.30, 0.26, 0.30 },
		outdoorAmbient = { 0.46, 0.40, 0.42 },
		colorShiftTop = { 1.0, 0.66, 0.44 },
		colorShiftBottom = { 0.42, 0.34, 0.44 },
		atmosphereDensity = 0.36,
		atmosphereOffset = 0.08,
		atmosphereColor = { 0.94, 0.72, 0.56 },
		atmosphereDecay = { 0.80, 0.52, 0.40 },
		atmosphereGlare = 0.40,
		atmosphereHaze = 1.50,
		lampLevel = 0.85,
		interiorLevel = 0.80,
		nightFactor = 0.60,
	},
	{
		t = 600, -- nuit
		clockTime = 19.6,
		brightness = 0.62,
		ambient = { 0.17, 0.19, 0.28 },
		outdoorAmbient = { 0.26, 0.29, 0.40 },
		colorShiftTop = { 0.52, 0.60, 0.88 },
		colorShiftBottom = { 0.20, 0.22, 0.34 },
		atmosphereDensity = 0.32,
		atmosphereOffset = 0.20,
		atmosphereColor = { 0.55, 0.62, 0.82 },
		atmosphereDecay = { 0.32, 0.36, 0.56 },
		atmosphereGlare = 0.12,
		atmosphereHaze = 1.15,
		lampLevel = 1,
		interiorLevel = 1,
		nightFactor = 1,
	},
	{
		t = 750, -- milieu de nuit (minuit)
		clockTime = 24.0,
		brightness = 0.48,
		ambient = { 0.12, 0.14, 0.24 },
		outdoorAmbient = { 0.20, 0.23, 0.36 },
		colorShiftTop = { 0.42, 0.50, 0.80 },
		colorShiftBottom = { 0.16, 0.18, 0.30 },
		atmosphereDensity = 0.30,
		atmosphereOffset = 0.22,
		atmosphereColor = { 0.42, 0.48, 0.72 },
		atmosphereDecay = { 0.24, 0.28, 0.48 },
		atmosphereGlare = 0.10,
		atmosphereHaze = 1.05,
		lampLevel = 1,
		interiorLevel = 0.95,
		nightFactor = 1,
	},
	{
		t = 900, -- retour au matin (identique à t = 0)
		clockTime = 30.0,
		brightness = 1.4,
		ambient = { 0.34, 0.30, 0.32 },
		outdoorAmbient = { 0.52, 0.46, 0.44 },
		colorShiftTop = { 1.0, 0.78, 0.58 },
		colorShiftBottom = { 0.42, 0.38, 0.42 },
		atmosphereDensity = 0.34,
		atmosphereOffset = 0.10,
		atmosphereColor = { 0.98, 0.82, 0.68 },
		atmosphereDecay = { 0.78, 0.60, 0.48 },
		atmosphereGlare = 0.35,
		atmosphereHaze = 1.5,
		lampLevel = 0.55,
		interiorLevel = 0.70,
		nightFactor = 0.55,
	},
}

CityConfig.DayNight = {
	dayDuration = DAY_DURATION,
	nightDuration = NIGHT_DURATION,
	cycleDuration = DAY_DURATION + NIGHT_DURATION,
	updateInterval = 0.5, -- cadence de mise à jour serveur (secondes)
	lampThreshold = 0.05, -- niveau minimal pour allumer un lampadaire
	lampBaseBrightness = 0.85,
	-- Périodes : matin 0..120, journée 120..360, soir 360..600, nuit 600..900.
	periods = {
		{ id = "morning", from = 0, to = 120 },
		{ id = "day", from = 120, to = 360 },
		{ id = "evening", from = 360, to = 600 },
		{ id = "night", from = 600, to = 900 },
	},
	keyframes = KEYFRAMES,
	-- Point d'extension pour le futur système météo (aucune météo active ici).
	weather = {
		enabled = false,
		brightnessMin = 0.2,
		brightnessMax = 1.5,
		ambientMin = 0.3,
		ambientMax = 1.5,
		colorMin = 0.4,
		colorMax = 1.6,
		densityMin = 0.05,
		densityMax = 0.75,
		hazeMin = 0.4,
		hazeMax = 3.0,
		lampBoostMax = 0.5,
	},
}

------------------------------------------------------------------------------
-- 4. Bâtiments accessibles (BuildingInteriorService)
------------------------------------------------------------------------------

-- Trois bâtiments de la rangée sud, dont la façade arrière donne sur le trottoir
-- sud (z = 90,5..101,5). La barrière invisible sud est ouverte devant chacun
-- (passage couvert de 12 studs) pour un accès physique sans téléportation.
CityConfig.Buildings = {
	wallThickness = 1.2,
	backWallThickness = 0.8,
	plotMargin = 2, -- marge de sécurité en plus des buffers d'extension des parcelles
	sidewalk = rect(-152, 152, 90.5, 101.5),
	-- Barrière sud existante (World.PerimeterBarriers.SouthBarrier) : x -160..160,
	-- z 102..110, hauteur 120 (centre y = 60).
	barrier = {
		minX = -160,
		maxX = 160,
		minZ = 102,
		maxZ = 110,
		height = 120,
		centerY = 60,
	},
	buildings = {
		{
			id = "mercato",
			kind = "commerce",
			modelName = "Res_S3",
			title = "MERCATO",
			subtitle = "ÉPICERIE DE QUARTIER",
			centerX = -26,
			width = 38,
			depth = 30,
			frontZ = 111,
			height = 9,
			removePart = "GroundFloor",
			passage = { width = 12, startZ = 101.5, endZ = 111.2, height = 9 },
			entry = { x = -26, y = 0.2, z = 100 },
			exitPoint = { x = -26, y = 0.2, z = 94.5 },
			door = { x = -26, z = 111 },
			interiorSpawn = { x = -26, z = 114.5 },
		},
		{
			id = "horizon",
			kind = "office",
			modelName = "Tower_S4",
			title = "TOUR HORIZON",
			subtitle = "BUREAUX · ACCUEIL",
			centerX = 26,
			width = 40,
			depth = 34,
			frontZ = 111,
			height = 10,
			removePart = "Lobby",
			passage = { width = 12, startZ = 101.5, endZ = 111.2, height = 9 },
			entry = { x = 26, y = 0.2, z = 100 },
			exitPoint = { x = 26, y = 0.2, z = 94.5 },
			door = { x = 26, z = 111 },
			interiorSpawn = { x = 26, z = 114.5 },
		},
		{
			id = "jardins",
			kind = "residence",
			modelName = "Res_S5",
			title = "LES JARDINS",
			subtitle = "RÉSIDENCE · HALL D'ENTRÉE",
			centerX = 78,
			width = 38,
			depth = 30,
			frontZ = 111,
			height = 9,
			removePart = "GroundFloor",
			passage = { width = 12, startZ = 101.5, endZ = 111.2, height = 9 },
			entry = { x = 78, y = 0.2, z = 100 },
			exitPoint = { x = 78, y = 0.2, z = 94.5 },
			door = { x = 78, z = 111 },
			interiorSpawn = { x = 78, z = 114.5 },
		},
	},
}

return CityConfig
