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
]]

local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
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
	currentAngle: number,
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
}

------------------------------------------------------------------------------
-- Couleurs et apparence
------------------------------------------------------------------------------

local COLOR_PANEL = Color3.fromRGB(44, 28, 22)
local COLOR_TEXT = Color3.fromRGB(255, 240, 210)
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

-- Période de la boucle d'animation et de patience (en secondes).
local TICK_SECONDS = 0.05

-- Durée maximale pour atteindre un point de passage (en secondes).
local WALK_POINT_TIMEOUT = 10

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
			table.insert(spots, {
				kind = "counter",
				marker = serviceSpot,
				promptParent = promptParent,
				lookTarget = lookTarget,
			})
		end
	end

	-- 2. Tables de la terrasse : une place par repère, dans l'ordre des noms.
	local terrace = plotModel:FindFirstChild("Terrace")
	if terrace then
		local markers: { BasePart } = {}
		for _, child in terrace:GetChildren() do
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
				local tableModel = plotModel:FindFirstChild(tableName)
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
			table.insert(spots, {
				kind = "table",
				marker = marker,
				promptParent = promptParent,
				lookTarget = lookTarget,
			})
		end
	end

	return entrance, spots
end

------------------------------------------------------------------------------
-- Construction du PNJ (rig R6 simple, fait de blocs)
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
	return { joint = joint, baseC0 = joint.C0, currentAngle = 0 }
end

type Rig = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	head: BasePart,
	rightArm: BasePart,
	leftShoulder: Limb,
	rightShoulder: Limb,
	leftHip: Limb,
	rightHip: Limb,
}

-- Construit un client R6 : jambes de 2 studs, torse et HumanoidRootPart de 2 studs.
-- Avec RigType R6 et HipHeight = 0, le Humanoid pose les pieds au sol (racine à 3 studs du sol).
-- Un client VIP reçoit en plus une couronne dorée soudée à la tête.
-- Un Critique Culinaire porte un haut-de-forme doré et un nœud papillon doré.
local function createRig(
	plotModel: Model,
	ticketId: number,
	rootCF: CFrame,
	shirtColor: Color3,
	vip: boolean,
	critic: boolean
): Rig
	local model = Instance.new("Model")
	model.Name = "Customer_" .. ticketId

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(2, 2, 1)
	root.CFrame = rootCF
	-- La racine garde la collision avec le décor (pour rester sur le sol) mais son groupe
	-- « Customers » ne collisionne ni les joueurs ni les autres clients.
	root.Transparency = 1
	root.Anchored = false
	root.CanCollide = true
	root.CanTouch = false
	root.CanQuery = false
	root.CollisionGroup = CUSTOMER_GROUP
	root.TopSurface = Enum.SurfaceType.Smooth
	root.BottomSurface = Enum.SurfaceType.Smooth
	root.Parent = model

	local torso = makeBodyPart(model, "Torso", Vector3.new(2, 2, 1), rootCF, shirtColor)
	local head = makeBodyPart(model, "Head", Vector3.new(1.5, 1.5, 1.5), rootCF * CFrame.new(0, 1.75, 0), COLOR_SKIN)
	local hair = makeBodyPart(model, "Hair", Vector3.new(1.56, 0.3, 1.56), rootCF * CFrame.new(0, 2.45, 0), COLOR_HAIR)
	local leftArm =
		makeBodyPart(model, "Left Arm", Vector3.new(0.9, 2, 0.9), rootCF * CFrame.new(-1.45, 0, 0), shirtColor)
	local rightArm =
		makeBodyPart(model, "Right Arm", Vector3.new(0.9, 2, 0.9), rootCF * CFrame.new(1.45, 0, 0), shirtColor)
	local leftLeg =
		makeBodyPart(model, "Left Leg", Vector3.new(0.9, 2, 0.9), rootCF * CFrame.new(-0.5, -2, 0), COLOR_PANTS)
	local rightLeg =
		makeBodyPart(model, "Right Leg", Vector3.new(0.9, 2, 0.9), rootCF * CFrame.new(0.5, -2, 0), COLOR_PANTS)

	if vip then
		-- Couronne dorée, soudée à la tête pour suivre tous ses mouvements.
		local crown =
			makeBodyPart(model, "Crown", Vector3.new(1.2, 0.34, 1.2), rootCF * CFrame.new(0, 2.82, 0), COLOR_VIP_GOLD)
		crown.Material = Enum.Material.Neon
		local crownWeld = Instance.new("WeldConstraint")
		crownWeld.Part0 = head
		crownWeld.Part1 = crown
		crownWeld.Parent = crown
	end

	if critic then
		-- Haut-de-forme doré et nœud papillon doré, soudés au corps.
		local brim = makeBodyPart(
			model,
			"CriticBrim",
			Vector3.new(1.85, 0.14, 1.85),
			rootCF * CFrame.new(0, 2.58, 0),
			COLOR_CRITIC_GOLD
		)
		local hat = makeBodyPart(
			model,
			"CriticHat",
			Vector3.new(1.3, 0.62, 1.3),
			rootCF * CFrame.new(0, 2.95, 0),
			COLOR_CRITIC_SUIT
		)
		local band = makeBodyPart(
			model,
			"CriticBand",
			Vector3.new(1.34, 0.14, 1.34),
			rootCF * CFrame.new(0, 2.72, 0),
			COLOR_CRITIC_GOLD
		)
		local bowTie = makeBodyPart(
			model,
			"CriticBowTie",
			Vector3.new(0.76, 0.22, 0.18),
			rootCF * CFrame.new(0, 0.72, -0.57),
			COLOR_CRITIC_GOLD
		)
		for _, accessory in { brim, hat, band } do
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = head
			weld.Part1 = accessory
			weld.Parent = accessory
		end
		local bowWeld = Instance.new("WeldConstraint")
		bowWeld.Part0 = torso
		bowWeld.Part1 = bowTie
		bowWeld.Parent = bowTie
	end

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
	humanoid.WalkSpeed = Config.CUSTOMER_WALK_SPEED
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.NameDisplayDistance = 0
	humanoid.HealthDisplayDistance = 0
	humanoid.BreakJointsOnDeath = false
	humanoid.AutoRotate = true
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	humanoid.Parent = model

	model.PrimaryPart = root
	model.Parent = plotModel

	return {
		model = model,
		humanoid = humanoid,
		root = root,
		head = head,
		rightArm = rightArm,
		leftShoulder = leftShoulder,
		rightShoulder = rightShoulder,
		leftHip = leftHip,
		rightHip = rightHip,
	}
