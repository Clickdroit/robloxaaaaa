--!strict
--[[
	EmployeeService (module serveur)
	Gère les employés PNJ achetés sur une parcelle :
	- le Chef surveille les commandes en attente et lance leur cuisson au four ;
	- le Serveur prend une pizza prête sur le présentoir et la porte au client correspondant.
	Le multiplicateur de vitesse (perks de Prestige) accélère leurs déplacements et leurs actions.

	Chaque employé est un PNJ visible sur la parcelle (rig R6 simple, comme les clients) :
	- le Chef reste devant le four et s'agite quand il lance une cuisson ;
	- le Serveur part du présentoir, traverse l'allée centrale, sert le client puis revient.

	Ce module ne décide jamais d'un prix, d'un paiement ni d'une commande :
	il appelle les rappels (hooks) fournis par TycoonServer, qui restent seuls juges.
	Les employés sont créés et détruits avec la session de la parcelle.

	Optimisations (CPU serveur, mémoire, réseau) :
	- une seule boucle centrale à 10 Hz ; le Chef et le Serveur sont mis à jour chacun un tic sur deux
	  (5 Hz effectif, sur des tics différents) avec étalement entre sessions ;
	- aucune tâche par employé ni par livraison : la livraison du Serveur est une petite machine à
	  états avancée par la boucle centrale (plus de walkTo bloquant avec task.wait) ;
	- les animations de membres sont dessinées côté client (Controllers/NpcController) pour les PNJ
	  proches de la caméra : le serveur ne réplique plus les Motor6D.C0 à 10 Hz ;
	- les HumanoidStateType inutiles sont désactivés côté serveur et côté client (SetStateEnabled
	  ne se réplique pas tout seul) ;
	- les employés partagent le groupe de collision « Customers » (aucune collision entre PNJ ni
	  avec les joueurs) ; leurs pièces sont des blocs simples, donc déjà en collision « boîte »
	  (la propriété CollisionFidelity ne concerne que les MeshParts et les PartOperations) ;
	- aucun PathfindingService n'est utilisé : la parcelle est un décor fixe, les points de passage
	  sont connus et précalculés une seule fois par session ; un blocage est géré par un délai
	  (le Serveur est replacé à destination, le Chef réessaie simplement plus tard) ;
	- toutes les références et connexions sont libérées au départ du joueur ou au reset de Prestige.
]]

local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local EmployeeService = {}

-- Les employés partagent le groupe de collision des clients : ils ne gênent ni les joueurs
-- ni les clients, mais restent posés sur le décor.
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

export type CookableOrder = {
	ticketId: number,
	order: Config.Order,
}

export type DeliverableOrder = {
	ticketId: number,
	order: Config.Order,
	target: Vector3, -- position où le serveur doit s'arrêter pour servir le client
}

