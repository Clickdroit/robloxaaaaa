--!strict
--[[
	CustomerService (module serveur)
	Gère les clients PNJ d'une parcelle active :
	- apparition devant l'entrée (repère « Entrance » de la parcelle) ;
	- marche avec Humanoid:MoveTo jusqu'au comptoir (Counter.ServiceSpot) ou à une table libre (Terrace) ;
	- BillboardGui au-dessus de la tête : commande (ex. Margherita) et barre de patience ;
	- une fois servi, le client mange quelques secondes puis repart ; si sa patience est écoulée,
	  il repart sans payer.
	- choix de la commande parmi les recettes débloquées de la parcelle (session.orders) ;
	- clients VIP (look doré) et Critique Culinaire (look sombre et doré, paiement ×3
	  décidé par TycoonServer s'il est servi avec assez de patience).
	Ce module ne touche jamais à l'argent ni aux prix : il prévient TycoonServer par des rappels (hooks).

	Optimisations (CPU serveur, mémoire, réseau) :
	- une seule boucle centrale à 10 Hz ; chaque client est mis à jour un tic sur deux (5 Hz effectif),
	  décalé selon la parité de son numéro de ticket. Aucun fil par client (pas de task.spawn par PNJ) ;
	- les PNJ sont poolés par session : le Model (corps, BillboardGui, pizza en main) et l'invitation
	  « Servir » sont réutilisés d'une visite à l'autre au lieu d'être recréés puis détruits ;
	- les animations de membres sont dessinées côté client (Controllers/NpcController) pour les PNJ
	  proches de la caméra : le serveur ne réplique plus les Motor6D.C0 à 20 Hz ;
	- la barre de patience n'est réécrite que par paliers de 2 % (au plus ~2 fois par seconde) ;
	- les HumanoidStateType inutiles sont désactivés côté serveur et côté client (SetStateEnabled
	  ne se réplique pas tout seul) ;
	- tous les PNJ partagent le groupe de collision « Customers » (aucune collision entre PNJ ni avec
	  les joueurs) ; leurs pièces sont des blocs simples, donc déjà en collision « boîte » (la propriété
	  CollisionFidelity ne concerne que les MeshParts et les PartOperations) ;
	- les trajets communs (entrée → place, place → sortie) sont calculés une fois et mis en cache par place ;
	- toutes les références et connexions sont libérées au départ du joueur ou au reset de Prestige.
]]

local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local ServerStorage = game:GetService("ServerStorage")
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local Common = require(script.Parent:WaitForChild("PlotBuilder"):WaitForChild("Common"))

local CustomerService = {}

-- Groupes de collision : les clients ne gênent ni les joueurs ni les autres clients,
-- mais restent posés sur le sol et le décor (groupe par défaut).
local CUSTOMER_GROUP = "Customers"
local PLAYER_GROUP = "Players"

pcall(function()
	PhysicsService:RegisterCollisionGroup(CUSTOMER_GROUP)
end)
pcall(function()
	PhysicsService:RegisterCollisionGroup(PLAYER_GROUP)
end)
PhysicsService:CollisionGroupSetCollidable(CUSTOMER_GROUP, CUSTOMER_GROUP, false)
PhysicsService:CollisionGroupSetCollidable(CUSTOMER_GROUP, PLAYER_GROUP, false)

export type CustomerState = "walking" | "waiting" | "eating" | "leaving"

export type SpotKind = "counter" | "table"

export type Spot = {
	kind: SpotKind,
	marker: BasePart,
	promptParent: BasePart,
	lookTarget: Vector3,
}

type Limb = {
	joint: Motor6D,
	baseC0: CFrame,
}

-- Trajet mis en cache pour une place : points d'approche (entrée → place) et début de sortie
-- (allée / arche). Le dernier point de sortie (la rue) est ajouté au moment du départ.
type Route = {
	approach: { Vector3 },
	exit: { Vector3 },
}

type BillboardParts = {
	billboard: BillboardGui,
	panel: Frame,
	stroke: UIStroke,
	orderLabel: TextLabel,
	stateLabel: TextLabel,
	patienceBar: Frame,
	patienceFill: Frame,
}

-- Pizza tenue en main : créée une seule fois par PNJ, puis cachée/réutilisée à chaque repas.
type HeldPizza = {
	model: Model,
	base: Part,
	parts: { BasePart },
	weld: WeldConstraint,
	attached: boolean,
}

-- Rig R6 d'un client (corps, joints, interface et pizza en main), réutilisé via le pool de la session.
type Rig = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	head: BasePart,
	torso: BasePart,
	leftArm: BasePart,
	rightArm: BasePart,
	leftLeg: BasePart,
	rightLeg: BasePart,
	leftShoulder: Limb,
	rightShoulder: Limb,
	leftHip: Limb,
	rightHip: Limb,
	ui: BillboardParts,
	crown: BasePart?,
	criticParts: { BasePart }?,
	heldPizza: HeldPizza?,
}

-- Invitation « Servir » poolée : sa connexion Triggered est créée une seule fois et lit
-- entry.customer au moment de l'appui (nil quand l'invitation est au repos).
type PromptEntry = {
	prompt: ProximityPrompt,
	customer: Customer?,
	connection: RBXScriptConnection?,
}

export type Customer = {
	ticketId: number,
	order: Config.Order,
	vip: boolean, -- client VIP : couronne dorée et panneau doré
	critic: boolean, -- Critique Culinaire : look sombre et doré, paiement ×3 possible
	state: CustomerState,
	spot: Spot,
	patienceSeconds: number,
	remainingPatience: number,
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	rightArm: BasePart,
	leftShoulder: Limb,
	rightShoulder: Limb,
	leftHip: Limb,
	rightHip: Limb,
	stateLabel: TextLabel,
	patienceBar: Frame,
	patienceFill: Frame,
	prompt: ProximityPrompt?,
	promptConnection: RBXScriptConnection?,
	heldPizza: Model?,
	seated: boolean,
	alive: boolean,
	-- Champs internes : état de la visite en cours (remis à zéro à chaque apparition).
	rig: Rig,
	promptEntry: PromptEntry?,
	route: { Vector3 },
	routeIndex: number,
	walkDeadline: number,
	eatUntil: number,
	nextUpdateAt: number,
	nextBarAt: number,
	lastUpdateAt: number,
	shownFraction: number,
}