end

-- Pivote un membre autour de son épaule ou de sa hanche (via C0, qui est répliqué aux clients).
local function setLimb(limb: Limb, angle: number)
	if math.abs(limb.currentAngle - angle) < 0.001 then
		return
	end
	limb.currentAngle = angle
	limb.joint.C0 = limb.baseC0 * CFrame.Angles(angle, 0, 0)
end

-- Anime les membres selon l'état du client (marche, attente, repas, assis).
local function updateLimbs(customer: Customer, now: number)
	local t = now * 9 + customer.ticketId * 1.7
	if customer.seated then
		local bob = if customer.state == "eating" then math.sin(now * 7) * 0.12 else 0
		setLimb(customer.leftHip, math.rad(85))
		setLimb(customer.rightHip, math.rad(85))
		setLimb(customer.leftShoulder, math.rad(75) + bob)
		setLimb(customer.rightShoulder, math.rad(80) - bob)
	elseif customer.state == "walking" or customer.state == "leaving" then
		local swing = math.sin(t) * 0.55
		setLimb(customer.leftHip, swing)
		setLimb(customer.rightHip, -swing)
		setLimb(customer.leftShoulder, -swing * 0.7)
		setLimb(customer.rightShoulder, swing * 0.7)
	elseif customer.state == "eating" then
		local bob = math.sin(now * 7) * 0.15
		setLimb(customer.leftHip, 0)
		setLimb(customer.rightHip, 0)
		setLimb(customer.leftShoulder, math.rad(65) + bob)
		setLimb(customer.rightShoulder, math.rad(65) - bob)
	else
		setLimb(customer.leftHip, 0)
		setLimb(customer.rightHip, 0)
		setLimb(customer.leftShoulder, 0)
		setLimb(customer.rightShoulder, 0)
	end
end