-- Rappels fournis par TycoonServer (le module ne touche jamais au four ni aux paiements).
-- Tous sont optionnels : une session détruite vide ses rappels pour libérer ses références.
export type Hooks = {
	-- Chef : prochaine commande à cuire (client en attente, ni en cuisson, ni prête, ni prise).
	findCookableOrder: (() -> CookableOrder?)?,
	-- Chef : lance la cuisson au four. Renvoie false si le four est occupé ou le présentoir plein.
	startCooking: ((ticketId: number, order: Config.Order) -> boolean)?,
	-- Serveur : pizza prête dont le client attend toujours (target = position d'approche du client).
	findDeliverable: (() -> DeliverableOrder?)?,
	-- Serveur : retire la pizza du présentoir et la prend en charge.
	takeReady: ((ticketId: number) -> boolean)?,
	-- Serveur : sert le client correspondant. Renvoie false s'il n'attend plus.
	deliver: ((ticketId: number) -> boolean)?,
}

type Limb = {
	joint: Motor6D,
	baseC0: CFrame,
}

type DeliveryPhase = "toStand" | "toWaypoint" | "toTarget" | "toWaypointBack" | "toHome"

-- Livraison en cours du Serveur (une seule à la fois par employé).
type Delivery = {
	ticketId: number,
	target: Vector3,
	phase: DeliveryPhase,
}

type EmployeeRig = {
	kind: Config.EmployeeKind,
	level: number,
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	leftShoulder: Limb,
	rightShoulder: Limb,
	leftHip: Limb,
	rightHip: Limb,
	levelLabel: TextLabel,
	nextActionAt: number, -- horloge avant laquelle l'employé ne refait rien
	actionUntil: number, -- fin de l'animation de travail (Chef)
	busy: boolean, -- vrai pendant une livraison du Serveur
	alive: boolean,
	delivery: Delivery?, -- livraison en cours (Serveur), nil sinon
	walkGoal: Vector3?, -- point de passage visé par la marche en cours
	walkDeadline: number, -- horloge au-delà de laquelle la marche est considérée bloquée
}

export type Session = {
	plotModel: Model,
	center: Vector3,
	hooks: Hooks,
	chef: EmployeeRig?,
	serveur: EmployeeRig?,
	speedMultiplier: number, -- bonus permanent de vitesse (perks de Prestige)
	alive: boolean,
	-- Points fixes des postes, calculés une seule fois à la création (trajets communs en cache).
	chefHome: Vector3,
	waiterHome: Vector3,
	waiterStand: Vector3,
	waiterWaypoint: Vector3,
}

------------------------------------------------------------------------------
-- Réglages de déplacement et apparence
------------------------------------------------------------------------------

-- Boucle centrale : tic de 0,1 s (10 Hz). Chaque rôle (Chef, Serveur) est mis à jour un tic sur
-- deux, soit 5 Hz effectif, et les sessions sont décalées entre elles.
local TICK_SECONDS = 0.1
local WALK_TIMEOUT = 6 -- délai maximal pour atteindre un point avant de replacer le PNJ (secondes)
local ARRIVE_DISTANCE = 1.4 -- distance horizontale considérée comme « arrivé » (studs)
local CHEF_WORK_TIME = 1.0 -- durée de l'animation du Chef quand il lance une cuisson (secondes)
local CHEF_RETRY_DELAY = 0.5 -- nouvel essai du Chef quand le four est occupé ou le présentoir plein

-- Positions locales par rapport au centre de la parcelle (axe Z vers l'avant).
local CHEF_HOME_OFFSET = Vector3.new(-3.6, 0, -0.8) -- devant le four, à gauche
local WAITER_HOME_OFFSET = Vector3.new(8.5, 0, 0.6) -- devant le présentoir
local WAITER_STAND_OFFSET = Vector3.new(8.5, 0, -1.3) -- au ras du présentoir pour prendre la pizza
local WAITER_WAYPOINT_OFFSET = Vector3.new(1.2, 0, 3.2) -- allée centrale, loin des obstacles

-- Positions locales sur une parcelle « startup » (salle construite autour du four, du
-- comptoir et du présentoir gratuits, porte au centre du mur avant).
local STARTUP_CHEF_HOME_OFFSET = Vector3.new(-2.6, 0, -8.4)
local STARTUP_WAITER_HOME_OFFSET = Vector3.new(8.2, 0, -3.4)
local STARTUP_WAITER_STAND_OFFSET = Vector3.new(8.2, 0, -4.6)
local STARTUP_WAITER_WAYPOINT_OFFSET = Vector3.new(3.0, 0, 3.6)

local COLOR_SKIN = Color3.fromRGB(232, 190, 156)
local COLOR_HAIR = Color3.fromRGB(72, 48, 34)
local COLOR_CHEF_COAT = Color3.fromRGB(242, 238, 228)
local COLOR_CHEF_HAT = Color3.fromRGB(250, 248, 242)
local COLOR_CHEF_PANTS = Color3.fromRGB(58, 56, 64)
local COLOR_WAITER_VEST = Color3.fromRGB(40, 36, 44)
local COLOR_WAITER_SLEEVE = Color3.fromRGB(242, 238, 228)
local COLOR_WAITER_PANTS = Color3.fromRGB(32, 30, 38)
local COLOR_BOW_TIE = Color3.fromRGB(198, 48, 42)

-- États du Humanoid inutiles pour un employé (le client applique la même liste).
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

-- Sessions actives (une par parcelle occupée).
local activeSessions: { Session } = {}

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

-- Soude un accessoire (toque, nœud papillon) sur une partie du corps pour qu'il suive les mouvements.
local function weldAccessory(part0: BasePart, accessory: BasePart)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = part0
	weld.Part1 = accessory
	weld.Parent = accessory
end

-- Texte au-dessus de la tête de l'employé : « Chef · niv. 2 ».
local function createLevelBillboard(head: BasePart, def: Config.EmployeeDef, level: number): TextLabel
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "EmployeeBillboard"
	billboard.Size = UDim2.fromOffset(150, 24)
	billboard.StudsOffset = Vector3.new(0, 2.5, 0)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 90
	billboard.Parent = head

	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = string.format("%s · niv. %d", def.name, level)
	label.TextColor3 = Color3.fromRGB(255, 240, 210)
	label.TextStrokeTransparency = 0.4
	label.Font = Enum.Font.GothamBold
	label.TextSize = 15
	label.Parent = billboard
	return label
end

-- Crée le PNJ d'un employé à son poste. kind vaut "chef" ou "serveur".
local function createRig(
	plotModel: Model,
	kind: Config.EmployeeKind,
	def: Config.EmployeeDef,
	level: number,
	position: Vector3
): EmployeeRig
	local model = Instance.new("Model")
	model.Name = "Employee_" .. kind

	local rootCF = CFrame.new(position)
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(2, 2, 1)
	root.CFrame = rootCF
	root.Transparency = 1
	root.Anchored = false
	root.CanCollide = true
	root.CanTouch = false
	root.CanQuery = false
	root.CollisionGroup = CUSTOMER_GROUP
	root.TopSurface = Enum.SurfaceType.Smooth
	root.BottomSurface = Enum.SurfaceType.Smooth
	root.Parent = model

	local isChef = kind == "chef"
	local torsoColor = if isChef then COLOR_CHEF_COAT else COLOR_WAITER_VEST
	local sleeveColor = if isChef then COLOR_CHEF_COAT else COLOR_WAITER_SLEEVE
	local pantsColor = if isChef then COLOR_CHEF_PANTS else COLOR_WAITER_PANTS

	local torso = makeBodyPart(model, "Torso", Vector3.new(2, 2, 1), rootCF, torsoColor)
	local head = makeBodyPart(model, "Head", Vector3.new(1.5, 1.5, 1.5), rootCF * CFrame.new(0, 1.75, 0), COLOR_SKIN)
	local hair = makeBodyPart(model, "Hair", Vector3.new(1.56, 0.3, 1.56), rootCF * CFrame.new(0, 2.45, 0), COLOR_HAIR)
	local leftArm =
		makeBodyPart(model, "Left Arm", Vector3.new(0.9, 2, 0.9), rootCF * CFrame.new(-1.45, 0, 0), sleeveColor)
	local rightArm =
		makeBodyPart(model, "Right Arm", Vector3.new(0.9, 2, 0.9), rootCF * CFrame.new(1.45, 0, 0), sleeveColor)
	local leftLeg =
		makeBodyPart(model, "Left Leg", Vector3.new(0.9, 2, 0.9), rootCF * CFrame.new(-0.5, -2, 0), pantsColor)
	local rightLeg =
		makeBodyPart(model, "Right Leg", Vector3.new(0.9, 2, 0.9), rootCF * CFrame.new(0.5, -2, 0), pantsColor)

	if isChef then
		-- Toque blanche : bandeau + chapeau haut, soudés à la tête.
		local band = makeBodyPart(
			model,
			"ToqueBand",
			Vector3.new(1.58, 0.28, 1.58),
			rootCF * CFrame.new(0, 2.6, 0),
			COLOR_CHEF_HAT
		)
		local toque =
			makeBodyPart(model, "Toque", Vector3.new(1.46, 0.8, 1.46), rootCF * CFrame.new(0, 3.02, 0), COLOR_CHEF_HAT)
		weldAccessory(head, band)
		weldAccessory(head, toque)
	else
		-- Nœud papillon rouge sur le devant du gilet.
		local bowTie = makeBodyPart(
			model,
			"BowTie",
			Vector3.new(0.72, 0.22, 0.18),
			rootCF * CFrame.new(0, 0.72, -0.57),
			COLOR_BOW_TIE
		)
		weldAccessory(torso, bowTie)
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
	humanoid.WalkSpeed = Config.getEmployeeSpeed(kind, level)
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
	-- Attributs lus par le contrôleur client : état d'animation (repos, marche, travail).
	model:SetAttribute("Anim", "breath")
	model:SetAttribute("AnimSeed", 0)
	model.Parent = plotModel

	local levelLabel = createLevelBillboard(head, def, level)

	return {
		kind = kind,
		level = level,
		model = model,
		humanoid = humanoid,
		root = root,
		leftShoulder = leftShoulder,
		rightShoulder = rightShoulder,
		leftHip = leftHip,
		rightHip = rightHip,
		levelLabel = levelLabel,
		nextActionAt = 0,
		actionUntil = 0,
		busy = false,
		alive = true,
		delivery = nil,
		walkGoal = nil,
		walkDeadline = 0,
	}
end

local function destroyRig(rig: EmployeeRig)
	rig.alive = false
	rig.busy = false
	rig.delivery = nil
	rig.walkGoal = nil
	if rig.model.Parent then
		rig.model:Destroy()
	end
end

-- Change la pose d'animation du PNJ (lue par le contrôleur client) sans réécrire l'attribut inutilement.
local function setAnim(rig: EmployeeRig, state: string)
	if rig.model:GetAttribute("Anim") ~= state then
		rig.model:SetAttribute("Anim", state)
	end
end

------------------------------------------------------------------------------
-- Déplacement (sans PathfindingService : points de passage fixes et mis en cache)
------------------------------------------------------------------------------

-- Position au sol (racine du PNJ) à partir d'un décalage local autour de centre de la parcelle.
local function localPoint(center: Vector3, offset: Vector3): Vector3
	return Vector3.new(center.X + offset.X, center.Y + 3, center.Z + offset.Z)
end

-- Demande à l'employé de marcher jusqu'à un point (horizontale uniquement).
local function beginWalk(session: Session, rig: EmployeeRig, target: Vector3, now: number)
	local root = rig.root
	-- Hauteur du Serveur conservée : certaines cibles (client) n'ont pas de Y fiable.
	local goal = Vector3.new(target.X, root.Position.Y, target.Z)
	rig.walkGoal = goal
	rig.walkDeadline = now + WALK_TIMEOUT
	if not rig.alive or not session.alive then
		return
	end
	rig.humanoid.WalkSpeed = Config.getEmployeeSpeed(rig.kind, rig.level) * session.speedMultiplier
	rig.humanoid:MoveTo(goal)
	setAnim(rig, "walk")
end

-- Fait avancer la marche en cours. Renvoie "moving", "arrived" ou "stopped".
-- En cas de blocage (délai dépassé), l'employé est replacé au point visé pour ne jamais bloquer
-- le service : le déplacement est alors considéré comme arrivé.
local function updateWalk(session: Session, rig: EmployeeRig, now: number): string
	local goal = rig.walkGoal
	if not goal then
		return "stopped"
	end
	if not session.alive or not rig.alive then
		rig.walkGoal = nil
		return "stopped"
	end
	local offset = rig.root.Position - goal
	if Vector3.new(offset.X, 0, offset.Z).Magnitude <= ARRIVE_DISTANCE then
		rig.walkGoal = nil
		return "arrived"
	end
	if now >= rig.walkDeadline then
		-- Bloqué par un meuble : on replace l'employé à destination.
		rig.model:PivotTo(CFrame.new(goal))
		rig.walkGoal = nil
		return "arrived"
	end
	return "moving"
end

------------------------------------------------------------------------------
-- IA du Chef : surveille les commandes et lance la cuisson
------------------------------------------------------------------------------

local function updateChef(session: Session, rig: EmployeeRig, now: number)
	if not rig.alive then
		return
	end
	if now < rig.actionUntil then
		-- Animation de travail en cours (le client la dessine à partir de l'attribut "Anim").
		return
	end
	if rig.model:GetAttribute("Anim") == "work" then
		setAnim(rig, "breath")
	end
	if now < rig.nextActionAt then
		return
	end
	local findCookableOrder = session.hooks.findCookableOrder
	if not findCookableOrder then
		return
	end
	local cookable = findCookableOrder()
	if not cookable then
		return
	end
	local startCooking = session.hooks.startCooking
	if startCooking and startCooking(cookable.ticketId, cookable.order) then
		-- Cuisson acceptée : animation de travail, puis délai selon le niveau du Chef.
		-- Le bonus de vitesse de Prestige réduit aussi le délai entre deux actions.
		rig.nextActionAt = now + Config.getEmployeeCooldown("chef", rig.level) / session.speedMultiplier
		rig.actionUntil = now + CHEF_WORK_TIME
		setAnim(rig, "work")
	else
		-- Four occupé ou présentoir plein : on réessaie très vite.
		rig.nextActionAt = now + CHEF_RETRY_DELAY
	end
end

------------------------------------------------------------------------------
-- IA du Serveur : prend une pizza prête et la porte au client
------------------------------------------------------------------------------

-- Avance la livraison en cours d'une étape (aucune attente : la boucle centrale rappelle
-- cette fonction tant que la marche n'est pas terminée).
local function advanceDelivery(session: Session, rig: EmployeeRig, delivery: Delivery, now: number)
	if not session.alive or not rig.alive then
		rig.delivery = nil
		rig.busy = false
		rig.walkGoal = nil
		return
	end
	local status = updateWalk(session, rig, now)
	if status == "moving" then
		return
	end
	if status == "stopped" then
		rig.delivery = nil
		rig.busy = false
		if rig.alive then
			setAnim(rig, "breath")
		end
		return
	end

	local phase = delivery.phase
	if phase == "toStand" then
		-- 1. Au présentoir : on prend la pizza prête (sinon le joueur l'a déjà prise, on rentre).
		local takeReady = session.hooks.takeReady
		if takeReady and takeReady(delivery.ticketId) then
			delivery.phase = "toWaypoint"
		else
			delivery.phase = "toWaypointBack"
		end
		beginWalk(session, rig, session.waiterWaypoint, now)
	elseif phase == "toWaypoint" then
		-- 2. Allée centrale, puis client.
		delivery.phase = "toTarget"
		beginWalk(session, rig, delivery.target, now)
	elseif phase == "toTarget" then
		-- 3. Service du client, puis retour par l'allée centrale jusqu'au poste.
		local deliver = session.hooks.deliver
		if deliver then
			deliver(delivery.ticketId)
		end
		rig.nextActionAt = now + Config.getEmployeeCooldown("serveur", rig.level) / session.speedMultiplier
		delivery.phase = "toWaypointBack"
		beginWalk(session, rig, session.waiterWaypoint, now)
	elseif phase == "toWaypointBack" then
		delivery.phase = "toHome"
		beginWalk(session, rig, session.waiterHome, now)
	else
		-- "toHome" : livraison terminée, l'employé reprend son repos.
		rig.delivery = nil
		rig.busy = false
		setAnim(rig, "breath")
	end
end

local function updateWaiter(session: Session, rig: EmployeeRig, now: number)
	if not rig.alive then
		return
	end
	local delivery = rig.delivery
	if delivery then
		advanceDelivery(session, rig, delivery, now)
		return
	end
	if rig.busy or now < rig.nextActionAt then
		return
	end
	local findDeliverable = session.hooks.findDeliverable
	if not findDeliverable then
		return
	end
	local deliverable = findDeliverable()
	if not deliverable then
		return
	end
	rig.busy = true
	rig.delivery = { ticketId = deliverable.ticketId, target = deliverable.target, phase = "toStand" }
	beginWalk(session, rig, session.waiterStand, now)
end

------------------------------------------------------------------------------
-- API publique (appelée par TycoonServer)
------------------------------------------------------------------------------

-- Crée la session d'employés d'une parcelle (aucun employé au départ : voir setEmployeeLevel).
function EmployeeService.createSession(plotModel: Model, center: Vector3, hooks: Hooks, plotKind: string?): Session
	local startup = plotKind == "startup"
	local session: Session = {
		plotModel = plotModel,
		center = center,
		hooks = hooks,
		chef = nil,
		serveur = nil,
		speedMultiplier = 1,
		alive = true,
		-- Points de passage précalculés une seule fois : aucun recalcul de trajet pendant le jeu.
		chefHome = localPoint(center, if startup then STARTUP_CHEF_HOME_OFFSET else CHEF_HOME_OFFSET),
		waiterHome = localPoint(center, if startup then STARTUP_WAITER_HOME_OFFSET else WAITER_HOME_OFFSET),
		waiterStand = localPoint(center, if startup then STARTUP_WAITER_STAND_OFFSET else WAITER_STAND_OFFSET),
		waiterWaypoint = localPoint(center, if startup then STARTUP_WAITER_WAYPOINT_OFFSET else WAITER_WAYPOINT_OFFSET),
	}
	table.insert(activeSessions, session)
	return session
end

-- Applique un niveau à un employé : 0 = pas recruté (PNJ retiré), 1..max = présent sur la parcelle.
local function applyLevel(
	session: Session,
	rig: EmployeeRig?,
	kind: Config.EmployeeKind,
	def: Config.EmployeeDef,
	level: number
): EmployeeRig?
	if level <= 0 then
		if rig then
			destroyRig(rig)
		end
		return nil
	end

	if rig and rig.alive then
		rig.level = level
		rig.humanoid.WalkSpeed = Config.getEmployeeSpeed(kind, level) * session.speedMultiplier
		rig.levelLabel.Text = string.format("%s · niv. %d", def.name, level)
		return rig
	end

	local position = if kind == "chef" then session.chefHome else session.waiterHome
	local newRig = createRig(session.plotModel, kind, def, level, position)
	newRig.humanoid.WalkSpeed = Config.getEmployeeSpeed(kind, level) * session.speedMultiplier
	return newRig
end

-- Applique un bonus permanent de vitesse aux employés (perks de Prestige, 1 = normal).
-- Le déplacement et le délai entre deux actions sont divisés par ce multiplicateur.
function EmployeeService.setSpeedMultiplier(session: Session, multiplier: number)
	if not session.alive then
		return
	end
	if type(multiplier) ~= "number" or multiplier ~= multiplier then
		return
	end
	session.speedMultiplier = math.clamp(multiplier, 0.5, 3)
	if session.chef and session.chef.alive then
		session.chef.humanoid.WalkSpeed = Config.getEmployeeSpeed("chef", session.chef.level) * session.speedMultiplier
	end
	if session.serveur and session.serveur.alive then
		session.serveur.humanoid.WalkSpeed = Config.getEmployeeSpeed("serveur", session.serveur.level)
			* session.speedMultiplier
	end
end

-- Met à jour le niveau d'un employé (recrutement, amélioration ou retrait) sur la parcelle.
-- kind vaut "chef" ou "serveur" ; un identifiant inconnu est ignoré sans erreur.
function EmployeeService.setEmployeeLevel(session: Session, kind: string, level: number)
	if not session.alive then
		return
	end
	local def = Config.getEmployee(kind)
	if not def or kind ~= "chef" and kind ~= "serveur" then
		return
	end
	local clamped = math.clamp(math.floor(level), 0, def.maxLevel)
	if kind == "chef" then
		session.chef = applyLevel(session, session.chef, "chef", def, clamped)
	else
		session.serveur = applyLevel(session, session.serveur, "serveur", def, clamped)
	end
end

-- Détruit les employés, leurs livraisons en cours et retire la session
-- (départ du propriétaire, parcelle libérée ou reset de Prestige).
function EmployeeService.destroySession(session: Session)
	if not session.alive then
		return
	end
	session.alive = false
	session.hooks = {}
	local index = table.find(activeSessions, session)
	if index then
		table.remove(activeSessions, index)
	end
	local chef = session.chef
	session.chef = nil
	if chef then
		destroyRig(chef)
	end
	local serveur = session.serveur
	session.serveur = nil
	if serveur then
		destroyRig(serveur)
	end
end

------------------------------------------------------------------------------
-- Boucle unique de l'IA : le Chef cuit, le Serveur livre
------------------------------------------------------------------------------

task.spawn(function()
	local tick = 0
	while true do
		task.wait(TICK_SECONDS)
		local now = os.clock()
		tick += 1
		-- Copie de la liste : une session peut être détruite pendant le parcours.
		local sessions = table.clone(activeSessions)
		for sessionIndex, session in sessions do
			if session.alive then
				-- Étalement : un rôle par tic et par session, en alternant selon la session.
				if (tick + sessionIndex) % 2 == 0 then
					local chef = session.chef
					if chef and chef.alive then
						updateChef(session, chef, now)
					end
				else
					local serveur = session.serveur
					if serveur and serveur.alive then
						updateWaiter(session, serveur, now)
					end
				end
			end
		end
	end
end)

return EmployeeService
