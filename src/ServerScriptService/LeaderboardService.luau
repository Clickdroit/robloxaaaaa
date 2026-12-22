--!strict
--[[
	LeaderboardService (module serveur)
	Classement du serveur : « Top Pizzerias » par chiffre d'affaires total et par note moyenne.

	- Garde les statistiques de chaque pizzeria (chiffre d'affaires, somme des étoiles,
	  nombre d'avis). Elles sont enregistrées dans la fiche du joueur par PlayerStore
	  (champs stats) et survivent donc aux reconnexions.
	- Toutes les Config.Leaderboard.refreshSeconds (10 s), recalcule le classement des
	  parcelles actives du serveur, l'affiche sur le panneau SurfaceGui du Workspace
	  (« LeaderboardBoard », créé au démarrage) et l'envoie aux clients avec LeaderboardUpdate.
	- TycoonServer appelle addRevenue à chaque paiement de client et ReviewService appelle
	  addRating quand un visiteur laisse un avis. La note moyenne donne aussi un léger bonus
	  de pourboires (Config.getReputationMultiplier).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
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
}

export type Hooks = {
	getEntries: () -> { Entry },
}

type EntryView = {
	name: string,
	revenue: number,
	average: number, -- note moyenne arrondie au centième (0 si aucun avis)
	ratingCount: number,
}

export type BoardPayload = {
	byRevenue: { EntryView },
	byRating: { EntryView },
	refreshedAt: number, -- os.time() du calcul
}

local statsByPlayer: { [Player]: Stats } = {}
local hooks: Hooks? = nil
local started = false
local lastPayload: BoardPayload = { byRevenue = {}, byRating = {}, refreshedAt = 0 }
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

-- Pose les attributs lus par le client (note moyenne, nombre d'avis, bonus en %).
local function refreshRatingAttributes(player: Player)
	local stats = statsByPlayer[player]
	if not stats then
		return
	end
	local average = Config.getAverageRating(stats.ratingSum, stats.ratingCount)
	local bonus = Config.getReputationBonus(stats.ratingSum, stats.ratingCount)
	player:SetAttribute("Rating", math.floor(average * 10 + 0.5) / 10)
	player:SetAttribute("RatingCount", stats.ratingCount)
	player:SetAttribute("RatingBonus", math.floor(bonus * 100 + 0.5))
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
	refreshRatingAttributes(player)
end

-- Oublie les statistiques d'un joueur qui quitte la partie.
function LeaderboardService.unloadPlayer(player: Player)
	statsByPlayer[player] = nil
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

-- Multiplicateur de pourboires lié à la réputation de la pizzeria (1 = aucun bonus).
function LeaderboardService.getReputationMultiplier(player: Player): number
	local stats = statsByPlayer[player]
	if not stats then
		return 1
	end
	return Config.getReputationMultiplier(stats.ratingSum, stats.ratingCount)
end

-- Résumé de la réputation d'une pizzeria (note moyenne, nombre d'avis, bonus en %).
function LeaderboardService.getReputationInfo(player: Player): { average: number, count: number, bonusPercent: number }
	local stats = statsByPlayer[player]
	if not stats then
		return { average = 0, count = 0, bonusPercent = 0 }
	end
	return {
		average = math.floor(Config.getAverageRating(stats.ratingSum, stats.ratingCount) * 100 + 0.5) / 100,
		count = stats.ratingCount,
		bonusPercent = math.floor(Config.getReputationBonus(stats.ratingSum, stats.ratingCount) * 100 + 0.5),
	}
end

------------------------------------------------------------------------------
-- Calcul du classement
------------------------------------------------------------------------------

-- Transforme une liste triée d'entrées en lignes d'affichage (top N).
local function makeTop(list: { Entry }): { EntryView }
	local top: { EntryView } = {}
	local limit = math.min(#list, Config.Leaderboard.topCount)
	for index = 1, limit do
		local entry = list[index]
		table.insert(top, {
			name = Config.shortenName(entry.name),
			revenue = entry.revenue,
			average = math.floor(Config.getAverageRating(entry.ratingSum, entry.ratingCount) * 100 + 0.5) / 100,
			ratingCount = entry.ratingCount,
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

	-- 2. Top note moyenne (pizzerias notées uniquement ; départage : plus d'avis, chiffre d'affaires, pseudo).
	local byRating: { Entry } = {}
	for _, entry in entries do
		if entry.ratingCount > 0 then
			table.insert(byRating, entry)
		end
	end
	table.sort(byRating, function(a: Entry, b: Entry)
		local avgA = a.ratingSum / a.ratingCount
		local avgB = b.ratingSum / b.ratingCount
		if avgA ~= avgB then
			return avgA > avgB
		end
		if a.ratingCount ~= b.ratingCount then
			return a.ratingCount > b.ratingCount
		end
		if a.revenue ~= b.revenue then
			return a.revenue > b.revenue
		end
		return a.name < b.name
	end)

	return {
		byRevenue = makeTop(byRevenue),
		byRating = makeTop(byRating),
		refreshedAt = os.time(),
	}
end

-- Texte d'une note moyenne avec une virgule (4.5 -> "4,5").
local function formatAverage(value: number): string
	local text = string.format("%.1f", value)
	return (string.gsub(text, "%.", ","))
end

-- Remplit les textes du panneau SurfaceGui du Workspace.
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

	local middleLine = Instance.new("Frame")
	middleLine.Name = "MiddleLine"
	middleLine.Position = UDim2.fromScale(0.498, 0.19)
	middleLine.Size = UDim2.fromScale(0.004, 0.71)
	middleLine.BackgroundColor3 = COLOR_GOLD
	middleLine.BackgroundTransparency = 0.55
	middleLine.BorderSizePixel = 0
	middleLine.Parent = background

	-- 4. En-têtes des deux colonnes.
	local revenueHeader = createBoardLabel(
		background,
		"RevenueHeader",
		UDim2.fromScale(0.04, 0.185),
		UDim2.fromScale(0.43, 0.065),
		COLOR_GOLD,
		22,
		Enum.TextXAlignment.Left
	)
	revenueHeader.Text = "CHIFFRE D'AFFAIRES"

	local ratingHeader = createBoardLabel(
		background,
		"RatingHeader",
		UDim2.fromScale(0.53, 0.185),
		UDim2.fromScale(0.43, 0.065),
		COLOR_GOLD,
		22,
		Enum.TextXAlignment.Left
	)
	ratingHeader.Text = "NOTE MOYENNE"

	-- 5. Lignes du classement (top 5 par colonne).
	local rowHeight = 0.1
	local rowStep = 0.112
	for index = 1, Config.Leaderboard.topCount do
		local y = 0.265 + (index - 1) * rowStep
		local revenueRow = createBoardLabel(
			background,
			"RevenueRow" .. index,
			UDim2.fromScale(0.04, y),
			UDim2.fromScale(0.43, rowHeight),
			COLOR_TEXT,
			24,
			Enum.TextXAlignment.Left
		)
		revenueRow.Text = "—"
		boardLabels[revenueRow.Name] = revenueRow

		local ratingRow = createBoardLabel(
			background,
			"RatingRow" .. index,
			UDim2.fromScale(0.53, y),
			UDim2.fromScale(0.43, rowHeight),
			COLOR_TEXT,
			24,
			Enum.TextXAlignment.Left
		)
		ratingRow.Text = "—"
		boardLabels[ratingRow.Name] = ratingRow
	end

	-- 6. Note de bas de panneau.
	local footer = createBoardLabel(
		background,
		"Footer",
		UDim2.fromScale(0.03, 0.885),
		UDim2.fromScale(0.94, 0.075),
		COLOR_MUTED,
		16,
		Enum.TextXAlignment.Center
	)
	footer.Text = "Mise à jour toutes les 10 secondes · Les avis des visiteurs donnent un bonus de pourboires"
end

------------------------------------------------------------------------------
-- Rafraîchissement périodique et envoi aux clients
------------------------------------------------------------------------------

-- Recalcule le classement, met à jour le panneau du Workspace et prévient tous les clients.
function LeaderboardService.refresh()
	local payload = buildPayload()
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
			task.wait(Config.Leaderboard.refreshSeconds)
			LeaderboardService.refresh()
		end
	end)
end

return LeaderboardService