------------------------------------------------------------------------------
-- BillboardGui : commande + barre de patience
------------------------------------------------------------------------------

type BillboardParts = {
	stateLabel: TextLabel,
	patienceBar: Frame,
	patienceFill: Frame,
}

local function createBillboard(head: BasePart, order: Config.Order, vip: boolean, critic: boolean): BillboardParts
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

	if vip or critic then
		-- Panneau doré (VIP) ou sombre et doré (Critique) pour les reconnaître de loin.
		panel.BackgroundColor3 = if critic then COLOR_CRITIC_PANEL else COLOR_VIP_PANEL
		local vipStroke = Instance.new("UIStroke")
		vipStroke.Color = if critic then COLOR_CRITIC_GOLD else COLOR_VIP_GOLD
		vipStroke.Thickness = 2
		vipStroke.Transparency = 0.1
		vipStroke.Parent = panel
	end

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
	orderLabel.Text = if critic
		then "★ Critique · " .. order.name
		elseif vip then "★ VIP · " .. order.name
		else order.name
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
	stateLabel.TextColor3 = Color3.fromRGB(232, 204, 172)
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
		stateLabel = stateLabel,
		patienceBar = patienceBar,
		patienceFill = patienceFill,
	}
end

-- Met à jour la barre de patience (remplissage et couleur).
local function refreshPatienceBar(customer: Customer)
	local fraction = 0
	if customer.patienceSeconds > 0 then
		fraction = math.clamp(customer.remainingPatience / customer.patienceSeconds, 0, 1)
	end
	customer.patienceFill.Size = UDim2.fromScale(fraction, 1)
	if fraction > 0.5 then
		customer.patienceFill.BackgroundColor3 = COLOR_BAR_GOOD
	elseif fraction > 0.2 then
		customer.patienceFill.BackgroundColor3 = COLOR_BAR_MID
	else
		customer.patienceFill.BackgroundColor3 = COLOR_BAR_LOW
	end
end

------------------------------------------------------------------------------
-- Invitation « Servir » posée sur le comptoir ou la table du client
------------------------------------------------------------------------------

local function removePrompt(customer: Customer)
	if customer.promptConnection then
		customer.promptConnection:Disconnect()
		customer.promptConnection = nil
	end
	if customer.prompt then
		if customer.prompt.Parent then
			customer.prompt:Destroy()
		end
		customer.prompt = nil
	end
end

local function createServePrompt(session: Session, customer: Customer)
	if customer.prompt then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ServeCustomerPrompt"
	prompt.ActionText = "Servir"
	prompt.ObjectText = customer.order.name
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = Config.SERVE_DISTANCE
	prompt.RequiresLineOfSight = false
	prompt.Enabled = true
	prompt.Parent = customer.spot.promptParent

	customer.prompt = prompt
	customer.promptConnection = prompt.Triggered:Connect(function(player: Player)
		if not session.alive or not customer.alive then
			return
		end
		if customer.state ~= "waiting" then
			return
		end
		local hook = session.hooks.onServeRequested
		if hook then
			local ok, err = pcall(function(): any?
				hook(customer, player)
				return nil
			end)
			if not ok then
				warn("CustomerService : onServeRequested en erreur : " .. tostring(err))
			end
		end
	end)
end

------------------------------------------------------------------------------
-- Déplacement, assise et repas
------------------------------------------------------------------------------

-- Points de passage à pied depuis l'entrée jusqu'à la place du client.
local function getApproachPoints(session: Session, customer: Customer): { Vector3 }
	local cx = session.center.X
	local cz = session.center.Z
	local gateIn = Vector3.new(cx, 0, cz + 12.4)
	local markerPos = customer.spot.marker.Position
	if customer.spot.kind == "table" then
		local approach = Vector3.new(markerPos.X, 0, markerPos.Z + 1.7)
		local aisle = Vector3.new(cx - 6.2, 0, approach.Z + 0.6)
		return { gateIn, aisle, approach }
	end
	return { gateIn, Vector3.new(markerPos.X, 0, markerPos.Z) }
end

