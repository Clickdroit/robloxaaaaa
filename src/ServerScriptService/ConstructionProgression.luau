--!strict
--[[
	ConstructionProgression (module serveur, pur Luau : aucune API Roblox)
	Construction progressive des éléments du chantier : étapes visuelles, ordre d'apparition
	des pièces et déroulé d'une animation de construction.

	Chaque construction du chantier (les 15 éléments du catalogue) est découpée en étapes
	ordonnées (ex. fondation : terrain préparé puis dalle terminée). Chaque étape
	indique son heure de départ (startAt), la durée du fondu de ses pièces (duration) et les
	noms des pièces révélées (parts). Une pièce ajoutée plus tard et non listée apparaît à
	l'étape finale (repli sûr).

	Le module ne touche aucune instance Roblox : ConstructionAnimator applique les étapes aux
	pièces réelles et les tests Lune vérifient l'ordre, les durées, les interruptions et les
	erreurs avec un déroulé simulé (drive). Une construction achetée est acquise dès l'achat,
	indépendamment du déroulé : une animation interrompue ou en erreur ne retire jamais la
	possession, elle est simplement remplacée par l'état final (needsRecovery).
]]

export type StageSpec = {
	id: string, -- identifiant court de l'étape (ex. "prepared", "finished")
	label: string, -- libellé lisible (journal, documentation)
	startAt: number, -- secondes après le début de l'animation (étape 1 : 0)
	duration: number, -- durée du fondu des pièces de l'étape (secondes)
	parts: { string }, -- noms des pièces du modèle révélées à cette étape
}

export type RevealStage = {
	id: string,
	label: string,
	startAt: number,
	duration: number,
	parts: { string }, -- pièces réellement présentes dans le modèle, dans l'ordre de l'étape
}

export type PlaybackStatus = "pending" | "playing" | "done" | "interrupted" | "failed"

export type Playback = {
	constructionId: string,
	stageCount: number, -- nombre d'étapes du plan complet
	revealed: number, -- nombre d'étapes révélées (0 à stageCount)
	status: PlaybackStatus,
	finalized: boolean, -- true dès qu'un état terminal est atteint (terminé, interrompu, échoué)
}

export type DriveHooks = {
	wait: (seconds: number) -> (), -- attend un délai (task.wait côté serveur, simulé en test)
	reveal: (stage: RevealStage, index: number) -> (), -- révèle les pièces de l'étape
	isCancelled: (() -> boolean)?, -- vrai si la parcelle ou l'animation a été abandonnée
	onError: ((stage: RevealStage, index: number, err: any) -> ())?, -- journal d'une erreur d'étape
}

local ConstructionProgression = {}

-- Durée totale maximale acceptée pour une animation (secondes) : les étapes restent brèves
-- pour ne jamais retarder le joueur ni bloquer la parcelle.
ConstructionProgression.MAX_TOTAL_DURATION = 2

