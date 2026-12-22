--!strict
--[[
	ServerLeaderboard (module serveur)
	Classement des pizzerias du serveur :
	- top 5 par chiffre d'affaires total ;
	- top 5 par note moyenne.
	Le classement est recalculé toutes les 10 secondes, affiché sur deux panneaux
	SurfaceGui dans le monde et envoyé au HUD du client (LeaderboardUpdate).
	Le serveur construit le classement à partir de son propre état : rien à falsifier côté client.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = Shared:WaitForChild("Remotes")
local LeaderboardUpdate = Remotes:WaitForChild("LeaderboardUpdate") :: RemoteEvent

export type Entry = {
	userId: number,
	name: string,
	revenue: number,
	ratingAverage: number,
	ratingCount: number,
}

export type Context = {
	getEntries: () -> { Entry },
}

type RevenuePayload = { name: string, amount: number }
type RatingPayload = { name: string, average: number, count: number }

local ServerLeaderboard = {}
local context: Context? = nil

------------------------------------------------------------------------------
-- Panneaux dans le monde (SurfaceGui)
------------------------------------------------------------------------------

local function createBoard(parent: Instance, name: string, position: Vector3): TextLabel
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.Size = Vector3.new(18, 10, 0.6)
	part.CFrame = CFrame.new(position)
	part.Color = Color3.fromRGB(44, 28, 22)
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent

	local gui = Instance.new("SurfaceGui")
	gui.Name = "BoardGui"
	gui.Face = Enum.NormalId.Back -- face tournée vers le point d'apparition (z = 34)
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.2
	gui.Parent = part

	local label = Instance.new("TextLabel")
	label.Name = "BoardText"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Color3.fromRGB(32, 20, 16)
	label.BackgroundTransparency = 0.05
	label.BorderSizePixel = 0
	label.Text = ""
	label.TextColor3 = Color3.fromRGB(255, 238, 206)
	label.Font = Enum.Font.BuilderSansBold
	label.TextSize = 26
	label.TextWrapped = true
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.Parent = gui

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 18)
	padding.PaddingBottom = UDim.new(0, 18)
	padding.PaddingLeft = UDim.new(0, 22)
	padding.PaddingRight = UDim.new(0, 22)
	padding.Parent = label

	return label
end

local function updateBoard(label: TextLabel, title: string, lines: { string }, emptyText: string)
	local body = if #lines > 0 then table.concat(lines, "\n") else emptyText
	label.Text = title .. "\n" .. body
end

local function formatRating(value: number): string
	local text = string.format("%.1f", value)
	return (string.gsub(text, "%.", ","))
end

------------------------------------------------------------------------------
-- Calcul et diffusion du classement
------------------------------------------------------------------------------

local function refresh(revenueLabel: TextLabel, ratingLabel: TextLabel)
	local ctx = context
	if not ctx then
		return
	end
	local entries = ctx.getEntries()

	-- 1. Tri par chiffre d'affaires (puis nom, puis UserId pour un ordre stable).
	local byRevenue: { Entry } = {}
	for _, entry in entries do
		table.insert(byRevenue, entry)
	end
	table.sort(byRevenue, function(a: Entry, b: Entry): boolean
		if a.revenue ~= b.revenue then
			return a.revenue > b.revenue
		end
		local aName = string.lower(a.name)
		local bName = string.lower(b.name)
		if aName ~= bName then
			return aName < bName
		end
		return a.userId < b.userId
	end)

	-- 2. Tri par note moyenne (seulement les parcelles qui ont au moins un avis).
	local byRating: { Entry } = {}
	for _, entry in entries do
		if entry.ratingCount > 0 then
			table.insert(byRating, entry)
		end
	end
	table.sort(byRating, function(a: Entry, b: Entry): boolean
		if a.ratingAverage ~= b.ratingAverage then
			return a.ratingAverage > b.ratingAverage
		end
		if a.ratingCount ~= b.ratingCount then
			return a.ratingCount > b.ratingCount
		end
		local aName = string.lower(a.name)
		local bName = string.lower(b.name)
		if aName ~= bName then
			return aName < bName
		end
		return a.userId < b.userId
	end)

	-- 3. Lignes des panneaux et données pour le HUD.
	local count = Config.SERVER_LEADERBOARD_SIZE
	local revenueLines: { string } = {}
	local ratingLines: { string } = {}
	local revenuePayload: { RevenuePayload } = {}
	local ratingPayload: { RatingPayload } = {}

	for index = 1, math.min(count, #byRevenue) do
		local entry = byRevenue[index]
		table.insert(
			revenueLines,
			string.format("%d. %s — %s €", index, entry.name, Config.formatMoney(entry.revenue))
		)
		table.insert(revenuePayload, { name = entry.name, amount = entry.revenue })
	end

	for index = 1, math.min(count, #byRating) do
		local entry = byRating[index]
		table.insert(
			ratingLines,
			string.format(
				"%d. %s — %s/5 (%d avis)",
				index,
				entry.name,
				formatRating(entry.ratingAverage),
				entry.ratingCount
			)
		)
		table.insert(ratingPayload, {
			name = entry.name,
			average = entry.ratingAverage,
			count = entry.ratingCount,
		})
	end

	updateBoard(revenueLabel, "TOP CHIFFRE D'AFFAIRES", revenueLines, "Aucune pizzeria pour l'instant")
	updateBoard(ratingLabel, "TOP NOTE MOYENNE", ratingLines, "Aucun avis pour l'instant")
	LeaderboardUpdate:FireAllClients({ revenue = revenuePayload, rating = ratingPayload })
end

-- Crée les deux panneaux et lance la boucle de mise à jour (toutes les 10 secondes).
function ServerLeaderboard.start(ctx: Context)
	context = ctx

	local world = Workspace:WaitForChild("World")
	local revenueLabel = createBoard(world, "ServerRevenueBoard", Vector3.new(-24, 5, 26))
	local ratingLabel = createBoard(world, "ServerRatingBoard", Vector3.new(24, 5, 26))

	-- Affichage par défaut avant le premier calcul.
	updateBoard(revenueLabel, "TOP CHIFFRE D'AFFAIRES", {}, "Aucune pizzeria pour l'instant")
	updateBoard(ratingLabel, "TOP NOTE MOYENNE", {}, "Aucun avis pour l'instant")

	task.spawn(function()
		task.wait(1)
		while true do
			refresh(revenueLabel, ratingLabel)
			task.wait(Config.SERVER_LEADERBOARD_REFRESH)
		end
	end)
end

return ServerLeaderboard