-- Fait marcher le client jusqu'à un point (Horizontalement) et attend qu'il arrive.
local function walkTo(session: Session, customer: Customer, target: Vector3, expectedState: CustomerState): boolean
	if not customer.alive or not session.alive or customer.state ~= expectedState then
		return false
	end
	local root = customer.root
	local goal = Vector3.new(target.X, root.Position.Y, target.Z)
	customer.humanoid:MoveTo(goal)
	local deadline = os.clock() + WALK_POINT_TIMEOUT
	while customer.alive and session.alive and customer.state == expectedState do
		local offset = root.Position - goal
		if Vector3.new(offset.X, 0, offset.Z).Magnitude <= 1.3 then
			return true
		end
		if os.clock() >= deadline then
			return false
		end
		task.wait(0.1)
	end
	return false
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
	customer.humanoid.WalkSpeed = Config.CUSTOMER_WALK_SPEED
end

-- Pose une petite pizza dans la main droite du client pendant le repas.
local function attachHeldPizza(customer: Customer)
	if customer.heldPizza then
		return
	end
	local arm = customer.rightArm
	-- Position finale de la pizza (paume de la main droite) AVANT de créer les soudures.
	local attachCF = arm.CFrame * CFrame.new(0, -1.3, -0.45) * CFrame.Angles(0, 0, math.rad(90))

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
	base.Anchored = false
	base.CanCollide = false
	base.CanTouch = false
	base.CanQuery = false
	base.Massless = true
	base.CFrame = attachCF
	base.Parent = model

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
		topping.CFrame = attachCF * CFrame.new(offset)
		topping.Parent = model
	end

	-- Tout est déjà à sa place : les soudures gardent les bons écarts (aucune attente entre-temps).
	model.Parent = customer.model
	for _, topping in model:GetChildren() do
		if topping:IsA("BasePart") and topping ~= base then
			local weldTopping = Instance.new("WeldConstraint")
			weldTopping.Part0 = base
			weldTopping.Part1 = topping
			weldTopping.Parent = topping
		end
	end
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = arm
	weld.Part1 = base
	weld.Parent = base
	customer.heldPizza = model
end

------------------------------------------------------------------------------
-- Départ et nettoyage
------------------------------------------------------------------------------

local function removeCustomer(session: Session, customer: Customer)
	customer.alive = false
	removePrompt(customer)
	local index = table.find(session.customers, customer)
	if index then
		table.remove(session.customers, index)
	end
	if customer.model and customer.model.Parent then
		customer.model:Destroy()
	end
end

-- Sortie du client : de sa place jusqu'à la rue en passant par l'arche, puis destruction.
local function leavePlot(session: Session, customer: Customer)
	if not session.alive or not customer.alive then
		removeCustomer(session, customer)
		return
	end

	local cx = session.center.X
	local cz = session.center.Z

	-- Un client à une table se lève d'abord, puis rejoint toujours l'allée à droite des tables
	-- (même s'il n'était pas encore assis) pour ne jamais traverser une autre table.
	if customer.spot.kind == "table" then
		if customer.seated then
			standUpCustomer(session, customer)
		end
		local aisle = Vector3.new(cx - 6.2, 0, customer.spot.marker.Position.Z + 2.3)
		if customer.alive and session.alive and customer.state == "leaving" then
			walkTo(session, customer, aisle, "leaving")
		end
	end
	if customer.alive and session.alive and customer.state == "leaving" then
		walkTo(session, customer, Vector3.new(cx, 0, cz + 12.4), "leaving")
	end
	if customer.alive and session.alive and customer.state == "leaving" then
		local exitX = cx + (math.random() - 0.5) * 3
		walkTo(session, customer, Vector3.new(exitX, 0, cz + 20.5), "leaving")
	end
	removeCustomer(session, customer)
end

-- Début du départ (client servi ou patience écoulée) : libère la place tout de suite.
local function beginLeaving(session: Session, customer: Customer, reason: string)
	if customer.state == "leaving" or not customer.alive then
		return
	end
	customer.state = "leaving"
	removePrompt(customer)

	if reason == "served" then
		customer.stateLabel.Text = "Merci !"
		customer.patienceBar.Visible = false
	else
		customer.stateLabel.Text = "Trop tard !"
		customer.stateLabel.TextColor3 = COLOR_BAR_LOW
		refreshPatienceBar(customer)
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

	if session.alive and customer.alive then
		task.spawn(leavePlot, session, customer)
	else
		removeCustomer(session, customer)
	end