-- Étapes visuelles par construction du chantier, dans l'ordre d'apparition.
-- Les noms des pièces correspondent aux modèles construits par PlotBuilder
-- (Foundation et Constructions/Walls, Oven, Counter, Display). Une pièce non listée
-- (décor ajouté plus tard) apparaît à l'étape finale.
local PLANS: { [string]: { StageSpec } } = {
	foundation = {
		{
			id = "prepared",
			label = "Terrain préparé",
			startAt = 0,
			duration = 0.25,
			parts = {
				"FormworkNorth",
				"FormworkSouth",
				"FormworkWest",
				"FormworkEast",
				"CornerNW",
				"CornerNE",
				"CornerSW",
				"CornerSE",
			},
		},
		{
			id = "finished",
			label = "Fondation terminée",
			startAt = 0.35,
			duration = 0.35,
			parts = { "Slab", "EdgeNorth", "EdgeSouth", "EdgeWest", "EdgeEast" },
		},
	},
	walls = {
		{
			id = "back",
			label = "Mur du fond",
			startAt = 0,
			duration = 0.25,
			parts = { "WallNorth", "BaseNorth", "CapNorth", "PilasterNW", "PilasterNE" },
		},
		{
			id = "sides",
			label = "Murs latéraux",
			startAt = 0.35,
			duration = 0.3,
			parts = {
				"WallWest",
				"WallEast",
				"BaseWest",
				"BaseEast",
				"CapWest",
				"CapEast",
				"PilasterSW",
				"PilasterSE",
			},
		},
		{
			id = "front",
			label = "Façade et entrée",
			startAt = 0.75,
			duration = 0.35,
			parts = {
				"WallSouthWest",
				"WallSouthEast",
				"WallSouthLintel",
				"BaseSouthWest",
				"BaseSouthEast",
				"CapSouth",
				"DoorPostWest",
				"DoorPostEast",
				"DoorBeam",
			},
		},
	},
	oven = {
		{
			id = "site",
			label = "Emplacement préparé",
			startAt = 0,
			duration = 0.25,
			parts = { "Plinth", "Hearth", "Firewood1", "Firewood2", "Firewood3" },
		},
		{
			id = "structure",
			label = "Structure du four",
			startAt = 0.35,
			duration = 0.35,
			parts = {
				"Base",
				"BaseBand",
				"Cornice",
				"Dome",
				"Chimney",
				"ChimneyCap",
				"ArchJambWest",
				"ArchJambEast",
				"ArchLintel",
			},
		},
		{
			id = "finished",
			label = "Four terminé",
			startAt = 0.8,
			duration = 0.35,
			parts = { "Mouth", "Fire", "FlameWest", "FlameCenter", "FlameEast" },
		},
	},
	counter = {
		{
			id = "structure",
			label = "Structure",
			startAt = 0,
			duration = 0.25,
			parts = { "ToeKick", "Base" },
		},
		{
			id = "worktop",
			label = "Plan de travail",
			startAt = 0.35,
			duration = 0.3,
			parts = { "Top" },
		},
		{
			id = "finished",
			label = "Finitions et accessoires",
			startAt = 0.75,
			duration = 0.35,
			parts = {
				"CounterRelief1",
				"CounterRelief2",
				"CounterRelief3",
				"CounterRelief4",
				"DoughBoard",
				"DoughBall",
				"RollingPin",
				"SauceJar",
				"FlourBowl",
				"PizzaBox1",
				"PizzaBox2",
				"PizzaBox3",
				"BoxStripe",
				"RegisterBase",
				"RegisterStand",
				"RegisterScreen",
			},
		},
	},
	display = {
		{
			id = "structure",
			label = "Structure",
			startAt = 0,
			duration = 0.25,
			parts = { "ToeKick", "Base", "Rim" },
		},
		{
			id = "case",
			label = "Vitrine",
			startAt = 0.35,
			duration = 0.3,
			parts = { "TopFrame", "CasePostSW", "CasePostSE", "CasePostNW", "CasePostNE", "GlassCase", "Tray" },
		},
		{
			id = "finished",
			label = "Présentation",
			startAt = 0.75,
			duration = 0.35,
			parts = {
				"Pizza1",
				"Pizza2",
				"Pizza3",
				"Pepperoni1A",
				"Pepperoni1B",
				"Pepperoni2A",
				"Pepperoni2B",
				"Pepperoni3A",
				"Pepperoni3B",
				"SignRodWest",
				"SignRodEast",
				"SignBoard",
			},
		},
	},
	windows = {
		{
			id = "frames",
			label = "Cadres et appuis",
			startAt = 0,
			duration = 0.25,
			parts = {
				"FrameWestA",
				"FrameWestB",
				"FrameEastA",
				"FrameEastB",
				"FrameNorthA",
				"FrameNorthB",
				"SillWestA",
				"SillWestB",
				"SillEastA",
				"SillEastB",
				"SillNorthA",
				"SillNorthB",
			},
		},
		{
			id = "finished",
			label = "Vitres posées",
			startAt = 0.35,
			duration = 0.35,
			parts = {
				"GlassWestA",
				"GlassWestB",
				"GlassEastA",
				"GlassEastB",
				"GlassNorthA",
				"GlassNorthB",
			},
		},
	},
	door = {
		{
			id = "frame",
			label = "Cadre de la porte",
			startAt = 0,
			duration = 0.25,
			parts = { "FrameWest", "FrameEast", "FrameTop" },
		},
		{
			id = "finished",
			label = "Battants et tapis",
			startAt = 0.35,
			duration = 0.35,
			parts = { "GlassWest", "GlassEast", "HandleWest", "HandleEast", "WelcomeMat" },
		},
	},
	roof = {
		{
			id = "structure",
			label = "Pentes de toiture",
			startAt = 0,
			duration = 0.25,
			parts = { "RoofSlopeSouth", "RoofSlopeNorth", "RoofRidge" },
		},
		{
			id = "finished",
			label = "Rives et cheminée",
			startAt = 0.35,
			duration = 0.35,
			parts = { "RoofFasciaSouth", "RoofFasciaNorth", "ChimneyStack", "ChimneyCap" },
		},
	},
	tables = {
		{
			id = "structure",
			label = "Pieds et plateaux",
			startAt = 0,
			duration = 0.25,
			parts = { "FootCrossX", "FootCrossZ", "Pedestal", "WoodTop" },
		},
		{
			id = "finished",
			label = "Chaises et couverts",
			startAt = 0.35,
			duration = 0.35,
			parts = {
				"ClothBase",
				"ClothRunner",
				"Plate",
				"ChairNorth",
				"ChairSouth",
				"Cushion",
				"Leg",
				"BackPost1",
				"BackPost2",
				"BackSlat1",
				"BackSlat2",
			},
		},
	},
	lighting = {
		{
			id = "fixtures",
			label = "Suspensions",
			startAt = 0,
			duration = 0.25,
			parts = {
				"LampCordA",
				"LampCordB",
				"LampCordC",
				"LampShadeA",
				"LampShadeB",
				"LampShadeC",
			},
		},
		{
			id = "finished",
			label = "Ampoules allumées",
			startAt = 0.35,
			duration = 0.35,
			parts = { "LampBulbA", "LampBulbB", "LampBulbC" },
		},
	},
	decor = {
		{
			id = "greenery",
			label = "Plantes en pot",
			startAt = 0,
			duration = 0.25,
			parts = { "Pot", "PotRim", "Soil", "Stem", "Leaves1", "Leaves2", "Leaves3", "Leaves4" },
		},
		{
			id = "finished",
			label = "Guirlandes lumineuses",
			startAt = 0.35,
			duration = 0.35,
			parts = { "Bulb1", "Bulb2", "Bulb3", "Bulb4", "Bulb5", "Bulb6", "Wire0", "Wire1" },
		},
	},
	terrace = {
		{
			id = "deck",
			label = "Plateforme et poteaux",
			startAt = 0,
			duration = 0.25,
			parts = {
				"Deck",
				"DeckTrimNorth",
				"DeckTrimSouth",
				"DeckTrimWest",
				"DeckTrimEast",
				"RailPost1",
				"RailPost2",
				"RailPost3",
				"RailPost4",
				"RailPost5",
				"RailPost6",
			},
		},
		{
			id = "finished",
			label = "Garde-corps et tables",
			startAt = 0.35,
			duration = 0.35,
			parts = { "RailTopNorth", "RailTopSouth", "RailTopEast", "RailTopWest", "WoodTop", "ChairSouth" },
		},
	},
	storage = {
		{
			id = "structure",
			label = "Local de stockage",
			startAt = 0,
			duration = 0.25,
			parts = {
				"StorageFloor",
				"PostNW",
				"PostNE",
				"PostSW",
				"PostSE",
				"WallNorth",
				"WallWest",
				"WallEast",
			},
		},
		{
			id = "finished",
			label = "Toit et marchandises",
			startAt = 0.35,
			duration = 0.35,
			parts = {
				"StorageRoof",
				"ShelfNorth",
				"ShelfNorthTop",
				"CrateA",
				"CrateB",
				"CrateC",
				"ShelfBoxA",
				"ShelfBoxB",
				"Barrel",
			},
		},
	},
	proKitchen = {
		{
			id = "structure",
			label = "Local cuisine",
			startAt = 0,
			duration = 0.25,
			parts = {
				"KitchenFloor",
				"PostNW",
				"PostNE",
				"PostSW",
				"PostSE",
				"WallNorth",
				"WallEast",
				"KitchenRoof",
			},
		},
		{
			id = "finished",
			label = "Piano et hotte",
			startAt = 0.35,
			duration = 0.35,
			parts = {
				"Stove",
				"OvenDoor",
				"Burner1",
				"Burner2",
				"Hood",
				"HoodDuct",
				"PrepTable",
				"PrepLegWest",
				"PrepLegEast",
				"Fridge",
				"FridgeHandle",
				"KitchenShelf",
				"Pot1",
				"Pot2",
			},
		},
	},
	diningRoom = {
		{
			id = "structure",
			label = "Salle supplémentaire",
			startAt = 0,
			duration = 0.25,
			parts = {
				"DiningFloor",
				"PostNW",
				"PostNE",
				"PostSW",
				"PostSE",
				"WallNorth",
				"WallSouth",
				"WallWest",
				"DiningRoof",
				"RoofTrim",
			},
		},
		{
			id = "finished",
			label = "Tables et suspension",
			startAt = 0.35,
			duration = 0.35,
			parts = {
				"LampCord",
				"LampShade",
				"LampBulb",
				"WoodTop",
				"Pedestal",
				"Plate",
				"ChairNorth",
				"ChairSouth",
				"Cushion",
				"BackSlat1",
				"BackSlat2",
			},
		},
	},
}

