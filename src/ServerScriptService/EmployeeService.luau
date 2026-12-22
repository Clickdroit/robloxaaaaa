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
]]

local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local EmployeeService = {}

-- Les employés partagent le groupe de collision des clients : ils ne gênent ni les joueurs
-- ni les clients, mais restent posés sur le décor.
local CUSTOMER_GROUP = "Customers"

pcall(function()
	PhysicsService:RegisterCollisionGroup(CUSTOMER_GROUP)
end)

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
export type Hooks = {
	-- Chef : prochaine commande à cuire (client en attente, ni en cuisson, ni prête, ni prise).
	findCookableOrder: () -> CookableOrder?,
	-- Chef : lance la cuisson au four. Renvoie false si le four est occupé ou le présentoir plein.
	startCooking: (ticketId: number, order: Config.Order) -> boolean,
	-- Serveur : pizza prête dont le client attend toujours (target = position d'approche du client).
	findDeliverable: () -> DeliverableOrder?,
	-- Serveur : retire la pizza du présentoir et la prend en charge.
	takeReady: (ticketId: number) -> boolean,
	-- Serveur : sert le client correspondant. Renvoie false s'il n'attend plus.
	deliver: (ticketId: number) -> boolean,
}

type Limb = {
	joint: Motor6D,
	baseC0: CFrame,
	currentAngle: number,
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
}

export type Session = {
	plotModel: Model,
	center: Vector3,
	hooks: Hooks,
	chef: EmployeeRig?,
	serveur: EmployeeRig?,
	speedMultiplier: number, -- bonus permanent de vitesse (perks de Prestige)
	alive: boolean,
}

------------------------------------------------------------------------------
-- Réglages de déplacement et apparence
------------------------------------------------------------------------------

local TICK_SECONDS = 0.1 -- période de la boucle de l'IA (secondes)
local WALK_TIMEOUT = 6 -- délai maximal pour atteindre un point avant de replacer le PNJ (secondes)
local ARRIVE_DISTANCE = 1.4 -- distance horizontale considérée comme « arrivé » (studs)
local CHEF_WORK_TIME = 1.0 -- durée de l'animation du Chef quand il lance une cuisson (secondes)

-- Positions locales par rapport au centre de la parcelle (axe Z vers l'avant).
local CHEF_HOME_OFFSET = Vector3.new(-3.6, 0, -0.8) -- devant le four, à gauche
local WAITER_HOME_OFFSET = Vector3.new(8.5, 0, 0.6) -- devant le présentoir
local WAITER_STAND_OFFSET = Vector3.new(8.5, 0, -1.3) -- au ras du présentoir pour prendre la pizza
local WAITER_WAYPOINT_OFFSET = Vector3.new(1.2, 0, 3.2) -- allée centrale, loin des obstacles

local COLOR_SKIN = Color3.fromRGB(232, 190, 156)
local COLOR_HAIR = Color3.fromRGB(72, 48, 34)
local COLOR_CHEF_COAT = Color3.fromRGB(242, 238, 228)
local COLOR_CHEF_HAT = Color3.fromRGB(250, 248, 242)
local COLOR_CHEF_PANTS = Color3.fromRGB(58, 56, 64)
local COLOR_WAITER_VEST = Color3.fromRGB(40, 36, 44)
local COLOR_WAITER_SLEEVE = Color3.fromRGB(242, 238, 228)
local COLOR_WAITER_PANTS = Color3.fromRGB(32, 30, 38)
local COLOR_BOW_TIE = Color3.fromRGB(198, 48, 42)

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
	return { joint = joint, baseC0 = joint.C0, currentAngle = 0 }
end

-- Soude un accessoire (toque, nœud papillon) sur une partie du corps pour qu'il suive les mouvements.
local function weldAccessory(part0: BasePart, accessory: BasePart)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = part0
	weld.Part1 = accessory
	weld.Parent = accessory
end

-- Texte au-dessus de la tête de l'employé : « Chef · niv. 2 ».
local function createLevelBillboard(head: BasePart, kind: Config.EmployeeKind, level: number): TextLabel
	local def = Config.Employees[kind]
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
local function createRig(plotModel: Model, kind: Config.EmployeeKind, level: number, position: Vector3): EmployeeRig
	local def = Config.Employees[kind]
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
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	humanoid.Parent = model

	model.PrimaryPart = root
	model.Parent = plotModel

	local levelLabel = createLevelBillboard(head, kind, level)
	levelLabel.Text = string.format("%s · niv. %d", def.name, level)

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
	}
end

local function destroyRig(rig: EmployeeRig)
	rig.alive = false
	rig.busy = false
	if rig.model.Parent then
		rig.model:Destroy()
	end
end

------------------------------------------------------------------------------
-- Animation du PNJ
------------------------------------------------------------------------------

local function setLimb(limb: Limb, angle: number)
	if math.abs(limb.currentAngle - angle) < 0.001 then
		return
	end
	limb.currentAngle = angle
	limb.joint.C0 = limb.baseC0 * CFrame.Angles(angle, 0, 0)
end

-- Anime les membres : marche, travail du Chef, ou repos.
local function updateLimbs(rig: EmployeeRig, now: number)
	local t = now * 9
	if rig.humanoid.MoveDirection.Magnitude > 0.1 then
		local swing = math.sin(t) * 0.55
		setLimb(rig.leftHip, swing)
		setLimb(rig.rightHip, -swing)
		setLimb(rig.leftShoulder, -swing * 0.7)
		setLimb(rig.rightShoulder, swing * 0.7)
	elseif now < rig.actionUntil then
		-- Le Chef « travaille » : les deux bras vont et viennent devant lui.
		local bob = math.sin(now * 12) * 0.25
		setLimb(rig.leftHip, 0)
		setLimb(rig.rightHip, 0)
		setLimb(rig.leftShoulder, math.rad(72) + bob)
		setLimb(rig.rightShoulder, math.rad(72) - bob)
	else
		local breath = math.sin(now * 2) * 0.05
		setLimb(rig.leftHip, 0)
		setLimb(rig.rightHip, 0)
		setLimb(rig.leftShoulder, breath)
		setLimb(rig.rightShoulder, -breath)
	end
end

------------------------------------------------------------------------------
-- Déplacement
------------------------------------------------------------------------------

-- Position au sol (racine du PNJ) à partir d'un décalage local autour du centre de la parcelle.
local function localPoint(center: Vector3, offset: Vector3): Vector3
	return Vector3.new(center.X + offset.X, center.Y + 3, center.Z + offset.Z)
end

-- Fait marcher l'employé jusqu'à un point (horizontale uniquement) et attend qu'il arrive.
-- En cas de blocage (délai dépassé), l'employé est replacé au point visé pour ne jamais bloquer
-- le service. Renvoie false seulement si la session ou l'employé vient d'être détruit.
local function walkTo(session: Session, rig: EmployeeRig, target: Vector3, timeout: number): boolean
	if not session.alive or not rig.alive then
		return false
	end
	local root = rig.root
	rig.humanoid.WalkSpeed = Config.getEmployeeSpeed(rig.kind, rig.level) * session.speedMultiplier
	local goal = Vector3.new(target.X, root.Position.Y, target.Z)
	rig.humanoid:MoveTo(goal)
	local deadline = os.clock() + timeout
	while session.alive and rig.alive do
		local offset = root.Position - goal
		if Vector3.new(offset.X, 0, offset.Z).Magnitude <= ARRIVE_DISTANCE then
			return true
		end
		if os.clock() >= deadline then
			-- Bloqué par un meuble : on replace l'employé à destination.
			rig.model:PivotTo(CFrame.new(goal))
			return true
		end
		task.wait(0.1)
	end
	return false
end

------------------------------------------------------------------------------
-- IA du Chef : surveille les commandes et lance la cuisson
------------------------------------------------------------------------------

local function updateChef(session: Session, rig: EmployeeRig, now: number)
	if not rig.alive or now < rig.nextActionAt then
		return
	end
	local cookable = session.hooks.findCookableOrder()
	if not cookable then
		return
	end
	if session.hooks.startCooking(cookable.ticketId, cookable.order) then
		-- Cuisson acceptée : animation de travail, puis délai selon le niveau du Chef.
		-- Le bonus de vitesse de Prestige réduit aussi le délai entre deux actions.
		rig.nextActionAt = now + Config.getEmployeeCooldown("chef", rig.level) / session.speedMultiplier
		rig.actionUntil = now + CHEF_WORK_TIME
	else
		-- Four occupé ou présentoir plein : on réessaie très vite.
		rig.nextActionAt = now + 0.5
	end
end

------------------------------------------------------------------------------
-- IA du Serveur : prend une pizza prête et la porte au client
------------------------------------------------------------------------------

-- Trajet complet d'une livraison (dans sa propre tâche pour ne pas bloquer la boucle).
local function runDelivery(session: Session, rig: EmployeeRig, deliverable: DeliverableOrder)
	local center = session.center
	local home = localPoint(center, WAITER_HOME_OFFSET)
	local standPoint = localPoint(center, WAITER_STAND_OFFSET)
	local waypoint = localPoint(center, WAITER_WAYPOINT_OFFSET)

	-- 1. Va au présentoir prendre la pizza.
	local ok = walkTo(session, rig, standPoint, WALK_TIMEOUT)
	if ok and session.alive and rig.alive then
		if session.hooks.takeReady(deliverable.ticketId) then
			-- 2. Porte la pizza au client en passant par l'allée centrale.
			ok = walkTo(session, rig, waypoint, WALK_TIMEOUT)
			if ok then
				ok = walkTo(session, rig, deliverable.target, WALK_TIMEOUT)
			end
			if ok and session.alive and rig.alive then
				session.hooks.deliver(deliverable.ticketId)
				rig.nextActionAt = os.clock()
					+ Config.getEmployeeCooldown("serveur", rig.level) / session.speedMultiplier
			end
		end
	end

	-- 3. Retour au poste (seulement si l'employé existe encore).
	if session.alive and rig.alive then
		if walkTo(session, rig, waypoint, WALK_TIMEOUT) then
			walkTo(session, rig, home, WALK_TIMEOUT)
		end
	end
	rig.busy = false
end

local function updateWaiter(session: Session, rig: EmployeeRig, now: number)
	if not rig.alive or rig.busy or now < rig.nextActionAt then
		return
	end
	local deliverable = session.hooks.findDeliverable()
	if not deliverable then
		return
	end
	rig.busy = true
	task.spawn(runDelivery, session, rig, deliverable)
end

------------------------------------------------------------------------------
-- API publique (appelée par TycoonServer)
------------------------------------------------------------------------------

-- Crée la session d'employés d'une parcelle (aucun employé au départ : voir setEmployeeLevel).
function EmployeeService.createSession(plotModel: Model, center: Vector3, hooks: Hooks): Session
	local session: Session = {
		plotModel = plotModel,
		center = center,
		hooks = hooks,
		chef = nil,
		serveur = nil,
		speedMultiplier = 1,
		alive = true,
	}
	table.insert(activeSessions, session)
	return session
end

-- Applique un niveau à un employé : 0 = pas recruté (PNJ retiré), 1..max = présent sur la parcelle.
local function applyLevel(session: Session, rig: EmployeeRig?, kind: Config.EmployeeKind, level: number): EmployeeRig?
	local def = Config.Employees[kind]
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

	local offset = if kind == "chef" then CHEF_HOME_OFFSET else WAITER_HOME_OFFSET
	local position = localPoint(session.center, offset)
	local newRig = createRig(session.plotModel, kind, level, position)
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
		session.chef = applyLevel(session, session.chef, "chef", clamped)
	else
		session.serveur = applyLevel(session, session.serveur, "serveur", clamped)
	end
end

-- Détruit les employés et retire la session (départ du propriétaire, parcelle libérée).
function EmployeeService.destroySession(session: Session)
	if not session.alive then
		return
	end
	session.alive = false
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
	while true do
		task.wait(TICK_SECONDS)
		local now = os.clock()
		-- Copie de la liste : une session peut être détruite pendant le parcours.
		local sessions = table.clone(activeSessions)
		for _, session in sessions do
			if session.alive then
				local chef = session.chef
				if chef then
					updateChef(session, chef, now)
					if chef.alive then
						updateLimbs(chef, now)
					end
				end
				local serveur = session.serveur
				if serveur then
					updateWaiter(session, serveur, now)
					if serveur.alive then
						updateLimbs(serveur, now)
					end
				end
			end
		end
	end
end)

return EmployeeService