end

-- Fil d'un client : marche jusqu'à sa place, puis attend sa pizza.
local function runCustomer(session: Session, customer: Customer)
	for _, point in getApproachPoints(session, customer) do
		if not walkTo(session, customer, point, "walking") then
			if customer.alive and session.alive and customer.state == "walking" then
				-- Bloqué en route : le client abandonne.
				beginLeaving(session, customer, "timeout")
			end
			return
		end
	end
	if not customer.alive or not session.alive or customer.state ~= "walking" then
		return
	end

	if customer.spot.kind == "table" then
		sitCustomer(customer)
	else
		faceCustomer(customer)
	end

	customer.state = "waiting"
	customer.stateLabel.Text = if customer.critic then "×3 si servi vite !" else "J'attends…"
	createServePrompt(session, customer)
end

-- Fil d'un client servi : il mange, prévient TycoonServer (paiement), puis repart.
local function runEating(session: Session, customer: Customer)
	task.wait(Config.CUSTOMER_EAT_TIME)
	if not customer.alive or not session.alive or customer.state ~= "eating" then
		return
	end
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
-- Places libres et apparition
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
	local rig = createRig(session.plotModel, ticketId, CFrame.new(spawnPosition), shirtColor, isVip, isCritic)
	local ui = createBillboard(rig.head, order, isVip, isCritic)

	local customer: Customer = {
		ticketId = ticketId,
		order = order,
		vip = isVip,
		critic = isCritic,
		state = "walking",
		spot = spot,
		patienceSeconds = Config.CUSTOMER_PATIENCE,
		remainingPatience = Config.CUSTOMER_PATIENCE,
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

	task.spawn(runCustomer, session, customer)
	return customer
end

-- Avance d'un pas : apparition éventuelle, patience et animation des clients.
local function updateSession(session: Session, now: number, dt: number)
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

	for index = #session.customers, 1, -1 do
		local customer = session.customers[index]
		if customer.alive then
			if customer.state == "walking" or customer.state == "waiting" then
				customer.remainingPatience -= dt
				if customer.remainingPatience <= 0 then
					customer.remainingPatience = 0
					refreshPatienceBar(customer)
					beginLeaving(session, customer, "timeout")
				else
					refreshPatienceBar(customer)
				end
			end
			if customer.alive then
				updateLimbs(customer, now)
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
	local session: Session = {
		plotModel = plotModel,
		center = center,
		hooks = hooks,
		entrance = entrance,
		spots = spots,
		customers = {},
		orders = orders,
		nextTicketId = 0,
		nextSpawnAt = os.clock() + math.min(Config.CUSTOMER_FIRST_SPAWN_DELAY, Config.EarlyGame.firstClientDelay),
		spawnInterval = Config.CUSTOMER_SPAWN_INTERVAL,
		vipChance = Config.VIP_CHANCE,
		alive = true,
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
	removePrompt(customer)
	customer.stateLabel.Text = "Bon appétit !"
	customer.patienceBar.Visible = false
	attachHeldPizza(customer)
	task.spawn(runEating, session, customer)
	return true
end

-- Liste des clients encore présents sur la parcelle (marche, attente, repas ou sortie).
function CustomerService.getCustomers(session: Session): { Customer }
	return session.customers
end

-- Détruit la session et tous ses clients (départ du propriétaire, parcelle libérée).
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
	local customers = session.customers
	session.customers = {}
	for _, customer in customers do
		customer.alive = false
		removePrompt(customer)
		if customer.model then
			customer.model:Destroy()
		end
	end
end

------------------------------------------------------------------------------
-- Boucle unique : apparitions, patience, barres et animation
------------------------------------------------------------------------------

task.spawn(function()
	local lastTick = os.clock()
	while true do
		task.wait(TICK_SECONDS)
		local now = os.clock()
		local dt = now - lastTick
		lastTick = now

		-- Copie de la liste : un rappel peut appeler destroySession pendant le parcours.
		local sessions = table.clone(activeSessions)
		for _, session in sessions do
			if session.alive then
				updateSession(session, now, dt)
			end
		end
	end
end)

return CustomerService