export type Hooks = {
	-- Un nouveau client vient d'apparaître devant l'entrée.
	onCustomerSpawned: ((customer: Customer) -> ())?,
	-- Le joueur propriétaire a appuyé sur l'invitation « Servir » du client.
	onServeRequested: ((customer: Customer, player: Player) -> ())?,
	-- Le client a fini de manger (c'est ici que TycoonServer verse le paiement).
	onEatingFinished: ((customer: Customer) -> ())?,
	-- Le client libère sa place : reason vaut "served" ou "timeout".
	onCustomerRemoved: ((customer: Customer, reason: string) -> ())?,
}

export type Session = {
	plotModel: Model,
	center: Vector3,
	hooks: Hooks,
	entrance: BasePart?,
	spots: { Spot },
	customers: { Customer },
	orders: { Config.Order }, -- commandes possibles (recettes débloquées par le propriétaire)
	nextTicketId: number,
	nextSpawnAt: number,
	spawnInterval: number, -- délai courant entre deux clients (ambiance + rush d'ouverture)
	vipChance: number, -- probabilité courante qu'un client soit VIP (ambiance + Soirée VIP)
	alive: boolean,
	-- Champs internes : pool de PNJ, invitations et cache de trajets.
	poolFolder: Folder,
	parkCF: CFrame,
	freeRigs: { Rig },
	freePrompts: { PromptEntry },
	promptEntries: { PromptEntry },
	routes: { [BasePart]: Route },
}

------------------------------------------------------------------------------
-- Couleurs et apparence
------------------------------------------------------------------------------

local COLOR_PANEL = Color3.fromRGB(44, 28, 22)
local COLOR_TEXT = Color3.fromRGB(255, 240, 210)
local COLOR_STATE_TEXT = Color3.fromRGB(232, 204, 172)
local COLOR_BAR_BG = Color3.fromRGB(78, 60, 52)
local COLOR_BAR_GOOD = Color3.fromRGB(110, 214, 110)
local COLOR_BAR_MID = Color3.fromRGB(245, 190, 70)
local COLOR_BAR_LOW = Color3.fromRGB(235, 85, 75)
local COLOR_PIZZA = Color3.fromRGB(240, 150, 50)
local COLOR_PIZZA_TOPPING = Color3.fromRGB(190, 40, 30)
local COLOR_VIP_SHIRT = Color3.fromRGB(236, 190, 58)
local COLOR_VIP_GOLD = Color3.fromRGB(255, 208, 80)
local COLOR_VIP_PANEL = Color3.fromRGB(66, 46, 14)
local COLOR_CRITIC_SUIT = Color3.fromRGB(46, 38, 58)
local COLOR_CRITIC_GOLD = Color3.fromRGB(255, 216, 96)
local COLOR_CRITIC_PANEL = Color3.fromRGB(42, 28, 52)
local COLOR_SKIN = Color3.fromRGB(236, 194, 160)
local COLOR_HAIR = Color3.fromRGB(72, 48, 34)
local COLOR_PANTS = Color3.fromRGB(58, 72, 102)
local SHIRT_COLORS = {
	Color3.fromRGB(196, 76, 58),
	Color3.fromRGB(74, 132, 190),
	Color3.fromRGB(86, 150, 96),
	Color3.fromRGB(214, 150, 64),
	Color3.fromRGB(150, 96, 170),
	Color3.fromRGB(220, 200, 170),
}

-- États du Humanoid inutiles pour un PNJ de pizzeria (le client applique la même liste).
local DISABLED_STATES: { Enum.HumanoidStateType } = {
	Enum.HumanoidStateType.Jumping,
	Enum.HumanoidStateType.Climbing,
	Enum.HumanoidStateType.Swimming,
	Enum.HumanoidStateType.Ragdoll,
	Enum.HumanoidStateType.FallingDown,
	Enum.HumanoidStateType.GettingUp,
	Enum.HumanoidStateType.Seated,
	Enum.HumanoidStateType.PlatformStanding,
	Enum.HumanoidStateType.StrafingNoPhysics,
}

-- Cadence de la boucle centrale et étalement des mises à jour (en secondes).
local TICK_SECONDS = 0.1 -- tic de la boucle centrale (10 Hz)
local CUSTOMER_UPDATE_INTERVAL = 0.2 -- un client est mis à jour un tic sur deux (5 Hz effectif)
local BAR_REFRESH_INTERVAL = 0.5 -- la barre de patience n'est recalculée qu'à cette cadence
local BAR_STEP = 0.02 -- ... et réécrite seulement si elle change d'au moins 2 %

-- Durée maximale pour atteindre un point de passage (en secondes).
local WALK_POINT_TIMEOUT = 10
local ARRIVE_DISTANCE = 1.3

-- Les PNJ en réserve sont garés sous la parcelle, hors du champ de la caméra et sans physique.
local PARK_OFFSET_Y = -40
local PARK_OFFSET_Z = -8

-- Décalage de la pizza dans la paume de la main droite.
local HELD_PIZZA_OFFSET = CFrame.new(0, -1.3, -0.45) * CFrame.Angles(0, 0, math.rad(90))

local EMPTY_ROUTE: { Vector3 } = {}

-- Sessions actives (une par parcelle occupée).
local activeSessions: { Session } = {}

------------------------------------------------------------------------------
-- Repères de la parcelle
------------------------------------------------------------------------------

-- Lit les repères posés par PlotBuilder.CustomerSpots : entrée, comptoir et tables.
local function findSpots(plotModel: Model): (BasePart?, { Spot })
	local spots: { Spot } = {}

	local entranceValue = plotModel:FindFirstChild("Entrance")
	local entrance: BasePart? = nil
	if entranceValue and entranceValue:IsA("BasePart") then
		entrance = entranceValue
	end

	-- 1. Comptoir : le client se tient devant le comptoir et regarde le plateau.
	local counter = plotModel:FindFirstChild("Counter")
	if counter then
		local serviceSpot = counter:FindFirstChild("ServiceSpot")
		local top = counter:FindFirstChild("Top")
		if serviceSpot and serviceSpot:IsA("BasePart") then
			local promptParent: BasePart = serviceSpot
			local lookTarget = serviceSpot.Position - Vector3.new(0, 0, 5)
			if top and top:IsA("BasePart") then
				promptParent = top
				lookTarget = top.Position
			end
			local counterSpot: Spot = {
				kind = "counter",
				marker = serviceSpot,
				promptParent = promptParent,
				lookTarget = lookTarget,
			}
			table.insert(spots, counterSpot)
		end
	end

	-- 2. Tables : une place par repère, dans l'ordre des noms. Les repères sont dans le
	--    dossier « TableSpots » (repli « Terrace » pour une parcelle legacy non reconstruite).
	local markerFolder: Folder? = nil
	local tableSpots = plotModel:FindFirstChild("TableSpots")
	if tableSpots and tableSpots:IsA("Folder") then
		markerFolder = tableSpots
	else
		local legacyFolder = plotModel:FindFirstChild("Terrace")
		if legacyFolder and legacyFolder:IsA("Folder") then
			markerFolder = legacyFolder
		end
	end
	if markerFolder then
		local markers: { BasePart } = {}
		for _, child in markerFolder:GetChildren() do
			if child:IsA("BasePart") then
				table.insert(markers, child)
			end
		end
		table.sort(markers, function(a: BasePart, b: BasePart)
			return a.Name < b.Name
		end)

		for _, marker in markers do
			local promptParent: BasePart = marker
			local lookTarget = marker.Position - Vector3.new(0, 0, 5)
			local tableName = marker:GetAttribute("TableName")
			if type(tableName) == "string" then
				-- Recherche récursive : les tables du chantier sont enfants de leur construction
				-- (Tables, Terrace, DiningRoom), celles de l'ancien jeu à la racine de la parcelle.
				local tableModel = plotModel:FindFirstChild(tableName, true)
				if tableModel then
					local plate = tableModel:FindFirstChild("Plate")
					if plate and plate:IsA("BasePart") then
						promptParent = plate
					end
					local woodTop = tableModel:FindFirstChild("WoodTop")
					if woodTop and woodTop:IsA("BasePart") then
						lookTarget = woodTop.Position
					end
				end
			end
			local tableSpot: Spot = {
				kind = "table",
				marker = marker,
				promptParent = promptParent,
				lookTarget = lookTarget,
			}
			table.insert(spots, tableSpot)
		end
	end

	return entrance, spots
end

------------------------------------------------------------------------------
-- Places libres et comptage (utilisés par l'apparition et par le pool)
------------------------------------------------------------------------------

local function countActive(session: Session): number
	local count = 0
	for _, customer in session.customers do
		if customer.alive and customer.state ~= "leaving" then
			count += 1
		end
	end
	return count
end

-- Nombre maximal de clients simultanés : une place par repère libre (comptoir + tables),
-- plafonné par Config.MAX_CUSTOMERS_PER_PLOT.
local function getMaxCustomers(session: Session): number
	return math.min(#session.spots, Config.MAX_CUSTOMERS_PER_PLOT)
end

local function findFreeSpot(session: Session): Spot?
	for _, spot in session.spots do
		local occupied = false
		for _, customer in session.customers do
			-- On compare les repères (et non les tables Spot) : refreshSpots recrée les tables Spot.
			if customer.alive and customer.spot.marker == spot.marker and customer.state ~= "leaving" then
				occupied = true
				break
			end
		end
		if not occupied then
			return spot
		end
	end
	return nil
end

------------------------------------------------------------------------------
-- Construction du PNJ (rig R6 simple, fait de blocs) et de son interface
------------------------------------------------------------------------------

local function makeBodyPart(model: Model, name: string, size: Vector3, cf: CFrame, color: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = false
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
	part.CollisionGroup = CUSTOMER_GROUP
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = model
	return part
end

-- Joint Motor6D dont le pivot est placé dans le monde (rotation autour de l'épaule ou de la hanche).
local function makeJoint(name: string, part0: BasePart, part1: BasePart, pivotWorld: Vector3): Motor6D
	local pivot = CFrame.new(pivotWorld)
	local joint = Instance.new("Motor6D")
	joint.Name = name
	joint.Part0 = part0
	joint.Part1 = part1
	joint.C0 = part0.CFrame:Inverse() * pivot
	joint.C1 = part1.CFrame:Inverse() * pivot
	joint.Parent = part0
	return joint
end

local function makeLimb(name: string, part0: BasePart, part1: BasePart, pivotWorld: Vector3): Limb
	local joint = makeJoint(name, part0, part1, pivotWorld)
	return { joint = joint, baseC0 = joint.C0 }
end

-- BillboardGui du client (créé une seule fois avec le rig, puis mis à jour à chaque visite).
local function createBillboard(head: BasePart): BillboardParts
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "OrderBillboard"
	billboard.Size = UDim2.fromOffset(176, 56)
	billboard.StudsOffset = Vector3.new(0, 1.9, 0)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 90
	billboard.Parent = head

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.Size = UDim2.fromScale(1, 1)
	panel.BackgroundColor3 = COLOR_PANEL
	panel.BackgroundTransparency = 0.1
	panel.BorderSizePixel = 0
	panel.Parent = billboard
	local panelCorner = Instance.new("UICorner")
	panelCorner.CornerRadius = UDim.new(0, 10)
	panelCorner.Parent = panel

	-- Liseré doré (VIP / Critique) : présent sur chaque panneau du pool, activé si besoin.
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLOR_VIP_GOLD
	stroke.Thickness = 2
	stroke.Transparency = 0.1
	stroke.Enabled = false
	stroke.Parent = panel

	-- Icône « pizza » : petit disque orange avec une garniture rouge.
	local icon = Instance.new("Frame")
	icon.Name = "PizzaIcon"
	icon.Position = UDim2.fromOffset(8, 8)
	icon.Size = UDim2.fromOffset(20, 20)
	icon.BackgroundColor3 = COLOR_PIZZA
	icon.BorderSizePixel = 0
	icon.Parent = panel
	local iconCorner = Instance.new("UICorner")
	iconCorner.CornerRadius = UDim.new(1, 0)
	iconCorner.Parent = icon
	local topping = Instance.new("Frame")
	topping.Name = "Topping"
	topping.AnchorPoint = Vector2.new(0.5, 0.5)
	topping.Position = UDim2.fromScale(0.5, 0.5)
	topping.Size = UDim2.fromScale(0.38, 0.38)
	topping.BackgroundColor3 = COLOR_PIZZA_TOPPING
	topping.BorderSizePixel = 0
	topping.Parent = icon
	local toppingCorner = Instance.new("UICorner")
	toppingCorner.CornerRadius = UDim.new(1, 0)
	toppingCorner.Parent = topping

	local orderLabel = Instance.new("TextLabel")
	orderLabel.Name = "OrderLabel"
	orderLabel.Position = UDim2.fromOffset(34, 5)
	orderLabel.Size = UDim2.new(1, -40, 0, 17)
	orderLabel.BackgroundTransparency = 1
	orderLabel.Text = ""
	orderLabel.TextColor3 = COLOR_TEXT
	orderLabel.Font = Enum.Font.GothamBold
	orderLabel.TextSize = 14
	orderLabel.TextXAlignment = Enum.TextXAlignment.Left
	orderLabel.TextTruncate = Enum.TextTruncate.AtEnd
	orderLabel.Parent = panel

	local stateLabel = Instance.new("TextLabel")
	stateLabel.Name = "StateLabel"
	stateLabel.Position = UDim2.fromOffset(34, 22)
	stateLabel.Size = UDim2.new(1, -40, 0, 13)
	stateLabel.BackgroundTransparency = 1
	stateLabel.Text = "En route…"
	stateLabel.TextColor3 = COLOR_STATE_TEXT
	stateLabel.Font = Enum.Font.Gotham
	stateLabel.TextSize = 11
	stateLabel.TextXAlignment = Enum.TextXAlignment.Left
	stateLabel.Parent = panel

	local patienceBar = Instance.new("Frame")
	patienceBar.Name = "PatienceBar"
	patienceBar.Position = UDim2.new(0, 8, 1, -15)
	patienceBar.Size = UDim2.new(1, -16, 0, 9)
	patienceBar.BackgroundColor3 = COLOR_BAR_BG
	patienceBar.BorderSizePixel = 0
	patienceBar.Parent = panel
	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(1, 0)
	barCorner.Parent = patienceBar

	local patienceFill = Instance.new("Frame")
	patienceFill.Name = "Fill"
	patienceFill.Size = UDim2.fromScale(1, 1)
	patienceFill.BackgroundColor3 = COLOR_BAR_GOOD
	patienceFill.BorderSizePixel = 0
	patienceFill.Parent = patienceBar
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = patienceFill

	return {
		billboard = billboard,
		panel = panel,
		stroke = stroke,
		orderLabel = orderLabel,
		stateLabel = stateLabel,
		patienceBar = patienceBar,
		patienceFill = patienceFill,
	}
end

-- Construit un client R6 neutre (sans apparence ni visite en cours).
-- Avec RigType R6 et HipHeight = 0, le Humanoid pose les pieds au sol (racine à 3 studs du sol).
local function createRig(): Rig
	local model = Instance.new("Model")
	model.Name = "Customer"

	local rootCF = CFrame.new()
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(2, 2, 1)
	root.CFrame = rootCF
	-- La racine garde la collision avec le décor (pour rester sur le sol) mais son groupe
	-- « Customers » ne collisionne ni les joueurs ni les autres clients.
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = true
	root.CanTouch = false
	root.CanQuery = false
	root.CollisionGroup = CUSTOMER_GROUP
	root.TopSurface = Enum.SurfaceType.Smooth
	root.BottomSurface = Enum.SurfaceType.Smooth
	root.Parent = model

	local torso = makeBodyPart(model, "Torso", Vector3.new(2, 2, 1), rootCF, SHIRT_COLORS[1])
	local head = makeBodyPart(model, "Head", Vector3.new(1.5, 1.5, 1.5), rootCF * CFrame.new(0, 1.75, 0), COLOR_SKIN)
	local hair = makeBodyPart(model, "Hair", Vector3.new(1.56, 0.3, 1.56), rootCF * CFrame.new(0, 2.45, 0), COLOR_HAIR)
	local leftArm =
		makeBodyPart(model, "Left Arm", Vector3.new(0.9, 2, 0.9), rootCF * CFrame.new(-1.45, 0, 0), SHIRT_COLORS[1])
	local rightArm =
		makeBodyPart(model, "Right Arm", Vector3.new(0.9, 2, 0.9), rootCF * CFrame.new(1.45, 0, 0), SHIRT_COLORS[1])
	local leftLeg =
		makeBodyPart(model, "Left Leg", Vector3.new(0.9, 2, 0.9), rootCF * CFrame.new(-0.5, -2, 0), COLOR_PANTS)
	local rightLeg =
		makeBodyPart(model, "Right Leg", Vector3.new(0.9, 2, 0.9), rootCF * CFrame.new(0.5, -2, 0), COLOR_PANTS)

	local rootJoint = makeJoint("RootJoint", root, torso, rootCF.Position)
	rootJoint.C0 = CFrame.new()
	rootJoint.C1 = CFrame.new()
	makeJoint("Neck", torso, head, (rootCF * CFrame.new(0, 1.0, 0)).Position)
	makeJoint("HairJoint", head, hair, (rootCF * CFrame.new(0, 2.4, 0)).Position)
	local leftShoulder = makeLimb("Left Shoulder", torso, leftArm, (rootCF * CFrame.new(-1.0, 0.8, 0)).Position)
	local rightShoulder = makeLimb("Right Shoulder", torso, rightArm, (rootCF * CFrame.new(1.0, 0.8, 0)).Position)
	local leftHip = makeLimb("Left Hip", torso, leftLeg, (rootCF * CFrame.new(-0.5, -0.9, 0)).Position)
	local rightHip = makeLimb("Right Hip", torso, rightLeg, (rootCF * CFrame.new(0.5, -0.9, 0)).Position)

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R6
	humanoid.HipHeight = 0
	humanoid.WalkSpeed = ServerConfig.CUSTOMER_WALK_SPEED
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.NameDisplayDistance = 0
	humanoid.HealthDisplayDistance = 0
	humanoid.BreakJointsOnDeath = false
	humanoid.AutoRotate = true
	for _, state in DISABLED_STATES do
		humanoid:SetStateEnabled(state, false)
	end
	humanoid.Parent = model

	model.PrimaryPart = root
	-- Attributs lus par le contrôleur client : état d'animation et décalage de phase.
	model:SetAttribute("Anim", "off")
	model:SetAttribute("AnimSeed", 0)

	return {
		model = model,
		humanoid = humanoid,
		root = root,
		head = head,
		torso = torso,
		leftArm = leftArm,
		rightArm = rightArm,
		leftLeg = leftLeg,
		rightLeg = rightLeg,
		leftShoulder = leftShoulder,
		rightShoulder = rightShoulder,
		leftHip = leftHip,
		rightHip = rightHip,
		ui = createBillboard(head),
		crown = nil,
		criticParts = nil,
		heldPizza = nil,
	}
end

-- Couronne dorée (VIP), créée à la demande puis simplement masquée quand le PNJ redevient normal.
local function ensureCrown(rig: Rig): BasePart
	if rig.crown then
		return rig.crown
	end
	local crownCF = rig.root.CFrame * CFrame.new(0, 2.82, 0)
	local crown = makeBodyPart(rig.model, "Crown", Vector3.new(1.2, 0.34, 1.2), crownCF, COLOR_VIP_GOLD)
	crown.Material = Enum.Material.Neon
	crown.Transparency = 1
	local crownWeld = Instance.new("WeldConstraint")
	crownWeld.Part0 = rig.head
	crownWeld.Part1 = crown
	crownWeld.Parent = crown
	rig.crown = crown
	return crown
end

-- Haut-de-forme doré et nœud papillon doré du Critique Culinaire, créés à la demande.
local function ensureCriticParts(rig: Rig): { BasePart }
	if rig.criticParts then
		return rig.criticParts
	end
	local rootCF = rig.root.CFrame
	local brim = makeBodyPart(
		rig.model,
		"CriticBrim",
		Vector3.new(1.85, 0.14, 1.85),
		rootCF * CFrame.new(0, 2.58, 0),
		COLOR_CRITIC_GOLD
	)
	local hat = makeBodyPart(
		rig.model,
		"CriticHat",
		Vector3.new(1.3, 0.62, 1.3),
		rootCF * CFrame.new(0, 2.95, 0),
		COLOR_CRITIC_SUIT
	)
	local band = makeBodyPart(
		rig.model,
		"CriticBand",
		Vector3.new(1.34, 0.14, 1.34),
		rootCF * CFrame.new(0, 2.72, 0),
		COLOR_CRITIC_GOLD
	)
	local bowTie = makeBodyPart(
		rig.model,
		"CriticBowTie",
		Vector3.new(0.76, 0.22, 0.18),
		rootCF * CFrame.new(0, 0.72, -0.57),
		COLOR_CRITIC_GOLD
	)
	for _, accessory in { brim, hat, band } do
		accessory.Transparency = 1
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = rig.head
		weld.Part1 = accessory
		weld.Parent = accessory
	end
	bowTie.Transparency = 1
	local bowWeld = Instance.new("WeldConstraint")
	bowWeld.Part0 = rig.torso
	bowWeld.Part1 = bowTie
	bowWeld.Parent = bowTie
	local parts: { BasePart } = { brim, hat, band, bowTie }
	rig.criticParts = parts
	return parts
end

-- Applique l'apparence d'une visite (couleur du haut, couronne / costume, panneau et textes).
local function applyAppearance(rig: Rig, shirtColor: Color3, vip: boolean, critic: boolean, order: Config.Order)
	if rig.torso.Color ~= shirtColor then
		rig.torso.Color = shirtColor
		rig.leftArm.Color = shirtColor
		rig.rightArm.Color = shirtColor
	end
	if rig.leftLeg.Color ~= COLOR_PANTS then
		rig.leftLeg.Color = COLOR_PANTS
		rig.rightLeg.Color = COLOR_PANTS
	end

	local crown = rig.crown
	if vip then
		crown = ensureCrown(rig)
	end
	if crown then
		local transparency = if vip then 0 else 1
		if crown.Transparency ~= transparency then
			crown.Transparency = transparency
		end
	end

	local criticParts = rig.criticParts
	if critic then
		criticParts = ensureCriticParts(rig)
	end
	if criticParts then
		local transparency = if critic then 0 else 1
		for _, part in criticParts do
			if part.Transparency ~= transparency then
				part.Transparency = transparency
			end
		end
	end

	local ui = rig.ui
	ui.billboard.Enabled = true
	ui.panel.BackgroundColor3 = if critic then COLOR_CRITIC_PANEL elseif vip then COLOR_VIP_PANEL else COLOR_PANEL
	ui.stroke.Enabled = vip or critic
	if vip or critic then
		ui.stroke.Color = if critic then COLOR_CRITIC_GOLD else COLOR_VIP_GOLD
	end
	ui.orderLabel.Text = if critic
		then "★ Critique · " .. order.name
		elseif vip then "★ VIP · " .. order.name
		else order.name
	ui.stateLabel.Text = "En route…"
	ui.stateLabel.TextColor3 = COLOR_STATE_TEXT
	ui.patienceBar.Visible = true
	ui.patienceFill.Size = UDim2.fromScale(1, 1)
	ui.patienceFill.BackgroundColor3 = COLOR_BAR_GOOD
	-- Le contrôleur client lit cet attribut pour choisir la pose (marche, assis, repas...).
	rig.model:SetAttribute("Anim", "walk")
end

-- Détruit le modèle d'un rig (session détruite ou pool au-delà de la capacité de la parcelle).
local function destroyRig(rig: Rig)
	if rig.model.Parent then
		rig.model:Destroy()
	end
	rig.heldPizza = nil
	rig.crown = nil
	rig.criticParts = nil
end

-- Pizza en main : construite une seule fois pour ce rig, puis masquée et réutilisée.
local function createHeldPizza(rig: Rig): HeldPizza
	local arm = rig.rightArm
	local attachCF = arm.CFrame * HELD_PIZZA_OFFSET

	local model = Instance.new("Model")
	model.Name = "HeldPizza"

	local base = Instance.new("Part")
	base.Name = "Base"
	base.Size = Vector3.new(0.22, 1.15, 1.15)
	base.Shape = Enum.PartType.Cylinder
	base.Color = COLOR_PIZZA
	base.Material = Enum.Material.SmoothPlastic
	base.TopSurface = Enum.SurfaceType.Smooth
	base.BottomSurface = Enum.SurfaceType.Smooth
	base.Anchored = true
	base.CanCollide = false
	base.CanTouch = false
	base.CanQuery = false
	base.Massless = true
	base.CollisionGroup = CUSTOMER_GROUP
	base.CFrame = attachCF
	base.Transparency = 1
	base.Parent = model

	local parts: { BasePart } = { base }
	for index, offset in { Vector3.new(0.14, 0.25, 0.15), Vector3.new(0.14, -0.25, -0.1) } do
		local topping = Instance.new("Part")
		topping.Name = "Topping" .. index
		topping.Size = Vector3.new(0.12, 0.32, 0.32)
		topping.Shape = Enum.PartType.Ball
		topping.Color = COLOR_PIZZA_TOPPING
		topping.Material = Enum.Material.SmoothPlastic
		topping.TopSurface = Enum.SurfaceType.Smooth
		topping.BottomSurface = Enum.SurfaceType.Smooth
		topping.Anchored = false
		topping.CanCollide = false
		topping.CanTouch = false
		topping.CanQuery = false
		topping.Massless = true
		topping.CollisionGroup = CUSTOMER_GROUP
		topping.CFrame = attachCF * CFrame.new(offset)
		topping.Transparency = 1
		topping.Parent = model
		table.insert(parts, topping)
		local weldTopping = Instance.new("WeldConstraint")
		weldTopping.Part0 = base
		weldTopping.Part1 = topping
		weldTopping.Parent = topping
	end

	-- Soudure main → pizza : désactivée tant que la pizza est rangée.
	local weld = Instance.new("WeldConstraint")
	weld.Name = "HandWeld"
	weld.Part0 = arm
	weld.Part1 = base
	weld.Enabled = false
	weld.Parent = base

	model.PrimaryPart = base
	model.Parent = rig.model

	local held: HeldPizza = {
		model = model,
		base = base,
		parts = parts,
		weld = weld,
		attached = false,
	}
	rig.heldPizza = held
	return held
end

-- Sort la pizza de la main du client et la range (masquée, ancrée) dans son modèle.
local function detachHeldPizza(rig: Rig)
	local held = rig.heldPizza
	if not held or not held.attached then
		return
	end
	held.attached = false
	held.weld.Enabled = false
	held.base.Anchored = true
	for _, part in held.parts do
		part.Transparency = 1
	end
end

-- Pose la pizza dans la main droite du client pendant le repas.
local function attachHeldPizza(customer: Customer)
	local rig = customer.rig
	local held: HeldPizza = rig.heldPizza or createHeldPizza(rig)
	rig.heldPizza = held
	if held.attached then
		customer.heldPizza = held.model
		return
	end
	local attachCF = rig.rightArm.CFrame * HELD_PIZZA_OFFSET
	held.weld.Enabled = false
	held.base.Anchored = true
	held.model:PivotTo(attachCF)
	for _, part in held.parts do
		part.Transparency = 0
	end
	held.base.Anchored = false
	held.weld.Enabled = true
	held.attached = true
	customer.heldPizza = held.model
end

-- Prend un rig dans le pool de la session (ou en construit un nouveau) et l'habille pour la visite.
local function acquireRig(
	session: Session,
	ticketId: number,
	spawnCF: CFrame,
	shirtColor: Color3,
	vip: boolean,
	critic: boolean,
	order: Config.Order
): Rig
	local rig: Rig = table.remove(session.freeRigs) or createRig()
	rig.model.Name = "Customer_" .. ticketId
	rig.root.Anchored = true
	if rig.model.Parent ~= session.plotModel then
		rig.model.Parent = session.plotModel
	end
	rig.model:PivotTo(spawnCF)
	rig.humanoid.WalkSpeed = ServerConfig.CUSTOMER_WALK_SPEED
	if rig.humanoid.Health < rig.humanoid.MaxHealth then
		rig.humanoid.Health = rig.humanoid.MaxHealth
	end
	applyAppearance(rig, shirtColor, vip, critic, order)
	rig.model:SetAttribute("AnimSeed", ticketId)
	rig.root.Anchored = false
	return rig
end

-- Rend un rig au pool de la session (garé sous la parcelle) ou le détruit si le pool est plein.
local function releaseRig(session: Session, rig: Rig)
	detachHeldPizza(rig)
	rig.model:SetAttribute("Anim", "off")
	-- Panneau masqué pendant le stationnement : un BillboardGui « AlwaysOnTop » resterait
	-- visible à travers le décor sous la parcelle.
	rig.ui.billboard.Enabled = false
	if not session.alive or #session.freeRigs >= getMaxCustomers(session) then
		destroyRig(rig)
		return
	end
	rig.root.Anchored = true
	rig.model:PivotTo(session.parkCF)
	rig.model.Name = "CustomerPooled"
	rig.model.Parent = session.poolFolder
	table.insert(session.freeRigs, rig)
end

------------------------------------------------------------------------------
-- Barre de patience (mise à jour par paliers pour limiter la réplication)
------------------------------------------------------------------------------

local function refreshPatienceBar(customer: Customer, force: boolean?)
	local fraction = 0
	if customer.patienceSeconds > 0 then
		fraction = math.clamp(customer.remainingPatience / customer.patienceSeconds, 0, 1)
	end
	if not force and math.abs(fraction - customer.shownFraction) < BAR_STEP then
		return
	end
	customer.shownFraction = fraction
	customer.patienceFill.Size = UDim2.fromScale(fraction, 1)
	local color = COLOR_BAR_GOOD
	if fraction <= 0.2 then
		color = COLOR_BAR_LOW
	elseif fraction <= 0.5 then
		color = COLOR_BAR_MID
	end
	if customer.patienceFill.BackgroundColor3 ~= color then
		customer.patienceFill.BackgroundColor3 = color
	end
end

------------------------------------------------------------------------------
-- Invitation « Servir » (poolée) posée sur le comptoir ou la table du client
------------------------------------------------------------------------------

local function removePrompt(session: Session, customer: Customer)
	local entry = customer.promptEntry
	if not entry then
		return
	end
	customer.promptEntry = nil
	customer.prompt = nil
	customer.promptConnection = nil
	entry.customer = nil
	local prompt = entry.prompt
	prompt.Enabled = false
	if session.alive then
		prompt.Parent = session.poolFolder
		table.insert(session.freePrompts, entry)
	end
end

local function createServePrompt(session: Session, customer: Customer)
	if customer.promptEntry then
		return
	end
	local pooled = table.remove(session.freePrompts)
	local entry: PromptEntry
	if pooled then
		entry = pooled
	else
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "ServeCustomerPrompt"
		prompt.ActionText = "Servir"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = ServerConfig.SERVE_DISTANCE
		prompt.RequiresLineOfSight = false
		prompt.Enabled = false
		local newEntry: PromptEntry = { prompt = prompt, customer = nil, connection = nil }
		-- Connexion créée une seule fois : elle lit le client actif rangé dans l'entrée du pool.
		newEntry.connection = prompt.Triggered:Connect(function(player: Player)
			local target = newEntry.customer
			if not target or not target.alive or not session.alive then
				return
			end
			if target.state ~= "waiting" then
				return
			end
			local hook = session.hooks.onServeRequested
			if hook then
				local ok, err = pcall(function(): any?
					hook(target, player)
					return nil
				end)
				if not ok then
					warn("CustomerService : onServeRequested en erreur : " .. tostring(err))
				end
			end
		end)
		table.insert(session.promptEntries, newEntry)
		entry = newEntry
	end
	local prompt = entry.prompt
	entry.customer = customer
	prompt.ObjectText = customer.order.name
	prompt.Enabled = true
	prompt.Parent = customer.spot.promptParent
	customer.prompt = prompt
	customer.promptConnection = entry.connection
	customer.promptEntry = entry
end

------------------------------------------------------------------------------
-- Trajets en cache, déplacement, assise et repas
------------------------------------------------------------------------------

-- Trajet d'une place : calculé une seule fois par repère puis réutilisé par tous les clients.
local function getRoute(session: Session, spot: Spot): Route
	local cached = session.routes[spot.marker]
	if cached then
		return cached
	end
	local cx = session.center.X
	local cz = session.center.Z
	local gateIn = Vector3.new(cx, 0, cz + 12.4)
	local markerPos = spot.marker.Position
	local localX = markerPos.X - cx
	local localZ = markerPos.Z - cz
	local approach: { Vector3 }
	local exit: { Vector3 }

	-- Parcelle startup : le passage de porte (Doorway) mène aux places intérieures
	-- (comptoir et tables de la salle) sans traverser les murs. Les tables des annexes
	-- (salle supplémentaire à gauche) et de la terrasse (à droite devant) sont accessibles
	-- par l'extérieur.
	local doorway = session.plotModel:FindFirstChild("Doorway")
	local interior = localZ < 2.6 and localX > -12.5
	if doorway and doorway:IsA("BasePart") and (spot.kind == "counter" or (spot.kind == "table" and interior)) then
		local door = doorway.Position
		local doorPoint = Vector3.new(door.X, 0, door.Z)
		approach = { gateIn, doorPoint, Vector3.new(markerPos.X, 0, markerPos.Z) }
		exit = { doorPoint, gateIn }
	elseif spot.kind == "table" then
		if localX < -12.5 then
			-- Annexe de gauche : contourner la salle par l'extérieur (côté sud puis ouest).
			local corner = Vector3.new(markerPos.X, 0, cz + 11.0)
			approach = { gateIn, corner, Vector3.new(markerPos.X, 0, markerPos.Z) }
			exit = { corner, gateIn }
		else
			-- Approche : arche → allée à droite des tables → devant la chaise.
			local approachZ = markerPos.Z + 1.7
			local aisle = Vector3.new(cx - 6.2, 0, approachZ + 0.6)
			approach = { gateIn, aisle, Vector3.new(markerPos.X, 0, approachZ) }
			-- Sortie : allée à droite des tables (jamais à travers une autre table) → arche.
			exit = { Vector3.new(cx - 6.2, 0, markerPos.Z + 2.3), gateIn }
		end
	else
		approach = { gateIn, Vector3.new(markerPos.X, 0, markerPos.Z) }
		exit = { gateIn }
	end
	local route: Route = { approach = approach, exit = exit }
	session.routes[spot.marker] = route
	return route
end

-- Demande au Humanoid d'aller au point courant du trajet (horizontale uniquement).
local function moveToRoutePoint(customer: Customer, now: number)
	local point = customer.route[customer.routeIndex]
	local root = customer.root
	customer.walkDeadline = now + WALK_POINT_TIMEOUT
	customer.humanoid:MoveTo(Vector3.new(point.X, root.Position.Y, point.Z))
end

-- Démarre un trajet : la liste de points vient du cache et n'est jamais modifiée.
local function startRoute(customer: Customer, route: { Vector3 }, now: number)
	customer.route = route
	customer.routeIndex = 1
	moveToRoutePoint(customer, now)
end

-- Tourne le client debout vers son point d'intérêt (comptoir ou table).
local function faceCustomer(customer: Customer)
	local root = customer.root
	local pos = root.Position
	local look = customer.spot.lookTarget
	local flatLook = Vector3.new(look.X, pos.Y, look.Z)
	if (flatLook - pos).Magnitude < 0.05 then
		return
	end
	customer.model:PivotTo(CFrame.lookAt(pos, flatLook))
end

-- Assoit le client sur la chaise : la racine est ancrée au centre du torse assis.
local function sitCustomer(customer: Customer)
	local seatPos = customer.spot.marker.Position
	local look = customer.spot.lookTarget
	local flatLook = Vector3.new(look.X, seatPos.Y, look.Z)
	local facing = if (flatLook - seatPos).Magnitude > 0.05 then flatLook else seatPos - Vector3.new(0, 0, 5)
	customer.seated = true
	customer.humanoid.WalkSpeed = 0
	customer.root.Anchored = true
	customer.model:PivotTo(CFrame.lookAt(seatPos, facing))
end

-- Remet le client debout devant sa chaise, prêt à repartir.
local function standUpCustomer(session: Session, customer: Customer)
	if not customer.seated then
		return
	end
	customer.seated = false
	local marker = customer.spot.marker
	local groundY = session.center.Y + Common.PLOT_TOP
	local standCF = CFrame.new(marker.Position.X, groundY + 3, marker.Position.Z + 1.9)
	customer.root.Anchored = false
	customer.model:PivotTo(standCF)
	customer.humanoid.WalkSpeed = ServerConfig.CUSTOMER_WALK_SPEED
end

-- Retire le client de la session et rend son rig au pool (ou le détruit).
local function removeCustomer(session: Session, customer: Customer)
	if not customer.alive then
		return
	end
	customer.alive = false
	removePrompt(session, customer)
	local index = table.find(session.customers, customer)
	if index then
		table.remove(session.customers, index)
	end
	releaseRig(session, customer.rig)
end

-- Le client a atteint sa place : il s'assoit (table) ou se tourne vers le comptoir, puis attend.
local function finishApproach(session: Session, customer: Customer)
	if customer.spot.kind == "table" then
		sitCustomer(customer)
	else
		faceCustomer(customer)
	end
	customer.state = "waiting"
	customer.stateLabel.Text = if customer.critic then "×3 si servi vite !" else "J'attends…"
	customer.model:SetAttribute("Anim", if customer.seated then "seated" else "idle")
	createServePrompt(session, customer)
end

-- Début du départ (client servi ou patience écoulée) : libère la place tout de suite.
local function beginLeaving(session: Session, customer: Customer, reason: string)
	if customer.state == "leaving" or not customer.alive then
		return
	end
	customer.state = "leaving"
	removePrompt(session, customer)
	customer.model:SetAttribute("Anim", "walk")

	if reason == "served" then
		customer.stateLabel.Text = "Merci !"
		customer.patienceBar.Visible = false
	else
		customer.stateLabel.Text = "Trop tard !"
		customer.stateLabel.TextColor3 = COLOR_BAR_LOW
		refreshPatienceBar(customer, true)
	end

	if reason ~= "player_left" then
		local hook = session.hooks.onCustomerRemoved
		if hook then
			local ok, err = pcall(function(): any?
				hook(customer, reason)
				return nil
			end)
			if not ok then
				warn("CustomerService : onCustomerRemoved en erreur : " .. tostring(err))
			end
		end
	end

	if not session.alive or not customer.alive then
		removeCustomer(session, customer)
		return
	end

	-- Un client à une table se lève d'abord, puis rejoint toujours l'allée à droite des tables
	-- (même s'il n'était pas encore assis) pour ne jamais traverser une autre table.
	if customer.seated then
		standUpCustomer(session, customer)
	end
	local cachedExit = getRoute(session, customer.spot).exit
	local exitRoute = table.clone(cachedExit)
	local cx = session.center.X
	local cz = session.center.Z
	local exitX = cx + (math.random() - 0.5) * 3
	table.insert(exitRoute, Vector3.new(exitX, 0, cz + 20.5))
	startRoute(customer, exitRoute, os.clock())
end

-- Avance la marche vers la place du client (un point de passage à la fois).
local function advanceWalking(session: Session, customer: Customer, now: number)
	local point = customer.route[customer.routeIndex]
	local offset = customer.root.Position - point
	if Vector3.new(offset.X, 0, offset.Z).Magnitude <= ARRIVE_DISTANCE then
		customer.routeIndex += 1
		if customer.routeIndex > #customer.route then
			finishApproach(session, customer)
		else
			moveToRoutePoint(customer, now)
		end
		return
	end
	if now >= customer.walkDeadline then
		-- Bloqué en route : le client abandonne.
		beginLeaving(session, customer, "timeout")
	end
end

-- Avance la sortie du client (place → allée → arche → rue), puis le retire.
local function advanceLeaving(session: Session, customer: Customer, now: number)
	if not session.alive then
		removeCustomer(session, customer)
		return
	end
	local point = customer.route[customer.routeIndex]
	local offset = customer.root.Position - point
	if Vector3.new(offset.X, 0, offset.Z).Magnitude <= ARRIVE_DISTANCE then
		customer.routeIndex += 1
		if customer.routeIndex > #customer.route then
			removeCustomer(session, customer)
		else
			moveToRoutePoint(customer, now)
		end
		return
	end
	if now >= customer.walkDeadline then
		-- Bloqué en sortant : on libère la place sans attendre.
		removeCustomer(session, customer)
	end
end

-- Fil d'un client servi : il mange, prévient TycoonServer (paiement), puis repart.
local function finishEating(session: Session, customer: Customer)
	local hook = session.hooks.onEatingFinished
	if hook then
		local ok, err = pcall(function(): any?
			hook(customer)
			return nil
		end)
		if not ok then
			warn("CustomerService : onEatingFinished en erreur : " .. tostring(err))
		end
	end
	if not customer.alive or not session.alive then
		return
	end
	beginLeaving(session, customer, "served")
end

------------------------------------------------------------------------------
-- Apparition
------------------------------------------------------------------------------

-- Fait apparaître un client devant l'entrée et lui choisit une place libre (comptoir ou table).
-- critic = true force un Critique Culinaire (look spécial, pas de tirage VIP).
local function spawnCustomer(session: Session, order: Config.Order, critic: boolean?): Customer?
	if not session.alive then
		return nil
	end
	local entrance = session.entrance
	if not entrance then
		return nil
	end
	if countActive(session) >= getMaxCustomers(session) then
		return nil
	end
	local spot = findFreeSpot(session)
	if not spot then
		return nil
	end

	session.nextTicketId += 1
	local ticketId = session.nextTicketId
	local now = os.clock()

	-- Départ devant l'entrée, sur le sol de la rue (racine à 3 studs du sol).
	local jitterX = (math.random() - 0.5) * 2.4
	local jitterZ = math.random() * 0.8
	local spawnPosition =
		Vector3.new(entrance.Position.X + jitterX, session.center.Y + 3, entrance.Position.Z + jitterZ)
	local isCritic = critic == true
	local isVip = not isCritic and math.random() < session.vipChance
	local shirtColor = if isCritic
		then COLOR_CRITIC_SUIT
		elseif isVip then COLOR_VIP_SHIRT
		else SHIRT_COLORS[math.random(1, #SHIRT_COLORS)]

	local rig = acquireRig(session, ticketId, CFrame.new(spawnPosition), shirtColor, isVip, isCritic, order)
	local ui = rig.ui

	local customer: Customer = {
		ticketId = ticketId,
		order = order,
		vip = isVip,
		critic = isCritic,
		state = "walking",
		spot = spot,
		patienceSeconds = ServerConfig.CUSTOMER_PATIENCE,
		remainingPatience = ServerConfig.CUSTOMER_PATIENCE,
		model = rig.model,
		humanoid = rig.humanoid,
		root = rig.root,
		rightArm = rig.rightArm,
		leftShoulder = rig.leftShoulder,
		rightShoulder = rig.rightShoulder,
		leftHip = rig.leftHip,
		rightHip = rig.rightHip,
		stateLabel = ui.stateLabel,
		patienceBar = ui.patienceBar,
		patienceFill = ui.patienceFill,
		prompt = nil,
		promptConnection = nil,
		heldPizza = nil,
		seated = false,
		alive = true,
		rig = rig,
		promptEntry = nil,
		route = EMPTY_ROUTE,
		routeIndex = 0,
		walkDeadline = now + WALK_POINT_TIMEOUT,
		eatUntil = 0,
		-- Étalement : un client sur deux est mis à jour à chaque tic (0,1 s de décalage).
		nextUpdateAt = now + (ticketId % 2) * (CUSTOMER_UPDATE_INTERVAL / 2),
		nextBarAt = now + BAR_REFRESH_INTERVAL,
		lastUpdateAt = now,
		shownFraction = 1,
	}
	table.insert(session.customers, customer)

	-- Prévient TycoonServer tout de suite (le prompt « Cuisiner » peut s'activer dès l'arrivée).
	local spawnedHook = session.hooks.onCustomerSpawned
	if spawnedHook then
		local ok, err = pcall(function(): any?
			spawnedHook(customer)
			return nil
		end)
		if not ok then
			warn("CustomerService : onCustomerSpawned en erreur : " .. tostring(err))
		end
	end

	if session.alive and customer.alive and customer.state == "walking" then
		startRoute(customer, getRoute(session, spot).approach, now)
	end
	return customer
end

-- Un tic de session : apparition éventuelle, puis mise à jour étalée des clients.
local function updateSession(session: Session, now: number)
	if now >= session.nextSpawnAt then
		local pool = session.orders
		local canSpawn = session.entrance ~= nil
			and #pool > 0
			and countActive(session) < getMaxCustomers(session)
			and findFreeSpot(session) ~= nil
		if canSpawn then
			local order = pool[math.random(1, #pool)]
			if spawnCustomer(session, order) then
				session.nextSpawnAt = now + session.spawnInterval
			else
				session.nextSpawnAt = now + 1
			end
		else
			-- Toutes les places sont prises : on réessaie dans une seconde.
			session.nextSpawnAt = now + 1
		end
	end

	-- Parcours en sens inverse : un client peut être retiré en cours de route.
	for index = #session.customers, 1, -1 do
		if not session.alive then
			break
		end
		local customer = session.customers[index]
		if customer and customer.alive and now >= customer.nextUpdateAt then
			customer.nextUpdateAt = now + CUSTOMER_UPDATE_INTERVAL
			local dt = now - customer.lastUpdateAt
			customer.lastUpdateAt = now

			-- Patience : elle descend pendant la marche et l'attente, pas pendant le repas.
			if customer.state == "walking" or customer.state == "waiting" then
				customer.remainingPatience -= dt
				if customer.remainingPatience <= 0 then
					customer.remainingPatience = 0
					refreshPatienceBar(customer, true)
					beginLeaving(session, customer, "timeout")
				elseif now >= customer.nextBarAt then
					customer.nextBarAt = now + BAR_REFRESH_INTERVAL
					refreshPatienceBar(customer)
				end
			end

			if customer.alive and session.alive then
				local state = customer.state
				if state == "walking" then
					advanceWalking(session, customer, now)
				elseif state == "leaving" then
					advanceLeaving(session, customer, now)
				elseif state == "eating" and now >= customer.eatUntil then
					finishEating(session, customer)
				end
			end
		end
	end
end

------------------------------------------------------------------------------
-- API publique (appelée par TycoonServer)
------------------------------------------------------------------------------

-- Place toutes les parties d'un personnage joueur dans le groupe « Players » :
-- il peut traverser les clients sans les pousser (les clients ne le bloquent pas non plus).
function CustomerService.setPlayerCollisionGroup(character: Model)
	for _, descendant in character:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.CollisionGroup = PLAYER_GROUP
		end
	end
end

-- Crée la session de clients d'une parcelle (les clients commencent à arriver après un court délai).
function CustomerService.createSession(plotModel: Model, center: Vector3, hooks: Hooks): Session
	local entrance, spots = findSpots(plotModel)
	local orders: { Config.Order } = {}
	for _, order in Config.ORDERS do
		table.insert(orders, order)
	end
	-- Dossier du pool : les PNJ en réserve y sont garés sous la parcelle (même modèle répliqué,
	-- aucune recréation côté client à chaque visite).
	local poolFolder = Instance.new("Folder")
	poolFolder.Name = "CustomerPool"
	poolFolder.Parent = plotModel
	local session: Session = {
		plotModel = plotModel,
		center = center,
		hooks = hooks,
		entrance = entrance,
		spots = spots,
		customers = {},
		orders = orders,
		nextTicketId = 0,
		nextSpawnAt = os.clock()
			+ math.min(ServerConfig.CUSTOMER_FIRST_SPAWN_DELAY, ServerConfig.EARLY_FIRST_CLIENT_DELAY),
		spawnInterval = ServerConfig.CUSTOMER_SPAWN_INTERVAL,
		vipChance = ServerConfig.VIP_CHANCE,
		alive = true,
		poolFolder = poolFolder,
		parkCF = CFrame.new(center.X, center.Y + PARK_OFFSET_Y, center.Z + PARK_OFFSET_Z),
		freeRigs = {},
		freePrompts = {},
		promptEntries = {},
		routes = {},
	}
	table.insert(activeSessions, session)
	return session
end

-- Remplace la liste des commandes possibles de la parcelle (recettes débloquées).
-- Une liste vide est remplacée par le menu par défaut pour qu'un client puisse toujours commander.
function CustomerService.setOrders(session: Session, orders: { Config.Order })
	if not session.alive then
		return
	end
	local copy: { Config.Order } = {}
	for _, order in orders do
		table.insert(copy, order)
	end
	if #copy == 0 then
		for _, order in Config.ORDERS do
			table.insert(copy, order)
		end
	end
	session.orders = copy
end

-- Change le délai entre deux clients (calculé par TycoonServer selon l'ambiance et le rush d'ouverture).
function CustomerService.setSpawnInterval(session: Session, seconds: number)
	if not session.alive then
		return
	end
	if type(seconds) ~= "number" or seconds ~= seconds then
		return
	end
	session.spawnInterval = math.clamp(seconds, 1.5, 15)
end

-- Change la probabilité qu'un nouveau client soit VIP (0 = jamais, 1 = toujours).
function CustomerService.setVipChance(session: Session, chance: number)
	if not session.alive then
		return
	end
	if type(chance) ~= "number" or chance ~= chance then
		return
	end
	session.vipChance = math.clamp(chance, 0, 0.75)
end

-- Relit les repères de la parcelle (après l'ajout d'une table de terrasse, par exemple).
-- Les clients déjà installés gardent leur place : seule la liste des places libres est mise à jour.
function CustomerService.refreshSpots(session: Session)
	if not session.alive then
		return
	end
	local entrance, spots = findSpots(session.plotModel)
	session.entrance = entrance
	session.spots = spots
	-- Les repères ont pu apparaître ou bouger (ouverture du service, nouvelles tables) : les
	-- trajets en cache sont recalculés au prochain client.
	table.clear(session.routes)
end

-- Fait apparaître un Critique Culinaire devant l'entrée (commande tirée dans les recettes débloquées).
-- Renvoie nil si la parcelle est pleine ou sans place libre.
function CustomerService.spawnCritic(session: Session): Customer?
	if not session.alive then
		return nil
	end
	local pool = session.orders
	if #pool == 0 then
		return nil
	end
	local order = pool[math.random(1, #pool)]
	return spawnCustomer(session, order, true)
end

-- Sert un client : il passe en repas (l'invitation disparaît). Renvoie false si ce n'est pas possible.
function CustomerService.serve(session: Session, customer: Customer): boolean
	if not session.alive or not customer.alive then
		return false
	end
	if customer.state ~= "waiting" then
		return false
	end
	customer.state = "eating"
	customer.eatUntil = os.clock() + ServerConfig.CUSTOMER_EAT_TIME
	removePrompt(session, customer)
	customer.stateLabel.Text = "Bon appétit !"
	customer.patienceBar.Visible = false
	attachHeldPizza(customer)
	customer.model:SetAttribute("Anim", if customer.seated then "eatSeated" else "eatStanding")
	return true
end

-- Liste des clients encore présents sur la parcelle (marche, attente, repas ou sortie).
function CustomerService.getCustomers(session: Session): { Customer }
	return session.customers
end

-- Détruit la session, tous ses clients, son pool et toutes ses connexions
-- (départ du propriétaire, parcelle libérée ou reset de Prestige).
function CustomerService.destroySession(session: Session)
	if not session.alive then
		return
	end
	session.alive = false
	session.hooks = {}
	local index = table.find(activeSessions, session)
	if index then
		table.remove(activeSessions, index)
	end

	-- 1. Clients en cours : on coupe leurs références puis on détruit leur modèle.
	local customers = session.customers
	session.customers = {}
	for _, customer in customers do
		customer.alive = false
		customer.promptEntry = nil
		customer.prompt = nil
		customer.promptConnection = nil
		destroyRig(customer.rig)
	end

	-- 2. Invitations poolées : on déconnecte chaque Triggered puis on détruit l'objet.
	for _, entry in session.promptEntries do
		entry.customer = nil
		if entry.connection then
			entry.connection:Disconnect()
			entry.connection = nil
		end
		entry.prompt:Destroy()
	end
	session.promptEntries = {}
	session.freePrompts = {}

	-- 3. PNJ en réserve : on détruit leur modèle et on vide le pool.
	for _, rig in session.freeRigs do
		destroyRig(rig)
	end
	session.freeRigs = {}
	if session.poolFolder.Parent then
		session.poolFolder:Destroy()
	end

	-- 4. On relâche les dernières références (repères, trajets, commandes).
	session.routes = {}
	session.spots = {}
	session.entrance = nil
	session.orders = {}
end

------------------------------------------------------------------------------
-- Boucle unique : apparitions, patience, trajets et repas
------------------------------------------------------------------------------

task.spawn(function()
	while true do
		task.wait(TICK_SECONDS)
		local now = os.clock()
		-- Copie de la liste : un rappel peut appeler destroySession pendant le parcours.
		local sessions = table.clone(activeSessions)
		for _, session in sessions do
			if session.alive then
				updateSession(session, now)
			end
		end
	end
end)

return CustomerService
