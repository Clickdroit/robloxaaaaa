--!strict
--[[
	OnboardingController (module client)
	Guide visuel pour les nouveaux joueurs : un faisceau lumineux (Beam) relie le joueur
	au prochain objectif, avec une balise flottante et une courte consigne affichée dans le monde :
	four -> pizza prête -> client -> prochain achat abordable -> prochaine entrée.
	Le bouton d'amélioration concerné est aussi mis en valeur dans le HUD.
	La boucle de mise à jour tourne dans sa propre tâche (task.spawn) : le jeu n'est jamais bloqué.
	Elle s'arrête quand le joueur a encaissé une vente et fait un premier achat. Elle attend alors
	un changement d'attribut (Prestige) avant de reprendre, sans interrogation périodique.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local NotificationController = require(script.Parent:WaitForChild("NotificationController"))

local OnboardingController = {}

-- Période de rafraîchissement du guide (secondes).
local UPDATE_INTERVAL = 0.2

-- Couleurs du guide.
local COLOR_BEAM = Color3.fromRGB(255, 205, 90)
local COLOR_MARKER = Color3.fromRGB(255, 196, 64)
local COLOR_HINT_BG = Color3.fromRGB(38, 26, 20)
local COLOR_HINT_TEXT = Color3.fromRGB(255, 240, 204)

type Objective = {
	key: string, -- identifiant de l'objectif (sert à détecter un changement)
	text: string, -- consigne affichée au-dessus de la balise
	target: BasePart, -- partie du décor vers laquelle pointer
	button: TextButton?, -- bouton du HUD à mettre en valeur (achat abordable)
}

type PlotTargets = {
	plot: Model,
	ovenBase: BasePart?,
	displayStand: BasePart?,
	counterTop: BasePart?,
	entrance: BasePart?,
}

type UpgradeOffer = {
	id: string,
	label: string,
	price: number,
	target: BasePart,
}

-- État du guide (un seul joueur local par client).
local hudButtons: { [string]: TextButton }? = nil
local guideFolder: Folder? = nil
local startAttachment: Attachment? = nil
local markerPart: Part? = nil
local hintLabel: TextLabel? = nil
local beamTween: Tween? = nil
local markerTween: Tween? = nil
local hintTween: Tween? = nil
local highlightStroke: UIStroke? = nil
local highlightTween: Tween? = nil
local currentKey: string? = nil
local currentTarget: BasePart? = nil
local trackedRoot: BasePart? = nil
local cachedPlot: Model? = nil
local cachedTargets: PlotTargets? = nil
local haloPart: Part? = nil
local guideLabel: TextLabel? = nil
local lastGuideText: string? = nil
local welcomeShown = false

-- Racine du personnage du joueur (nil s'il n'y a pas de personnage vivant).
local function getCharacterRoot(): BasePart?
	local character = player.Character
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health <= 0 then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

-- Cherche une partie par son nom dans un objet (ou ses descendants).
local function findPart(parent: Instance?, name: string): BasePart?
	if not parent then
		return nil
	end
	local found = parent:FindFirstChild(name, true)
	if found and found:IsA("BasePart") then
		return found
	end
	return nil
end

-- Retrouve les parties utiles de la parcelle du joueur (mises en cache).
local function getPlotTargets(): PlotTargets?
	local plots = Workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	local plot = plots:FindFirstChild("Plot_" .. player.UserId)
	if not plot or not plot:IsA("Model") then
		cachedPlot = nil
		cachedTargets = nil
		return nil
	end
	local cached = cachedTargets
	if cachedPlot == plot and cached then
		return cached
	end

	local oven = plot:FindFirstChild("Oven")
	local ovenBase = findPart(oven, "Base")
	local displayStand = findPart(oven, "DisplayStand")
	if not ovenBase and displayStand then
		ovenBase = displayStand
	end

	local counterTop = findPart(plot:FindFirstChild("Counter"), "Top")

	local entranceValue = plot:FindFirstChild("Entrance")
	local entrance: BasePart? = nil
	if entranceValue and entranceValue:IsA("BasePart") then
		entrance = entranceValue
	end

	local targets: PlotTargets = {
		plot = plot,
		ovenBase = ovenBase,
		displayStand = displayStand or ovenBase,
		counterTop = counterTop,
		entrance = entrance,
	}
	cachedPlot = plot
	cachedTargets = targets
	return targets
end

local function readNumberAttribute(name: string, fallback: number): number
	local raw = player:GetAttribute(name)
	if typeof(raw) == "number" then
		return raw
	end
	return fallback
end

local function getMoney(): number
	local leaderstats = player:FindFirstChild("leaderstats")
	if leaderstats then
		local moneyValue = leaderstats:FindFirstChild("Argent")
		if moneyValue and moneyValue:IsA("IntValue") then
			return moneyValue.Value
		end
	end
	return 0
end

-- Nom de la commande affichée au-dessus de la tête d'un client (sans le préfixe VIP).
local function getCustomerOrderName(model: Model): string?
	local billboard = model:FindFirstChild("OrderBillboard", true)
	if not billboard then
		return nil
	end
	local panel = billboard:FindFirstChild("Panel")
	if not panel then
		return nil
	end
	local label = panel:FindFirstChild("OrderLabel")
	if label and label:IsA("TextLabel") then
		local separator = string.find(label.Text, " · ", 1, true)
		if separator then
			return string.sub(label.Text, separator + 3)
		end
		return label.Text
	end
	return nil
end

-- Nom affiché d'une commande à partir de son identifiant ("QuattroFormaggi" -> "Quattro Formaggi").
-- Passe par toutes les recettes de Config (y compris celles débloquées en cours de partie).
local function getOrderName(orderId: string): string
	return Config.getRecipeName(orderId)
end

-- Commande de la pizza tenue en main (attribut PizzaOrder du Tool), ou nil.
local function getHeldPizzaOrder(): string?
	local character = player.Character
	if not character then
		return nil
	end
	for _, child in character:GetChildren() do
		if child:IsA("Tool") and child:GetAttribute("PizzaTicket") ~= nil then
			local order = child:GetAttribute("PizzaOrder")
			if typeof(order) == "string" then
				return order
			end
		end
	end
	return nil
end

type WaitingSpot = {
	model: Model?,
	part: BasePart,
	orderName: string,
	distance: number,
}

-- Clients installés : chacun a une invitation « Servir » sur le comptoir ou sur sa table.
-- (CustomerService crée cette invitation quand le client est prêt à être servi.)
local function collectWaitingSpots(plot: Model, from: Vector3): { WaitingSpot }
	local customers: { Model } = {}
	for _, child in plot:GetChildren() do
		if child:IsA("Model") and string.sub(child.Name, 1, 9) == "Customer_" then
			table.insert(customers, child)
		end
	end

	local spots: { WaitingSpot } = {}
	local function checkSpot(parent: BasePart)
		local prompt = parent:FindFirstChild("ServeCustomerPrompt")
		if not prompt or not prompt:IsA("ProximityPrompt") then
			return
		end
		local nearestModel: Model? = nil
		local bestDistance = math.huge
		for _, model in customers do
			local customerRoot = model:FindFirstChild("HumanoidRootPart")
			if customerRoot and customerRoot:IsA("BasePart") then
				local distance = (customerRoot.Position - parent.Position).Magnitude
				if distance < bestDistance then
					bestDistance = distance
					nearestModel = model
				end
			end
		end
		table.insert(spots, {
			model = nearestModel,
			part = parent,
			orderName = prompt.ObjectText,
			distance = (parent.Position - from).Magnitude,
		})
	end

	for _, child in plot:GetChildren() do
		if child:IsA("Model") then
			if child.Name == "Counter" then
				local top = child:FindFirstChild("Top")
				if top and top:IsA("BasePart") then
					checkSpot(top)
				end
			elseif string.sub(child.Name, 1, 11) == "DiningTable" then
				local plate = child:FindFirstChild("Plate")
				if plate and plate:IsA("BasePart") then
					checkSpot(plate)
				end
			end
		end
	end
	return spots
end

-- Client (en route ou installé) dont la commande correspond à celle de la pizza tenue.
local function findCustomerByOrder(plot: Model, orderName: string, from: Vector3): Model?
	local best: Model? = nil
	local bestDistance = math.huge
	for _, child in plot:GetChildren() do
		if child:IsA("Model") and string.sub(child.Name, 1, 9) == "Customer_" then
			if getCustomerOrderName(child) == orderName then
				local customerRoot = child:FindFirstChild("HumanoidRootPart")
				if customerRoot and customerRoot:IsA("BasePart") then
					local distance = (customerRoot.Position - from).Magnitude
					if distance < bestDistance then
						bestDistance = distance
						best = child
					end
				end
			end
		end
	end
	return best
end

-- Prochain achat abordable : l'amélioration la moins chère que le joueur peut payer.
local function findAffordableUpgrade(targets: PlotTargets): UpgradeOffer?
	local money = getMoney()
	local ovenLevel = math.max(1, math.floor(readNumberAttribute("OvenLevel", 1)))
	local counterLevel = math.max(1, math.floor(readNumberAttribute("CounterLevel", 1)))
	local displayLevel = math.max(1, math.floor(readNumberAttribute("DisplayLevel", 1)))
	local best: UpgradeOffer? = nil

	local function consider(
		id: string,
		label: string,
		level: number,
		maxLevel: number,
		price: number,
		target: BasePart?
	)
		if level >= maxLevel or not target or price > money then
			return
		end
		local current = best
		if current == nil or price < current.price then
			best = { id = id, label = label, price = price, target = target }
		end
	end

	consider("oven", "Four", ovenLevel, Config.MAX_OVEN_LEVEL, Config.getOvenPrice(ovenLevel), targets.ovenBase)
	consider(
		"counter",
		"Comptoir",
		counterLevel,
		Config.COUNTER_MAX_LEVEL,
		Config.getCounterPrice(counterLevel),
		targets.counterTop
	)
	consider(
		"display",
		"Présentoir",
		displayLevel,
		Config.DISPLAY_MAX_LEVEL,
		Config.getDisplayPrice(displayLevel),
		targets.displayStand
	)
	return best
end

-- Prochaine offre abordable de la Boutique : recruter un employé, débloquer une recette
-- ou améliorer le restaurant. Sert de mini-objectif court terme (le joueur sait quoi ouvrir).
local function findAffordableShopOffer(): { label: string, price: number }?
	local money = getMoney()

	-- 1. Recruter le Chef puis le Serveur (premier employé = grande étape du début de partie).
	for _, kind in { "chef", "serveur" } do
		local def = Config.getEmployee(kind)
		if def then
			local level = math.max(0, math.floor(readNumberAttribute("Employee_" .. kind, 0)))
			if level <= 0 then
				local price = Config.getEmployeeUpgradeCost(kind, level)
				if price <= money then
					return { label = string.format("recrute un %s", def.name), price = price }
				end
			end
		end
	end

	-- 2. Prochaine recette à débloquer (dans l'ordre du menu).
	for _, recipeId in Config.RECIPE_IDS do
		local recipe = Config.Recipes[recipeId]
		if recipe and recipe.unlockCost > 0 and player:GetAttribute("Recipe_" .. recipeId) ~= true then
			if recipe.unlockCost <= money then
				return { label = string.format("débloque %s", recipe.name), price = recipe.unlockCost }
			end
			break
		end
	end

	-- 3. Améliorations du restaurant (Four rapide, Terrasse, Pourboires) et employés : la moins chère.
	local best: { label: string, price: number }? = nil
	local function consider(label: string, price: number)
		if price > money or price == math.huge then
			return
		end
		local current = best
		if current == nil or price < current.price then
			best = { label = label, price = price }
		end
	end
	local upgradeAttributes: { [string]: string } = {
		ovenSpeed = "OvenSpeedLevel",
		terrace = "TerraceLevel",
		tips = "TipsLevel",
	}
	for _, id in Config.UPGRADE_IDS do
		local def = Config.getUpgrade(id)
		local attributeName = upgradeAttributes[id]
		if def and attributeName then
			local level = math.max(1, math.floor(readNumberAttribute(attributeName, 1)))
			if level < def.maxLevel then
				consider(string.format("améliore %s", def.name), Config.getUpgradeCost(id, level))
			end
		end
	end
	for _, kind in { "chef", "serveur" } do
		local def = Config.getEmployee(kind)
		if def then
			local level = math.max(0, math.floor(readNumberAttribute("Employee_" .. kind, 0)))
			if level >= 1 and level < def.maxLevel then
				consider(string.format("améliore %s", def.name), Config.getEmployeeUpgradeCost(kind, level))
			end
		end
	end
	return best
end

-- Choisit l'objectif courant selon l'état de la partie (décidé par le serveur).
local function computeObjective(): Objective?
	local root = getCharacterRoot()
	if not root then
		return nil
	end
	local targets = getPlotTargets()
	if not targets then
		return nil
	end

	local ready = math.max(0, math.floor(readNumberAttribute("ReadyPizzas", 0)))
	local pending = math.max(0, math.floor(readNumberAttribute("PendingOrders", 0)))
	local cookingRaw = player:GetAttribute("Cooking")
	local cookingOrder = if typeof(cookingRaw) == "string" then cookingRaw else ""
	local heldOrder = getHeldPizzaOrder()
	local holding = heldOrder ~= nil

	-- 1. Une pizza en main : servir le client dont la commande correspond.
	--    (Le Tool stocke l'identifiant "QuattroFormaggi" ; le client affiche "Quattro Formaggi".)
	if heldOrder ~= nil then
		local heldOrderName = getOrderName(heldOrder)
		local waitingSpots = collectWaitingSpots(targets.plot, root.Position)
		local matching: WaitingSpot? = nil
		for _, spot in waitingSpots do
			if spot.orderName == heldOrderName then
				local current = matching
				if current == nil or spot.distance < current.distance then
					matching = spot
				end
			end
		end
		if matching then
			local spotModel = matching.model
			return {
				key = "serve:" .. (if spotModel then spotModel.Name else matching.part:GetFullName()),
				text = "3 · Sers le client !",
				target = matching.part,
				button = nil,
			}
		end

		-- Le client correspondant n'est pas encore installé : on le suit.
		local clientModel = findCustomerByOrder(targets.plot, heldOrderName, root.Position)
		if clientModel then
			local clientRoot = clientModel:FindFirstChild("HumanoidRootPart")
			if clientRoot and clientRoot:IsA("BasePart") then
				return {
					key = "follow:" .. clientModel.Name,
					text = "3 · Sers le client dès qu'il s'installe !",
					target = clientRoot,
					button = nil,
				}
			end
		end
	end

	-- 2. Une pizza prête sur le présentoir : la récupérer.
	if ready > 0 and not holding and targets.displayStand then
		return {
			key = "take",
			text = "2 · Récupère ta pizza !",
			target = targets.displayStand,
			button = nil,
		}
	end

	-- 3. Une commande attend : la cuire au four, ou patienter pendant la cuisson en cours.
	if pending > 0 and targets.ovenBase then
		if cookingOrder ~= "" then
			return {
				key = "cooking:" .. (if holding then "holding" else "free"),
				text = string.format("1 · Cuisson en cours : %s…", cookingOrder),
				target = targets.ovenBase,
				button = nil,
			}
		end
		return {
			key = if holding then "cook:holding" else "cook:free",
			text = if holding then "1 · Prépare la prochaine commande !" else "1 · Cuis la commande au four !",
			target = targets.ovenBase,
			button = nil,
		}
	end

	-- 4. Prochain achat abordable : le moins cher des trois.
	local offer = findAffordableUpgrade(targets)
	if offer then
		local buttons = hudButtons
		local button: TextButton? = nil
		if buttons then
			button = buttons[offer.id]
		end
		return {
			key = "buy:" .. offer.id,
			text = string.format("4 · Améliore : %s (%s €)", offer.label, Config.formatMoney(offer.price)),
			target = offer.target,
			button = button,
		}
	end

	-- 4b. Prochaine offre abordable de la Boutique (employé, recette, amélioration du restaurant).
	local shopOffer = findAffordableShopOffer()
	if shopOffer and targets.ovenBase then
		local buttons2 = hudButtons
		local shopTarget: TextButton? = nil
		if buttons2 then
			shopTarget = buttons2.shop
		end
		return {
			key = "shop:" .. shopOffer.label,
			text = string.format("4 · Boutique : %s (%s €)", shopOffer.label, Config.formatMoney(shopOffer.price)),
			target = targets.ovenBase,
			button = shopTarget,
		}
	end

	-- 5. Rien à faire : attendre le prochain client devant l'entrée.
	if targets.entrance then
		return {
			key = "idle",
			text = "Un client arrive bientôt…",
			target = targets.entrance,
			button = nil,
		}
	end
	return nil
end

local function clearHighlight()
	local tween = highlightTween
	if tween then
		tween:Cancel()
		highlightTween = nil
	end
	local stroke = highlightStroke
	if stroke then
		stroke:Destroy()
		highlightStroke = nil
	end
end

-- Supprime tous les visuels du guide (faisceau, balise, consigne, contour de bouton).
local function clearVisuals()
	clearHighlight()
	if beamTween then
		beamTween:Cancel()
		beamTween = nil
	end
	if markerTween then
		markerTween:Cancel()
		markerTween = nil
	end
	if hintTween then
		hintTween:Cancel()
		hintTween = nil
	end
	local attachment = startAttachment
	if attachment then
		attachment:Destroy()
		startAttachment = nil
	end
	local folder = guideFolder
	if folder then
		folder:Destroy()
		guideFolder = nil
	end
	markerPart = nil
	haloPart = nil
	hintLabel = nil
	currentKey = nil
	currentTarget = nil
end

-- Affiche la consigne courante dans le HUD (sous le montant d'argent).
local function setGuideText(text: string)
	if lastGuideText == text then
		return
	end
	lastGuideText = text
	local label = guideLabel
	if label then
		label.Text = text
		label.Visible = text ~= ""
	end
end

-- Construit le faisceau, la balise, la consigne et le contour du bouton pour un objectif.
local function buildVisuals(objective: Objective, root: BasePart)
	clearVisuals()
	currentKey = objective.key
	currentTarget = objective.target

	local folder = Instance.new("Folder")
	folder.Name = "OnboardingGuide"
	folder.Parent = Workspace
	guideFolder = folder

	-- 1. Balise au-dessus de l'objectif : sphère dorée qui flotte.
	local target = objective.target
	local basePosition = target.Position + Vector3.new(0, target.Size.Y / 2 + 1.3, 0)

	local marker = Instance.new("Part")
	marker.Name = "TargetMarker"
	marker.Shape = Enum.PartType.Ball
	marker.Size = Vector3.new(0.9, 0.9, 0.9)
	marker.Material = Enum.Material.Neon
	marker.Color = COLOR_MARKER
	marker.Transparency = 0.1
	marker.Anchored = true
	marker.CanCollide = false
	marker.CanTouch = false
	marker.CanQuery = false
	marker.CastShadow = false
	marker.Position = basePosition
	marker.Parent = folder
	markerPart = marker

	-- 1b. Halo lumineux au sol, sous l'objectif (repère visuel immédiat).
	local halo = Instance.new("Part")
	halo.Name = "TargetHalo"
	halo.Shape = Enum.PartType.Cylinder
	halo.Size = Vector3.new(0.08, 2.6, 2.6)
	halo.CFrame = CFrame.new(
		Vector3.new(target.Position.X, target.Position.Y - target.Size.Y / 2 + 0.05, target.Position.Z)
	) * CFrame.Angles(0, 0, math.pi / 2)
	halo.Material = Enum.Material.Neon
	halo.Color = COLOR_MARKER
	halo.Transparency = 0.4
	halo.Anchored = true
	halo.CanCollide = false
	halo.CanTouch = false
	halo.CanQuery = false
	halo.CastShadow = false
	halo.Parent = folder
	haloPart = halo

	local markerAttachment = Instance.new("Attachment")
	markerAttachment.Name = "GuideTarget"
	markerAttachment.Parent = marker

	-- 2. Consigne courte, toujours lisible au-dessus de la balise.
	local hint = Instance.new("BillboardGui")
	hint.Name = "Hint"
	hint.Size = UDim2.fromOffset(210, 40)
	hint.StudsOffset = Vector3.new(0, 1.15, 0)
	hint.AlwaysOnTop = true
	hint.MaxDistance = 120
	hint.Adornee = marker
	hint.Parent = marker

	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = COLOR_HINT_BG
	label.BackgroundTransparency = 0.12
	label.BorderSizePixel = 0
	label.Text = objective.text
	label.TextColor3 = COLOR_HINT_TEXT
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextWrapped = true
	label.Parent = hint
	hintLabel = label

	local labelCorner = Instance.new("UICorner")
	labelCorner.CornerRadius = UDim.new(0, 10)
	labelCorner.Parent = label

	local labelPadding = Instance.new("UIPadding")
	labelPadding.PaddingLeft = UDim.new(0, 8)
	labelPadding.PaddingRight = UDim.new(0, 8)
	labelPadding.PaddingTop = UDim.new(0, 4)
	labelPadding.PaddingBottom = UDim.new(0, 4)
	labelPadding.Parent = label

	local labelSize = Instance.new("UITextSizeConstraint")
	labelSize.MaxTextSize = 18
	labelSize.MinTextSize = 10
	labelSize.Parent = label

	-- 3. Faisceau entre le joueur et la balise.
	local fromAttachment = Instance.new("Attachment")
	fromAttachment.Name = "OnboardingFrom"
	fromAttachment.Position = Vector3.new(0, 2.4, 0)
	fromAttachment.Parent = root
	startAttachment = fromAttachment

	local beam = Instance.new("Beam")
	beam.Name = "GuideBeam"
	beam.Attachment0 = fromAttachment
	beam.Attachment1 = markerAttachment
	beam.FaceCamera = true
	beam.Segments = 12
	beam.Width0 = 0.55
	beam.Width1 = 1.0
	beam.Color = ColorSequence.new(COLOR_BEAM)
	beam.LightEmission = 0.75
	beam.LightInfluence = 0
	beam.CurveSize0 = 1.6
	beam.CurveSize1 = 1.6
	beam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(0.5, 0.05),
		NumberSequenceKeypoint.new(1, 0.3),
	})
	beam.Parent = marker

	-- Animations douces et non bloquantes : la balise pulse, la consigne flotte, le faisceau respire.
	-- (La position de la balise est mise à jour dans update() pour suivre un client en marche.)
	local newMarkerTween = TweenService:Create(
		marker,
		TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ Size = Vector3.new(1.15, 1.15, 1.15), Transparency = 0.35 }
	)
	newMarkerTween:Play()
	markerTween = newMarkerTween
	local newHintTween = TweenService:Create(
		hint,
		TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ StudsOffset = Vector3.new(0, 1.55, 0) }
	)
	newHintTween:Play()
	hintTween = newHintTween
	local newBeamTween = TweenService:Create(
		beam,
		TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ Width1 = 1.55 }
	)
	newBeamTween:Play()
	beamTween = newBeamTween

	-- 4. Mise en valeur du bouton d'amélioration abordable dans le HUD.
	local button = objective.button
	if button then
		local stroke = Instance.new("UIStroke")
		stroke.Name = "GuideStroke"
		stroke.Color = COLOR_MARKER
		stroke.Thickness = 2.5
		stroke.Transparency = 0.1
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Parent = button
		highlightStroke = stroke
		local newHighlightTween = TweenService:Create(
			stroke,
			TweenInfo.new(0.65, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
			{ Transparency = 0.75 }
		)
		newHighlightTween:Play()
		highlightTween = newHighlightTween
	end
end

local function update()
	-- 0. Parcelle pas encore prête : consigne d'attente dans le HUD.
	local rawLevel = player:GetAttribute("OvenLevel")
	if typeof(rawLevel) ~= "number" then
		setGuideText("Préparation de ta pizzeria…")
		return
	end
	if rawLevel <= 0 then
		if player:GetAttribute("StartupActive") == true then
			-- Parcelle en chantier : pas de faisceau vers un four (il n'existe pas encore),
			-- la consigne suit le contrat de lancement décidé par le serveur.
			if currentKey ~= nil then
				clearVisuals()
			end
			local text = player:GetAttribute("StartupText")
			setGuideText(if typeof(text) == "string" and text ~= "" then text else "Chantier en cours…")
			return
		end
		setGuideText("Toutes les parcelles sont prises… Patiente un instant !")
		return
	end

	local root = getCharacterRoot()
	if root ~= trackedRoot then
		-- Nouveau personnage (réapparition) : on repart de zéro.
		clearVisuals()
		trackedRoot = root
	end
	if not root then
		return
	end

	local objective = computeObjective()
	if not objective then
		if currentKey ~= nil then
			clearVisuals()
		end
		setGuideText("Préparation de ta pizzeria…")
		return
	end

	-- Message de bienvenue (une seule fois), avec le son d'accueil.
	if not welcomeShown then
		welcomeShown = true
		NotificationController.show("Bienvenue ! Suis le faisceau doré : cuisine, récupère, sers !", "reward", 5)
	end

	if objective.key == currentKey and objective.target == currentTarget then
		-- Même objectif : la balise et le halo suivent la cible (un client en marche, par exemple)
		-- et la consigne se met à jour si besoin.
		local marker = markerPart
		local target = objective.target
		if marker then
			local wantedPosition = target.Position + Vector3.new(0, target.Size.Y / 2 + 1.3, 0)
			if (marker.Position - wantedPosition).Magnitude > 0.05 then
				marker.Position = wantedPosition
			end
		end
		local halo = haloPart
		if halo then
			local wantedHalo =
				Vector3.new(target.Position.X, target.Position.Y - target.Size.Y / 2 + 0.05, target.Position.Z)
			if (halo.Position - wantedHalo).Magnitude > 0.05 then
				halo.CFrame = CFrame.new(wantedHalo) * CFrame.Angles(0, 0, math.pi / 2)
			end
		end
		local label = hintLabel
		if label and label.Text ~= objective.text then
			label.Text = objective.text
		end
		setGuideText(objective.text)
		return
	end

	buildVisuals(objective, root)
	setGuideText(objective.text)
end

-- Vrai si le joueur a fait au moins un achat réel.
-- Les niveaux de départ (1 pour les améliorations, 0 pour les employés) ne comptent pas.
-- Margherita est gratuite : seules les recettes payantes débloquées comptent.
local function hasMadePurchase(): boolean
	for _, name in { "OvenLevel", "CounterLevel", "DisplayLevel", "OvenSpeedLevel", "TerraceLevel", "TipsLevel" } do
		if readNumberAttribute(name, 1) > 1 then
			return true
		end
	end
	for _, name in { "Employee_chef", "Employee_serveur" } do
		if readNumberAttribute(name, 0) > 0 then
			return true
		end
	end
	for _, recipeId in Config.RECIPE_IDS do
		local recipe = Config.Recipes[recipeId]
		if recipe and recipe.unlockCost > 0 and player:GetAttribute("Recipe_" .. recipeId) == true then
			return true
		end
	end
	return false
end

-- Vrai si la parcelle est prête : le guide continue pendant le chargement ou l'attente.
local function hasReadyPlot(): boolean
	local rawLevel = player:GetAttribute("OvenLevel")
	return typeof(rawLevel) == "number" and rawLevel >= 1
end

-- Vrai si le tutoriel est terminé : une vente encaissée (attribut posé par le serveur) et un achat réel.
local function isTutorialFinished(): boolean
	return player:GetAttribute("HasSold") == true and hasMadePurchase()
end

-- Attend qu'un attribut change (après un Prestige) sans interroger le jeu en boucle.
local function waitForTutorialReset()
	while isTutorialFinished() do
		player.AttributeChanged:Wait()
	end
end

-- Démarre le guide (à appeler une fois au démarrage du client, avec les boutons du HUD et la consigne).
function OnboardingController.init(upgradeButtons: { [string]: TextButton }, label: TextLabel?)
	hudButtons = upgradeButtons
	guideLabel = label
	lastGuideText = nil
	task.spawn(function()
		while true do
			-- Joueur parti : plus rien à mettre à jour.
			if not player.Parent then
				return
			end
			if hasReadyPlot() and isTutorialFinished() then
				-- Tutoriel terminé : on retire le guide et on arrête les mises à jour périodiques.
				clearVisuals()
				setGuideText("")
				-- Un Prestige remet les achats à zéro : le guide pourra alors reprendre.
				waitForTutorialReset()
			else
				local ok, err = pcall(function(): any?
					update()
					return nil
				end)
				if not ok then
					warn("OnboardingController : " .. tostring(err))
				end
				task.wait(UPDATE_INTERVAL)
			end
		end
	end)
end

return OnboardingController