-- Plan complet des étapes d'une construction, ou nil si l'identifiant est inconnu.
function ConstructionProgression.getPlan(id: string): { StageSpec }?
	return PLANS[id]
end

-- Nombre d'étapes d'une construction (nil si l'identifiant est inconnu).
function ConstructionProgression.getStageCount(id: string): number?
	local plan = PLANS[id]
	return if plan then #plan else nil
end

-- Durée totale du plan (fin du fondu de la dernière étape), ou nil si l'identifiant est inconnu.
function ConstructionProgression.getTotalDuration(id: string): number?
	local plan = PLANS[id]
	if plan == nil then
		return nil
	end
	local last = plan[#plan]
	return last.startAt + last.duration
end

-- Étape (1 à N) où apparaît une pièce du modèle. Une pièce non listée dans le plan apparaît
-- à l'étape finale (repli sûr pour un décor ajouté plus tard). nil si la construction est
-- inconnue.
function ConstructionProgression.getStageForPart(id: string, partName: string): number?
	local plan = PLANS[id]
	if plan == nil then
		return nil
	end
	for index, stage in plan do
		for _, name in stage.parts do
			if name == partName then
				return index
			end
		end
	end
	return #plan
end

-- Plan de révélation adapté aux pièces réellement présentes dans le modèle : mêmes étapes et
-- mêmes horaires que le plan complet, avec pour chaque étape la liste ordonnée des pièces
-- fournies (sans doublon). nil si la construction est inconnue.
function ConstructionProgression.buildRevealPlan(id: string, partNames: { string }): { RevealStage }?
	local plan = PLANS[id]
	if plan == nil then
		return nil
	end
	local byStage: { { string } } = {}
	local seen: { [string]: boolean } = {}
	for _, name in partNames do
		if type(name) == "string" and seen[name] ~= true then
			seen[name] = true
			local stageIndex = ConstructionProgression.getStageForPart(id, name) or #plan
			local list = byStage[stageIndex]
			if list == nil then
				list = {}
				byStage[stageIndex] = list
			end
			table.insert(list, name)
		end
	end
	local reveal: { RevealStage } = {}
	for index, stage in plan do
		local parts: { string } = byStage[index] or {}
		reveal[index] = {
			id = stage.id,
			label = stage.label,
			startAt = stage.startAt,
			duration = stage.duration,
			parts = parts,
		}
	end
	return reveal
end

-- Nouveau déroulé d'animation pour une construction (nil si l'identifiant est inconnu).
-- Le déroulé ne stocke aucune possession ni argent : c'est un état purement visuel.
function ConstructionProgression.createPlayback(id: string): Playback?
	local plan = PLANS[id]
	if plan == nil then
		return nil
	end
	return {
		constructionId = id,
		stageCount = #plan,
		revealed = 0,
		status = "pending",
		finalized = false,
	}
end

-- Vrai si le déroulé a atteint un état terminal (terminé, interrompu ou en échec).
function ConstructionProgression.isTerminal(playback: Playback): boolean
	return playback.status ~= "pending" and playback.status ~= "playing"
end

-- Vrai si l'état final doit être réappliqué (animation interrompue ou en échec).
function ConstructionProgression.needsRecovery(playback: Playback): boolean
	return playback.status == "interrupted" or playback.status == "failed"
end

-- Termine l'animation normalement (toutes les étapes ont été révélées). Idempotent :
-- un état terminal déjà atteint n'est jamais écrasé.
function ConstructionProgression.complete(playback: Playback): Playback
	if not playback.finalized then
		playback.status = "done"
		playback.finalized = true
	end
	return playback
end

-- Interrompt l'animation (départ du joueur, parcelle détruite, rafraîchissement annulé).
-- L'état terminal déjà atteint n'est jamais écrasé : une possession acquise le reste.
function ConstructionProgression.interrupt(playback: Playback): Playback
	if not playback.finalized then
		playback.status = "interrupted"
		playback.finalized = true
	end
	return playback
end

-- Marque l'animation en échec (erreur d'une étape ou du rendu). L'appelant réapplique
-- l'état final des pièces : la construction reste acquise et la progression continue.
function ConstructionProgression.fail(playback: Playback): Playback
	if not playback.finalized then
		playback.status = "failed"
		playback.finalized = true
	end
	return playback
