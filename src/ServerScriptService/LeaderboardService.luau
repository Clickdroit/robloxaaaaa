--!strict
--[[
	LeaderboardService (module serveur)
	Classement du serveur : « Top Pizzerias » par chiffre d'affaires total et par note moyenne.

	- Garde les statistiques de chaque pizzeria (chiffre d'affaires, somme des étoiles,
	  nombre d'avis). Elles sont enregistrées dans la fiche du joueur par PlayerStore
	  (champs stats) et survivent donc aux reconnexions.
	- Toutes les ServerConfig.LEADERBOARD_REFRESH_SECONDS (10 s), recalcule le classement des
	  parcelles actives du serveur. Le résultat est mis en cache : le panneau SurfaceGui du
	  Workspace (« LeaderboardBoard », créé au démarrage) et l'envoi LeaderboardUpdate ne sont
	  refaits que si le classement a réellement changé ; les nouveaux clients reçoivent le cache.
	- Classement local au serveur uniquement : aucun OrderedDataStore, aucun GetSortedAsync et
	  aucun appel Players:GetNameFromUserIdAsync (les pseudos viennent des joueurs présents).
	- TycoonServer appelle addRevenue à chaque paiement de client et ReviewService appelle
	  addRating quand un visiteur laisse un avis. La note moyenne donne aussi un léger bonus
	  de pourboires (ServerConfig.getReputationMultiplier).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local ServerStorage = game:GetService("ServerStorage")
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local Remotes = Shared:WaitForChild("Remotes")
local LeaderboardUpdate = Remotes:WaitForChild("LeaderboardUpdate") :: RemoteEvent

local BOARD_NAME = "LeaderboardBoard"
local BOARD_POSITION = Vector3.new(0, 5.2, 47.4) -- derrière la zone d'apparition, face aux parcelles
local BOARD_SIZE = Vector3.new(18, 10, 0.6)
local BOARD_CANVAS = Vector2.new(720, 400)

local COLOR_BOARD = Color3.fromRGB(58, 36, 24) -- bois foncé
local COLOR_PANEL = Color3.fromRGB(44, 28, 20)
local COLOR_GOLD = Color3.fromRGB(255, 208, 102)
local COLOR_TEXT = Color3.fromRGB(255, 240, 214)
local COLOR_MUTED = Color3.fromRGB(206, 184, 150)

export type Stats = {
	revenue: number,
	ratingSum: number,
	ratingCount: number,
}

-- Une pizzeria active du serveur, telle que fournie par TycoonServer.
export type Entry = {
	name: string,
	revenue: number,
	ratingSum: number,
	ratingCount: number,
	rebirths: number, -- nombre de Rebirths / Prestige
	ambianceScore: number, -- score d'ambiance 0..1 (propreté, déco, vitesse de service)
}

export type Hooks = {
	getEntries: () -> { Entry },
}

type EntryView = {
	name: string,
	revenue: number,
	average: number, -- note globale (avis + ambiance) arrondie au centième
	ratingCount: number,
	rebirths: number,
	ambianceStars: number, -- note d'ambiance seule (1 à 5)
}

export type BoardPayload = {
	byRevenue: { EntryView },
	byRating: { EntryView },
	byPrestige: { EntryView },
	refreshedAt: number, -- os.time() du dernier changement diffusé
}

local statsByPlayer: { [Player]: Stats } = {}
-- Score d'ambiance courant de chaque joueur (0..1), poussé par TycoonServer.
local ambianceScoreByPlayer: { [Player]: number } = {}
local hooks: Hooks? = nil
local started = false
local emptyPayload = function(): BoardPayload
	return { byRevenue = {}, byRating = {}, byPrestige = {}, refreshedAt = 0 }
end
local lastPayload: BoardPayload = emptyPayload()
local boardLabels: { [string]: TextLabel } = {}

local LeaderboardService = {}

------------------------------------------------------------------------------
-- Statistiques par joueur
------------------------------------------------------------------------------

local function readCount(value: any, max: number): number
	if type(value) == "number" and value >= 0 and value < math.huge then
		return math.min(math.floor(value), max)
	end
	return 0
end

-- Score d'ambiance d'un joueur (0,5 par défaut avant le premier calcul du serveur).
function LeaderboardService.getAmbianceScore(player: Player): number
	local score = ambianceScoreByPlayer[player]
	if type(score) == "number" then
		return math.clamp(score, 0, 1)
	end
	return 0.5
end

-- Pose les attributs lus par le client : note globale, avis, ambiance et bonus de pourboires.
local function refreshRatingAttributes(player: Player)
	local stats = statsByPlayer[player]
	if not stats then
		return
	end
	local score = LeaderboardService.getAmbianceScore(player)
	local ambianceStars = ServerConfig.getAmbianceStars(score)
	local combined = ServerConfig.getCombinedRating(stats.ratingSum, stats.ratingCount, ambianceStars)
	-- Bonus total de pourboires (avis × ambiance) : c'est celui affiché au joueur.
	local totalBonus = ServerConfig.getReputationMultiplier(stats.ratingSum, stats.ratingCount)
			* ServerConfig.getAmbianceTipMultiplier(score)
		- 1
	local ambianceTipBonus = ServerConfig.getAmbianceTipMultiplier(score) - 1
	player:SetAttribute("Rating", math.floor(combined * 10 + 0.5) / 10)
	player:SetAttribute("RatingCount", stats.ratingCount)
	player:SetAttribute("RatingBonus", math.max(0, math.floor(totalBonus * 100 + 0.5)))
	player:SetAttribute("AmbianceStars", math.floor(ambianceStars * 10 + 0.5) / 10)
	player:SetAttribute("AmbianceScore", math.floor(score * 100 + 0.5))
	player:SetAttribute("AmbianceTipBonus", math.floor(ambianceTipBonus * 100 + 0.5))
	-- Chance VIP liée à la note (100 = ×1,00 ; 160 = ×1,60 à partir de 4,5 ★).
	player:SetAttribute("VipBonus", math.floor(ServerConfig.getRatingVipFactor(combined) * 100 + 0.5))
end

-- Charge les statistiques d'un joueur depuis sa fiche PlayerStore.
function LeaderboardService.loadPlayer(player: Player, rawStats: any)
	local stats: Stats = { revenue = 0, ratingSum = 0, ratingCount = 0 }
	if type(rawStats) == "table" then
		stats.revenue = readCount(rawStats.revenue, Config.MAX_MONEY)
		stats.ratingCount = readCount(rawStats.ratingCount, Config.Reviews.maxRatings)
		stats.ratingSum = math.min(readCount(rawStats.ratingSum, Config.Reviews.maxRatings * 5), stats.ratingCount * 5)
	end
	statsByPlayer[player] = stats
	ambianceScoreByPlayer[player] = 0.5
	-- Le guide de démarrage lit cet attribut : une vente déjà sauvegardée ne doit pas être oubliée.
	-- Il est déduit de stats.revenue, rien de nouveau n'est enregistré dans la fiche.
	player:SetAttribute("HasSold", stats.revenue > 0)
	refreshRatingAttributes(player)
end

-- Oublie les statistiques d'un joueur qui quitte la partie (appelé par EconomyService.unloadProfile).
-- Toutes les tables par joueur sont vidées ici : aucune référence à un joueur parti ne reste.
function LeaderboardService.unloadPlayer(player: Player)
	statsByPlayer[player] = nil
	ambianceScoreByPlayer[player] = nil
end

-- Met à jour le score d'ambiance (0..1) du joueur : il influence la note globale et la fiche.
-- Ignoré si le joueur n'a pas de statistiques chargées (évite de recréer une entrée après son départ).
function LeaderboardService.setAmbiance(player: Player, score: number)
	if type(score) ~= "number" or score ~= score then
		return
	end
	if not statsByPlayer[player] then
		return
	end
	ambianceScoreByPlayer[player] = math.clamp(score, 0, 1)
	refreshRatingAttributes(player)
end

-- Copie des statistiques pour la sauvegarde (PlayerStore).
function LeaderboardService.getStatsData(player: Player): Stats
	local stats = statsByPlayer[player]
	if not stats then
		return { revenue = 0, ratingSum = 0, ratingCount = 0 }
	end
	return { revenue = stats.revenue, ratingSum = stats.ratingSum, ratingCount = stats.ratingCount }
end

-- Ajoute un paiement de client au chiffre d'affaires total de la pizzeria.
function LeaderboardService.addRevenue(player: Player, amount: number)
	local stats = statsByPlayer[player]
	if not stats then
		return
	end
	-- `not (amount >= 1)` est vrai pour un nombre negatif, NaN ou infini.
	if type(amount) ~= "number" or not (amount >= 1) or amount >= math.huge then
		return
	end
	local gain = math.floor(amount)
	if gain < 1 then
		return
	end
	stats.revenue = math.min(stats.revenue + gain, Config.MAX_MONEY)
	-- Première vente : le guide de démarrage côté client peut maintenant s'arrêter.
	if player:GetAttribute("HasSold") ~= true then
		player:SetAttribute("HasSold", true)
	end
end

-- Enregistre un avis (1 à 5 étoiles) reçu par la pizzeria du joueur.
function LeaderboardService.addRating(player: Player, stars: number): boolean
	local stats = statsByPlayer[player]
	if not stats then
		return false
	end
	if type(stars) ~= "number" or stars ~= math.floor(stars) or stars < 1 or stars > 5 then
		return false
	end
	if stats.ratingCount >= Config.Reviews.maxRatings then
		return false
	end
	stats.ratingSum = math.min(stats.ratingSum + stars, Config.Reviews.maxRatings * 5)
	stats.ratingCount += 1
	refreshRatingAttributes(player)
	return true
end

-- Multiplicateur de pourboires : avis des visiteurs × ambiance (propreté, déco, vitesse).
function LeaderboardService.getReputationMultiplier(player: Player): number
	local stats = statsByPlayer[player]
	if not stats then
		return 1
	end
	return ServerConfig.getReputationMultiplier(stats.ratingSum, stats.ratingCount)
		* ServerConfig.getAmbianceTipMultiplier(LeaderboardService.getAmbianceScore(player))
end

-- Résumé de la réputation d'une pizzeria : note globale, nombre d'avis, note d'ambiance
-- et bonus de pourboires total (avis + ambiance) en %.
function LeaderboardService.getReputationInfo(player: Player): {
	average: number,
	count: number,
	bonusPercent: number,
	ambianceStars: number,
}
	local stats = statsByPlayer[player]
	if not stats then
		return { average = 0, count = 0, bonusPercent = 0, ambianceStars = 0 }
	end
	local score = LeaderboardService.getAmbianceScore(player)
	local ambianceStars = ServerConfig.getAmbianceStars(score)
	local combined = ServerConfig.getCombinedRating(stats.ratingSum, stats.ratingCount, ambianceStars)
	local multiplier = ServerConfig.getReputationMultiplier(stats.ratingSum, stats.ratingCount)
		* ServerConfig.getAmbianceTipMultiplier(score)
	return {
		average = math.floor(combined * 100 + 0.5) / 100,
		count = stats.ratingCount,
		bonusPercent = math.max(0, math.floor((multiplier - 1) * 100 + 0.5)),
		ambianceStars = math.floor(ambianceStars * 10 + 0.5) / 10,
	}
end

------------------------------------------------------------------------------
-- Calcul du classement
------------------------------------------------------------------------------

-- Note globale d'une entrée : avis des visiteurs + note d'ambiance (propreté, déco, vitesse).
local function entryCombinedRating(entry: Entry): number
	return ServerConfig.getCombinedRating(
		entry.ratingSum,
		entry.ratingCount,
		ServerConfig.getAmbianceStars(math.clamp(entry.ambianceScore, 0, 1))
	)
end

-- Transforme une liste triée d'entrées en lignes d'affichage (top N).
local function makeTop(list: { Entry }): { EntryView }
	local top: { EntryView } = {}
	local limit = math.min(#list, Config.Leaderboard.topCount)
	for index = 1, limit do
		local entry = list[index]
		table.insert(top, {
			name = ServerConfig.shortenName(entry.name),
			revenue = entry.revenue,
			average = math.floor(entryCombinedRating(entry) * 100 + 0.5) / 100,
			ratingCount = entry.ratingCount,
			rebirths = entry.rebirths,
			ambianceStars = math.floor(ServerConfig.getAmbianceStars(entry.ambianceScore) * 10 + 0.5) / 10,
		})
	end
	return top
end

-- Construit le classement courant à partir des pizzerias actives.
local function buildPayload(): BoardPayload
	local currentHooks = hooks
	local entries: { Entry } = {}
	if currentHooks then
		for _, entry in currentHooks.getEntries() do
			table.insert(entries, {
				name = entry.name,
				revenue = entry.revenue,
				ratingSum = entry.ratingSum,
				ratingCount = entry.ratingCount,
				rebirths = math.max(0, math.floor(entry.rebirths or 0)),
				ambianceScore = math.clamp(entry.ambianceScore or 0.5, 0, 1),
			})
		end
	end

	-- 1. Top chiffre d'affaires (départage : plus d'avis, puis pseudo).
	local byRevenue: { Entry } = table.clone(entries)
	table.sort(byRevenue, function(a: Entry, b: Entry)
		if a.revenue ~= b.revenue then
			return a.revenue > b.revenue
		end
		if a.ratingCount ~= b.ratingCount then
			return a.ratingCount > b.ratingCount
		end
		return a.name < b.name
	end)

	-- 2. Top note globale (avis + ambiance ; départage : plus d'avis, chiffre d'affaires, pseudo).
	local byRating: { Entry } = table.clone(entries)
	table.sort(byRating, function(a: Entry, b: Entry)
		local ratingA = entryCombinedRating(a)
		local ratingB = entryCombinedRating(b)
		if ratingA ~= ratingB then
			return ratingA > ratingB
		end
		if a.ratingCount ~= b.ratingCount then
			return a.ratingCount > b.ratingCount
		end
		if a.revenue ~= b.revenue then
			return a.revenue > b.revenue
		end
		return a.name < b.name
	end)

	-- 3. Top Prestige / Rebirths (départage : chiffre d'affaires, puis pseudo).
	local byPrestige: { Entry } = table.clone(entries)
	table.sort(byPrestige, function(a: Entry, b: Entry)
		if a.rebirths ~= b.rebirths then
			return a.rebirths > b.rebirths
		end
		if a.revenue ~= b.revenue then
			return a.revenue > b.revenue
		end
		return a.name < b.name
	end)

	return {
		byRevenue = makeTop(byRevenue),
		byRating = makeTop(byRating),
		byPrestige = makeTop(byPrestige),
		refreshedAt = os.time(),
	}
end

-- Texte d'une note moyenne avec une virgule (4.5 -> "4,5").
local function formatAverage(value: number): string
	local text = string.format("%.1f", value)
	return (string.gsub(text, "%.", ","))
end

-- Remplit les textes du panneau SurfaceGui du Workspace (3 colonnes : CA, note, prestige).
local function updateBoard(payload: BoardPayload)
	for index = 1, Config.Leaderboard.topCount do
		local revenueLabel = boardLabels["RevenueRow" .. index]
		if revenueLabel then
			local entry = payload.byRevenue[index]
			if entry then
				revenueLabel.Text =
					string.format("%d. %s — %s €", index, entry.name, Config.formatMoney(entry.revenue))
			else
				revenueLabel.Text = "—"
			end
		end
		local ratingLabel = boardLabels["RatingRow" .. index]
		if ratingLabel then
			local entry = payload.byRating[index]
			if entry then
				ratingLabel.Text = string.format(
					"%d. %s — ★ %s (%d avis)",
					index,
					entry.name,
					formatAverage(entry.average),
					entry.ratingCount
				)
			else
				ratingLabel.Text = "—"
			end
		end
		local prestigeLabel = boardLabels["PrestigeRow" .. index]
		if prestigeLabel then
			local entry = payload.byPrestige[index]
			if entry then
				prestigeLabel.Text = string.format("%d. %s — ★ %d Rebirth", index, entry.name, entry.rebirths)
			else
				prestigeLabel.Text = "—"
			end
		end
	end
end

------------------------------------------------------------------------------
-- Panneau SurfaceGui dans le Workspace
------------------------------------------------------------------------------

local function createBoardLabel(
	parent: Instance,
	name: string,
	position: UDim2,
	size: UDim2,
	textColor: Color3,
	maxTextSize: number,
	alignment: Enum.TextXAlignment
): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Position = position
	label.Size = size
	label.BackgroundTransparency = 1
	label.Text = ""
	label.TextColor3 = textColor
	label.Font = Enum.Font.BuilderSansBold
	label.TextScaled = true
	label.TextWrapped = true
	label.TextXAlignment = alignment
	label.TextYAlignment = Enum.TextYAlignment.Center
	local limit = Instance.new("UITextSizeConstraint")
	limit.MinTextSize = 8
	limit.MaxTextSize = maxTextSize
	limit.Parent = label
	label.Parent = parent
	return label
end

local function createBoard()
	local existing = Workspace:FindFirstChild(BOARD_NAME)
	if existing then
		existing:Destroy()
	end
	boardLabels = {}

	-- 1. Panneau physique (debout sur le sol, derrière la zone d'apparition).
	local board = Instance.new("Part")
	board.Name = BOARD_NAME
	board.Anchored = true
	board.CanCollide = true
	board.Size = BOARD_SIZE
	board.CFrame = CFrame.new(BOARD_POSITION)
	board.Color = COLOR_BOARD
	board.Material = Enum.Material.WoodPlanks
	board.TopSurface = Enum.SurfaceType.Smooth
	board.BottomSurface = Enum.SurfaceType.Smooth
	board.Parent = Workspace

	-- 2. SurfaceGui sur la face avant (côté zone d'apparition).
	local gui = Instance.new("SurfaceGui")
	gui.Name = "BoardGui"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = BOARD_CANVAS
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	gui.Parent = board

	local background = Instance.new("Frame")
	background.Name = "Background"
	background.Size = UDim2.fromScale(1, 1)
	background.BackgroundColor3 = COLOR_PANEL
	background.BorderSizePixel = 0
	background.Parent = gui

	local stroke = Instance.new("UIStroke")
	stroke.Color = COLOR_GOLD
	stroke.Thickness = 3
	stroke.Transparency = 0.25
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = background

	-- 3. Titre et séparateurs.
	local title = createBoardLabel(
		background,
		"Title",
		UDim2.fromScale(0.03, 0.025),
		UDim2.fromScale(0.94, 0.12),
		COLOR_GOLD,
		34,
		Enum.TextXAlignment.Center
	)
	title.Text = "★ CLASSEMENT DES PIZZERIAS ★"

	local topLine = Instance.new("Frame")
	topLine.Name = "TopLine"
	topLine.Position = UDim2.fromScale(0.03, 0.16)
	topLine.Size = UDim2.fromScale(0.94, 0.008)
	topLine.BackgroundColor3 = COLOR_GOLD
	topLine.BackgroundTransparency = 0.5
	topLine.BorderSizePixel = 0
	topLine.Parent = background

	for _, separatorX in { 0.338, 0.658 } do
		local separator = Instance.new("Frame")
		separator.Name = "ColumnSeparator"
		separator.Position = UDim2.fromScale(separatorX, 0.19)
		separator.Size = UDim2.fromScale(0.004, 0.66)
		separator.BackgroundColor3 = COLOR_GOLD
		separator.BackgroundTransparency = 0.55
		separator.BorderSizePixel = 0
		separator.Parent = background
	end

	-- 4. En-têtes des trois colonnes : chiffre d'affaires, note globale, prestige.
	local columns = {
		{ key = "Revenue", x = 0.03, title = "CHIFFRE D'AFFAIRES" },
		{ key = "Rating", x = 0.35, title = "NOTE GLOBALE" },
		{ key = "Prestige", x = 0.67, title = "PRESTIGE" },
	}
	local columnWidth = 0.30
	for _, column in columns do
		local header = createBoardLabel(
			background,
			column.key .. "Header",
			UDim2.fromScale(column.x, 0.185),
			UDim2.fromScale(columnWidth, 0.065),
			COLOR_GOLD,
			18,
			Enum.TextXAlignment.Left
		)
		header.Text = column.title
	end

	-- 5. Lignes du classement (top 5 par colonne).
	local rowHeight = 0.1
	local rowStep = 0.112
	for index = 1, Config.Leaderboard.topCount do
		local y = 0.265 + (index - 1) * rowStep
		for _, column in columns do
			local row = createBoardLabel(
				background,
				column.key .. "Row" .. index,
				UDim2.fromScale(column.x, y),
				UDim2.fromScale(columnWidth, rowHeight),
				COLOR_TEXT,
				18,
				Enum.TextXAlignment.Left
			)
			row.Text = "—"
			boardLabels[row.Name] = row
		end
	end

	-- 6. Note de bas de panneau.
	local footer = createBoardLabel(
		background,
		"Footer",
		UDim2.fromScale(0.03, 0.87),
		UDim2.fromScale(0.94, 0.095),
		COLOR_MUTED,
		14,
		Enum.TextXAlignment.Center
	)
	footer.Text = string.format(
		"Note globale = avis des visiteurs + propreté, déco et vitesse de service · mis à jour toutes les %d s",
		ServerConfig.LEADERBOARD_REFRESH_SECONDS
	)
end

------------------------------------------------------------------------------
-- Rafraîchissement périodique et envoi aux clients
------------------------------------------------------------------------------

-- Deux lignes du classement affichent-elles exactement les mêmes valeurs ?
local function sameEntryView(a: EntryView, b: EntryView): boolean
	return a.name == b.name
		and a.revenue == b.revenue
		and a.average == b.average
		and a.ratingCount == b.ratingCount
		and a.rebirths == b.rebirths
		and a.ambianceStars == b.ambianceStars
end

-- Deux tops affichent-ils exactement les mêmes lignes ?
local function sameTop(a: { EntryView }, b: { EntryView }): boolean
	if #a ~= #b then
		return false
	end
	for index = 1, #a do
		if not sameEntryView(a[index], b[index]) then
			return false
		end
	end
	return true
end

-- Le nouveau classement est-il identique au cache (sans tenir compte de l'heure) ?
local function samePayload(a: BoardPayload, b: BoardPayload): boolean
	return sameTop(a.byRevenue, b.byRevenue) and sameTop(a.byRating, b.byRating) and sameTop(a.byPrestige, b.byPrestige)
end

-- Recalcule le classement. Le cache lastPayload sert de référence : si rien n'a changé,
-- ni le panneau du Workspace ni les clients ne sont mis à jour (moins de trafic réseau).
function LeaderboardService.refresh()
	local payload = buildPayload()
	if samePayload(payload, lastPayload) then
		return
	end
	lastPayload = payload
	updateBoard(payload)
	LeaderboardUpdate:FireAllClients(payload)
end

-- Envoie le dernier classement calculé à un seul client (réponse à RequestRetentionState).
function LeaderboardService.sendToClient(player: Player)
	if player.Parent == Players then
		LeaderboardUpdate:FireClient(player, lastPayload)
	end
end

-- Dernier classement calculé (sert aussi aux tests).
function LeaderboardService.getBoard(): BoardPayload
	return lastPayload
end

-- Démarre le classement : crée le panneau du Workspace et lance la boucle de 10 secondes.
function LeaderboardService.init(newHooks: Hooks)
	hooks = newHooks
	if started then
		return
	end
	started = true

	createBoard()
	LeaderboardService.refresh()

	task.spawn(function()
		while true do
			task.wait(ServerConfig.LEADERBOARD_REFRESH_SECONDS)
			LeaderboardService.refresh()
		end
	end)
end

return LeaderboardService
