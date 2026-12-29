--!strict
--[[
	RestaurantService (module serveur)
	Ouverture du restaurant sur une parcelle « startup » (refonte holographique) :
	- un ancien joueur (parcelle legacy) garde son restaurant complet déjà ouvert ;
	- un nouveau joueur n'a ni four, ni comptoir, ni présentoir au départ : le service reste
	  fermé (aucun client, aucune invitation, aucun employé au travail) tant que les trois
	  équipements gratuits ne sont pas construits ;
	- dès que le four, le comptoir et le présentoir sont possédés, le service ouvre avec les
	  vrais systèmes du jeu : invitations « Cuisiner » (four) et « Récupérer » (présentoir),
	  bandeau d'état, vitrine de pizzas prêtes et places des clients (comptoir et tables).
	Le service ne décide d'aucun prix ni paiement : OvenService, CustomerService et
	EmployeeService restent seuls juges. Les prompts et leurs connexions ne sont créés qu'une
	fois par parcelle (Lifecycle les nettoie au départ du joueur).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local Common = require(script.Parent:WaitForChild("PlotBuilder"):WaitForChild("Common"))
local CustomerSpots = require(script.Parent:WaitForChild("PlotBuilder"):WaitForChild("CustomerSpots"))
local PlotBuilder = require(script.Parent:WaitForChild("PlotBuilder"))
local CustomerService = require(script.Parent:WaitForChild("CustomerService"))
local OvenService = require(script.Parent:WaitForChild("OvenService"))
local GameState = require(script.Parent:WaitForChild("GameState"))
local Lifecycle = require(script.Parent:WaitForChild("Lifecycle"))
local ConstructionSlotRules = require(script.Parent:WaitForChild("ConstructionSlotRules"))

local RestaurantService = {}

local PLOT_TOP = Common.PLOT_TOP
local SLAB_TOP = PLOT_TOP + 0.3
local OVEN_X = -4.6
local OVEN_Z = -10.0
local DISPLAY_X = 7.8
local DISPLAY_Z = -6.5
local COLOR_PIZZA = Common.COLOR_PIZZA
local COLOR_PEPPERONI = Common.COLOR_PEPPERONI
local COLOR_SIGN = Common.COLOR_SIGN
local COLOR_SIGN_TEXT = Common.COLOR_SIGN_TEXT

-- Crée une invitation standard (mêmes réglages que les invitations de l'ancien four).
local function makePrompt(anchor: BasePart, name: string, actionText: string, objectText: string): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = name
	prompt.ActionText = actionText
	prompt.ObjectText = objectText
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = ServerConfig.OVEN_INTERACT_DISTANCE
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false
	prompt.Parent = anchor
	return prompt
end

-- Crée une pizza du présentoir (même forme que les pizzas de legacy : Base + Pepperoni),
-- masquée tant qu'aucune pizza n'est prête.
local function createDisplayPizza(parent: Instance, index: number, position: Vector3): Model
	local pizza = Instance.new("Model")
	pizza.Name = "PizzaSlot" .. index
	Common.createUprightCylinder(pizza, "Base", 1.05, 0.16, position, COLOR_PIZZA, Enum.Material.SmoothPlastic)
	Common.createUprightCylinder(
		pizza,
		"Pepperoni1",
		0.24,
		0.04,
		position + Vector3.new(-0.25, 0.1, 0.18),
		COLOR_PEPPERONI,
		Enum.Material.SmoothPlastic
	)
	Common.createUprightCylinder(
		pizza,
		"Pepperoni2",
		0.24,
		0.04,
		position + Vector3.new(0.24, 0.1, -0.2),
		COLOR_PEPPERONI,
		Enum.Material.SmoothPlastic
	)
	PlotBuilder.setPizzaVisible(pizza, false)
	pizza.Parent = parent
	return pizza
end

-- Prépare le service une seule fois : invitations, bandeau d'état et vitrine de pizzas.
local function openService(data: GameState.PlotData)
	local ovenModel = data.model:FindFirstChild("Oven")
	local displayModel = data.model:FindFirstChild("Display")
	if not (ovenModel and ovenModel:IsA("Model") and displayModel and displayModel:IsA("Model")) then
		warn(string.format("Restaurant %s : four ou présentoir introuvable", data.owner.Name))
		return
	end
	local ovenBase = ovenModel:FindFirstChild("Base")
	if not (ovenBase and ovenBase:IsA("BasePart")) then
		ovenBase = ovenModel:FindFirstChildWhichIsA("BasePart")
	end
	local displayAnchor = displayModel:FindFirstChild("Rim")
	if not (displayAnchor and displayAnchor:IsA("BasePart")) then
		displayAnchor = displayModel:FindFirstChildWhichIsA("BasePart")
	end
	if not ovenBase or not displayAnchor then
		warn(string.format("Restaurant %s : repères du four ou du présentoir introuvables", data.owner.Name))
		return
	end

	-- 1. Invitation « Cuisiner » sur le four et « Récupérer » sur le présentoir.
	local cookPrompt = makePrompt(ovenBase :: BasePart, "CookPrompt", "Cuisiner", "Pizza")
	local takePrompt = makePrompt(displayAnchor :: BasePart, "TakePrompt", "Récupérer", "Pizza")
	data.cookPrompt = cookPrompt
	data.takePrompt = takePrompt
	data.cookAnchor = ovenBase :: BasePart
	data.takeAnchor = displayAnchor :: BasePart
	Lifecycle.trackPlot(
		data,
		cookPrompt.Triggered:Connect(function(who: Player)
			OvenService.onCookPrompt(data, who)
		end)
	)
	Lifecycle.trackPlot(
		data,
		takePrompt.Triggered:Connect(function(who: Player)
			OvenService.onTakePrompt(data, who)
		end)
	)

	-- 2. Bandeau d'état au-dessus de la bouche du four.
	local statusAnchor = ovenModel:FindFirstChild("Fire")
	if not (statusAnchor and statusAnchor:IsA("BasePart")) then
		statusAnchor = ovenBase
	end
	local statusBillboard = Instance.new("BillboardGui")
	statusBillboard.Name = "Status"
	statusBillboard.Size = UDim2.fromOffset(230, 38)
	statusBillboard.StudsOffset = Vector3.new(0, 3.6, 0)
	statusBillboard.AlwaysOnTop = true
	statusBillboard.MaxDistance = 80
	statusBillboard.Parent = statusAnchor

	local statusLabel = Instance.new("TextLabel")
	statusLabel.Name = "Text"
	statusLabel.Size = UDim2.fromScale(1, 1)
	statusLabel.BackgroundColor3 = COLOR_SIGN
	statusLabel.BackgroundTransparency = 0.12
	statusLabel.BorderSizePixel = 0
	statusLabel.TextColor3 = COLOR_SIGN_TEXT
	statusLabel.Font = Enum.Font.GothamBold
	statusLabel.TextScaled = true
	statusLabel.Text = "Aucune commande en attente"
	statusLabel.Parent = statusBillboard

	local statusCorner = Instance.new("UICorner")
	statusCorner.CornerRadius = UDim.new(0, 8)
	statusCorner.Parent = statusLabel
	data.statusLabel = statusLabel

	-- 3. Vitrine : une pizza par place du présentoir (capacité maximale de l'affichage).
	local readyFolder = Instance.new("Folder")
	readyFolder.Name = "ReadyPizzas"
	readyFolder.Parent = displayModel
	local origin = data.center + Vector3.new(DISPLAY_X, SLAB_TOP, DISPLAY_Z)
	local capacity = Config.getMaxReady(Config.DISPLAY_MAX_LEVEL)
	local pizzas: { Model } = {}
	local perRow = 4
	for index = 1, capacity do
		local row = math.floor((index - 1) / perRow)
		local col = (index - 1) % perRow
		local inRow = math.min(perRow, capacity - row * perRow)
		local x = (col - (inRow - 1) / 2) * 1.12
		local z = if row % 2 == 0 then -0.42 else 0.42
		local pizza = createDisplayPizza(readyFolder, index, origin + Vector3.new(x, 1.62, z))
		table.insert(pizzas, pizza)
	end
	data.pizzas = pizzas
end

-- Synchronise le restaurant avec les constructions possédées de la parcelle : marqueurs des
-- clients, ouverture du service (une seule fois), commandes, places et état du four.
-- Idempotent : appelé à la création de la parcelle et après chaque déblocage d'emplacement.
function RestaurantService.sync(data: GameState.PlotData)
	if data.plotKind == "legacy" then
		data.restaurantOpen = true
		return
	end
	local owned = GameState.getConstructions(data.owner)
	local serviceReady = ConstructionSlotRules.isServiceReady(owned)

	-- 1. Repères d'accueil : comptoir et passage de porte dès qu'ils existent, entrée des
	--    clients seulement quand le service peut réellement ouvrir.
	local changed = CustomerSpots.ensureStartupSpots(data.model, data.center, serviceReady)

	-- 2. Service fermé : aucun client, aucune invitation, aucun état de four.
	if not serviceReady then
		data.restaurantOpen = false
		if changed then
			CustomerService.refreshSpots(data.session)
		end
		OvenService.refreshOven(data)
		return
	end

	-- 3. Service ouvert (une seule fois par parcelle) : invitations, bandeau et présentoir.
	if not data.restaurantOpen then
		data.restaurantOpen = true
		openService(data)
	end

	-- 4. Commandes autorisées, places des clients et état du four (bandeau, invitations,
	--    pizzas prêtes).
	CustomerService.setOrders(data.session, Config.getUnlockedOrders(GameState.getRecipes(data.owner)))
	CustomerService.refreshSpots(data.session)
	OvenService.refreshOven(data)
end

RestaurantService.PLOT_TOP = PLOT_TOP
RestaurantService.SLAB_TOP = SLAB_TOP
RestaurantService.OVEN_X = OVEN_X
RestaurantService.OVEN_Z = OVEN_Z

return RestaurantService