end

-- Déroule les étapes dans l'ordre : attend l'heure de chaque étape, puis révèle ses pièces.
-- Bloquant pour l'appelant (à lancer dans task.spawn côté serveur) ; en test, les hooks
-- simulent l'attente et le rendu. S'arrête proprement en cas d'annulation ou d'erreur : le
-- déroulé finit alors "interrupted" ou "failed" (l'appelant réapplique l'état final), il ne
-- reste jamais bloqué indéfiniment.
function ConstructionProgression.drive(playback: Playback, stages: { RevealStage }, hooks: DriveHooks): Playback
	if playback.finalized then
		return playback
	end
	local elapsed = 0
	for index, stage in stages do
		local cancelled = playback.status == "interrupted" or (hooks.isCancelled ~= nil and hooks.isCancelled())
		if cancelled then
			return ConstructionProgression.interrupt(playback)
		end
		local delay = stage.startAt - elapsed
		if delay > 0 then
			local waitOk, waitErr = pcall(hooks.wait, delay)
			if not waitOk then
				if hooks.onError ~= nil then
					pcall(hooks.onError, stage, index, waitErr)
				end
				return ConstructionProgression.fail(playback)
			end
			elapsed = stage.startAt
		end
		if playback.status == "interrupted" or (hooks.isCancelled ~= nil and hooks.isCancelled()) then
			return ConstructionProgression.interrupt(playback)
		end
		playback.status = "playing"
		local revealOk, revealErr = pcall(hooks.reveal, stage, index)
		if not revealOk then
			if hooks.onError ~= nil then
				pcall(hooks.onError, stage, index, revealErr)
			end
			return ConstructionProgression.fail(playback)
		end
		playback.revealed = index
	end
	if playback.status == "interrupted" or (hooks.isCancelled ~= nil and hooks.isCancelled()) then
		return ConstructionProgression.interrupt(playback)
	end
	return ConstructionProgression.complete(playback)
end

return ConstructionProgression
