--!strict
--[[
	RestaurantService (module serveur)
	Ouverture du restaurant d'une parcelle « startup » à la fin du chantier :
	- la fin du chantier se déduit des contrats validés (StartupRules.getProgress) : aucune
	  nouvelle donnée sauvegardée n'est nécessaire ;
	- l'ouverture est unique et validée côté serveur par RestaurantRules.checkOpening :
	  une parcelle déjà ouverte n'est jamais rouverte (aucun doublon de repères, d'invitations
	  ni d'employés) ; un ancien joueur (legacy) n'est jamais concerné ;
	- à l'ouverture : pose des repères clients (entrée, comptoir) et rafraîchit la session
	  clients (commandes = recettes débloquées), ajoute les invitations « Cuisiner » sur le
	  four et « Récupérer » sur le présentoir, branche le bandeau d'état du four, remet le
	  Chef (et le Serveur) au niveau sauvegardé s'il est déjà recruté, puis active le four ;
	- le restaurant reste ouvert à la reconnexion : l'état est reconstruit à partir des
	  contrats sauvegardés dès que la parcelle est prête (StartupService.refreshSite).

	Comme tout le reste du tycoon, les interactions restent validées par OvenService
	(propriétaire, restaurant ouvert, distance, anti-spam, ticket exact).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local Config = require(Shared:WaitForChild("Config"))
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local CustomerSpots = require(script.Parent:WaitForChild("PlotBuilder"):WaitForChild("CustomerSpots"))
local CustomerService = require(script.Parent:WaitForChild("CustomerService"))
local EmployeeService = require(script.Parent:WaitForChild("EmployeeService"))
local GameState = require(script.Parent:WaitForChild("GameState"))
local Lifecycle = require(script.Parent:WaitForChild("Lifecycle"))
local OvenService = require(script.Parent:WaitForChild("OvenService"))
local RestaurantRules = require(script.Parent:WaitForChild("RestaurantRules"))
local StartupRules = require(script.Parent:WaitForChild("StartupRules"))

local RestaurantService = {}

local COLOR_STATUS_BG = Color3.fromRGB(38, 26, 20)
local COLOR_STATUS_TEXT = Color3.fromRGB(255, 240, 210)

-- Première pièce BasePart du modèle parmi les noms donnés (sinon la première BasePart).
local function findPart(model: Model, names: { string }): BasePart?
	for _, name in names do
		local child = model:FindFirstChild(name)
		if child and child:IsA("BasePart") then
			return child
		end
	end
	for _, child in model:GetChildren() do
		if child:IsA("BasePart") then
			return child
		end
	end
	return nil
end

-- Bandeau d'état du four (texte écrit par OvenService.refreshOven).
local function createStatusLabel(anchor: BasePart): TextLabel
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Status"
	billboard.Size = UDim2.fromOffset(230, 38)
	billboard.StudsOffset = Vector3.new(0, 3.6, 0)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 80
	billboard.Parent = anchor

	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = COLOR_STATUS_BG
	label.BackgroundTransparency = 0.12
	label.BorderSizePixel = 0
	label.TextColor3 = COLOR_STATUS_TEXT
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.Text = "Aucune commande en attente"
	label.Parent = billboard

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = label

	return label
end

local function makePrompt(anchor: BasePart, name: string, actionText: string): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = name
	prompt.ActionText = actionText
	prompt.ObjectText = "Pizza"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = ServerConfig.OVEN_INTERACT_DISTANCE
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false
	prompt.Parent = anchor
	return prompt
end

-- Pose les repères clients et les invitations four / présentoir d'une parcelle startup ouverte.
-- Ne modifie ni l'argent ni les contrats. Renvoie false si un bâtiment requis manque.
local function attachServiceInteractions(data: GameState.PlotData): boolean
	local ovenModel = data.model:FindFirstChild("Oven")
	local counterModel = data.model:FindFirstChild("Counter")
	local displayModel = data.model:FindFirstChild("Display")
	if
		ovenModel == nil
		or not ovenModel:IsA("Model")
		or counterModel == nil
		or not counterModel:IsA("Model")
		or displayModel == nil
		or not displayModel:IsA("Model")
	then
		warn(string.format("Ouverture impossible pour %s : four, comptoir ou présentoir manquant", data.owner.Name))
		return false
	end
	local cookAnchor = findPart(ovenModel, { "Base", "Mouth" })
	local takeAnchor = findPart(displayModel, { "Rim", "TopFrame", "Base" })
	local statusAnchor = findPart(ovenModel, { "Fire", "Mouth", "Base" })
	if cookAnchor == nil or takeAnchor == nil or statusAnchor == nil then
		warn(
			string.format(
				"Ouverture impossible pour %s : repère du four ou du présentoir introuvable",
				data.owner.Name
			)
		)
		return false
	end

	-- 1. Repères des clients : entrée devant la parcelle, passage de porte de la salle et
	--    place devant le comptoir.
	CustomerSpots.build(data.model, data.center)
	CustomerSpots.addDoorway(data.model, data.center)

	-- 2. Invitation « Cuisiner » sur le four.
	local cookPrompt = makePrompt(cookAnchor, "CookPrompt", "Cuisiner")
	Lifecycle.trackPlot(
		data,
		cookPrompt.Triggered:Connect(function(who: Player)
			OvenService.onCookPrompt(data, who)
		end)
	)

	-- 3. Invitation « Récupérer » sur le présentoir.
	local takePrompt = makePrompt(takeAnchor, "TakePrompt", "Récupérer")
	Lifecycle.trackPlot(
		data,
		takePrompt.Triggered:Connect(function(who: Player)
			OvenService.onTakePrompt(data, who)
		end)
	)

	-- 4. Bandeau d'état du four au-dessus de la bouche.
	local statusLabel = createStatusLabel(statusAnchor)

	data.cookPrompt = cookPrompt
	data.takePrompt = takePrompt
	data.cookAnchor = cookAnchor
	data.takeAnchor = takeAnchor
	data.statusLabel = statusLabel
	return true
end

-- Ouvre le restaurant d'une parcelle startup si tous les contrats sont validés.
-- Idempotent : un second appel (contrat, rafraîchissement, reconnexion) ne recrée rien.
-- Renvoie true uniquement quand l'ouverture vient d'être effectuée.
function RestaurantService.ensureOpen(data: GameState.PlotData): boolean
	local owner = data.owner
	if GameState.plotsByPlayer[owner] ~= data then
		return false
	end
	local state = GameState.getStartup(owner)
	local progress = StartupRules.getProgress(Config.Startup.LIST, state)
	local reason = RestaurantRules.checkOpening({
		plotKind = data.plotKind,
		legacy = state.legacy == true,
		completed = progress.completed,
		opened = data.restaurantOpen,
	})
	if reason ~= nil then
		return false
	end

	-- 1. Éléments physiques du service (repères clients, invitations, bandeau).
	if not attachServiceInteractions(data) then
		return false
	end

	-- 2. Restaurant ouvert : le four et le présentoir redeviennent utilisables.
	data.restaurantOpen = true
	data.shiftStartedAt = os.clock()

	-- 3. Clients : places relues (entrée + comptoir) et commandes = recettes débloquées.
	CustomerService.refreshSpots(data.session)
	CustomerService.setOrders(data.session, Config.getUnlockedOrders(GameState.getRecipes(owner)))

	-- 4. Employés déjà recrutés (Chef offert au contrat open_service, Serveur éventuel) :
	--    leur PNJ est remis au niveau sauvegardé ; un Chef non recruté reste absent.
	local employees = GameState.getEmployees(owner)
	EmployeeService.setEmployeeLevel(data.employeeSession, "chef", employees.chef)
	EmployeeService.setEmployeeLevel(data.employeeSession, "serveur", employees.serveur)

	-- 5. État initial du four (bandeau, invitations) et attributs du propriétaire.
	OvenService.refreshOven(data)
	return true
end

return RestaurantService
