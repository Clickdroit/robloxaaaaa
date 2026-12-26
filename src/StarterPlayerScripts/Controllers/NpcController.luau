--!strict
--[[
	NpcController (contrôleur client)
	Gère les PNJ (clients et employés) côté client, sans aucune décision de jeu :
	- désactive les HumanoidStateType inutiles sur les Humanoids des PNJ ajoutés dans Workspace.Plots
	  (Humanoid:SetStateEnabled ne se réplique pas du serveur vers le client) ;
	- anime localement les membres (Motor6D.C0) des PNJ proches de la caméra, à partir de
	  l'attribut « Anim » posé par le serveur sur le Model et de « AnimSeed » pour le décalage de
	  phase. Le serveur n'anime plus les membres : il ne réplique plus les C0 à 20 Hz.
	  Aucun Animator ni AnimationTrack n'est créé : l'animation reste procédurale (comme avant),
	  mais elle est calculée uniquement chez le client, pour les PNJ à moins de 90 studs de la caméra.
	Tout est local au client : rien n'est renvoyé au serveur.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local NpcController = {}

-- Même liste que CustomerService / EmployeeService (SetStateEnabled ne se réplique pas).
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

-- Réglages de l'animation locale.
local ANIM_DISTANCE = 90 -- même portée que les BillboardGui des PNJ (studs)
local ANIM_DISTANCE_SQ = ANIM_DISTANCE * ANIM_DISTANCE
local TICK = 1 / 30 -- tic de base : 30 Hz
local BUCKETS = 2 -- chaque PNJ est animé un tic sur deux, soit 15 Hz, étalé entre les PNJ
local LIMB_EPSILON = 0.005 -- un membre n'est réécrit que si son angle change vraiment

-- Angles des poses (en radians), identiques aux anciennes poses serveur.
local SEATED_HIP = math.rad(85)
local SEATED_LEFT_ARM = math.rad(75)
local SEATED_RIGHT_ARM = math.rad(80)
local EAT_ARM = math.rad(65)
local WORK_ARM = math.rad(72)

type Limb = {
	joint: Motor6D,
	baseC0: CFrame,
	angle: number,
}

type TrackedNpc = {
	humanoid: Humanoid,
	model: Model,
	root: BasePart?,
	leftShoulder: Limb?,
	rightShoulder: Limb?,
	leftHip: Limb?,
	rightHip: Limb?,
	ready: boolean,
	nearApplied: boolean, -- désactivation des états réappliquée quand le PNJ approche
}

local tracked: { [Humanoid]: TrackedNpc } = {} -- index : Humanoid -> entrée suivie
local nextSlot = 0
local initialized = false

-- Groupes (buckets) : un groupe par slot, créé une seule fois au chargement.
-- Un tic ne parcourt que le groupe à traiter, pas toute la table tracked.
local buckets: { [number]: { [Humanoid]: TrackedNpc } } = {}
for i = 0, BUCKETS - 1 do
	buckets[i] = {}
end

-- Applique la désactivation des états inutiles (non répliquée par le serveur).
local function disableStates(humanoid: Humanoid)
	for _, state in DISABLED_STATES do
		humanoid:SetStateEnabled(state, false)
	end
end

-- Retire un PNJ de l'index et de son groupe (bucket).
-- Sans effet s'il est déjà retiré. Ne dépend pas du champ slot : une entrée
-- incomplète est nettoyée elle aussi. Il n'y a que deux groupes à parcourir.
local function removeHumanoid(humanoid: Humanoid)
	tracked[humanoid] = nil
	for _, slotBucket in buckets do
		slotBucket[humanoid] = nil
	end
end

local function registerHumanoid(humanoid: Humanoid)
	-- Inscription unique : un Humanoid déjà suivi n'est jamais ajouté deux fois.
	if tracked[humanoid] then
		return
	end
	disableStates(humanoid)
	local model = humanoid.Parent
	if not model or not model:IsA("Model") then
		return
	end
	nextSlot += 1
	local slot = nextSlot % BUCKETS
	local npc: TrackedNpc = {
		humanoid = humanoid,
		model = model,
		root = nil,
		leftShoulder = nil,
		rightShoulder = nil,
		leftHip = nil,
		rightHip = nil,
		ready = false,
		nearApplied = false,
	}
	tracked[humanoid] = npc
	buckets[slot][humanoid] = npc
end

local function makeLimb(torso: BasePart, name: string): Limb?
	local joint = torso:FindFirstChild(name)
	if joint and joint:IsA("Motor6D") then
		return { joint = joint, baseC0 = joint.C0, angle = 0 }
	end
	return nil
end

-- Récupère une seule fois la racine et les quatre jointures d'animation du PNJ.
-- Renvoie false tant que les pièces ne sont pas toutes répliquées (on réessaie au tic suivant).
local function prepareNpc(npc: TrackedNpc): boolean
	if npc.ready then
		return true
	end
	local model = npc.model
	local root = model:FindFirstChild("HumanoidRootPart")
	local torso = model:FindFirstChild("Torso")
	if not (root and root:IsA("BasePart") and torso and torso:IsA("BasePart")) then
		return false
	end
	local leftShoulder = makeLimb(torso, "Left Shoulder")
	local rightShoulder = makeLimb(torso, "Right Shoulder")
	local leftHip = makeLimb(torso, "Left Hip")
	local rightHip = makeLimb(torso, "Right Hip")
	if not (leftShoulder and rightShoulder and leftHip and rightHip) then
		return false
	end
	npc.root = root
	npc.leftShoulder = leftShoulder
	npc.rightShoulder = rightShoulder
	npc.leftHip = leftHip
	npc.rightHip = rightHip
	npc.ready = true
	return true
end

-- Pivote un membre autour de son épaule ou de sa hanche (modification locale au client).
local function setLimb(limb: Limb, angle: number)
	if math.abs(limb.angle - angle) < LIMB_EPSILON then
		return
	end
	limb.angle = angle
	limb.joint.C0 = limb.baseC0 * CFrame.Angles(angle, 0, 0)
end

-- Applique la pose correspondant à l'état d'animation choisi par le serveur.
-- Un PNJ au repos (angles déjà à 0) ne provoque aucune écriture.
local function applyPose(npc: TrackedNpc, state: string, now: number, seed: number)
	local leftShoulder = npc.leftShoulder :: Limb
	local rightShoulder = npc.rightShoulder :: Limb
	local leftHip = npc.leftHip :: Limb
	local rightHip = npc.rightHip :: Limb
	if state == "walk" then
		local swing = math.sin(now * 9 + seed * 1.7) * 0.55
		setLimb(leftHip, swing)
		setLimb(rightHip, -swing)
		setLimb(leftShoulder, -swing * 0.7)
		setLimb(rightShoulder, swing * 0.7)
	elseif state == "seated" then
		setLimb(leftHip, SEATED_HIP)
		setLimb(rightHip, SEATED_HIP)
		setLimb(leftShoulder, SEATED_LEFT_ARM)
		setLimb(rightShoulder, SEATED_RIGHT_ARM)
	elseif state == "eatSeated" then
		local bob = math.sin(now * 7) * 0.12
		setLimb(leftHip, SEATED_HIP)
		setLimb(rightHip, SEATED_HIP)
		setLimb(leftShoulder, SEATED_LEFT_ARM + bob)
		setLimb(rightShoulder, SEATED_RIGHT_ARM - bob)
	elseif state == "eatStanding" then
		local bob = math.sin(now * 7) * 0.15
		setLimb(leftHip, 0)
		setLimb(rightHip, 0)
		setLimb(leftShoulder, EAT_ARM + bob)
		setLimb(rightShoulder, EAT_ARM - bob)
	elseif state == "work" then
		local bob = math.sin(now * 12) * 0.25
		setLimb(leftHip, 0)
		setLimb(rightHip, 0)
		setLimb(leftShoulder, WORK_ARM + bob)
		setLimb(rightShoulder, WORK_ARM - bob)
	elseif state == "breath" then
		local breath = math.sin(now * 2) * 0.05
		setLimb(leftHip, 0)
		setLimb(rightHip, 0)
		setLimb(leftShoulder, breath)
		setLimb(rightShoulder, -breath)
	else
		-- "idle" : debout, bras le long du corps.
		setLimb(leftHip, 0)
		setLimb(rightHip, 0)
		setLimb(leftShoulder, 0)
		setLimb(rightShoulder, 0)
	end
end

-- Un tic d'animation : ne parcourt et ne traite qu'un groupe (bucket) de PNJ (étalement),
-- et seulement ceux qui sont à portée de la caméra. Les PNJ en réserve (« off ») sont ignorés.
local function step(now: number, bucket: number)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local npcs = buckets[bucket]
	local cameraPos = camera.CFrame.Position
	for humanoid, npc in npcs do
		if not humanoid.Parent or not npc.model.Parent then
			-- Retrait pendant le parcours : en Lua, effacer la clé en cours est sûr
			-- et ne saute aucun autre PNJ (aucune table n'est modifiée en dehors des retraits).
			removeHumanoid(humanoid)
			continue
		end
		local stateValue = npc.model:GetAttribute("Anim")
		if stateValue == "off" then
			continue
		end
		if not prepareNpc(npc) then
			continue
		end
		local root = npc.root :: BasePart
		local delta = root.Position - cameraPos
		if delta:Dot(delta) > ANIM_DISTANCE_SQ then
			continue
		end
		if not npc.nearApplied then
			-- Le changement de propriétaire réseau peut réactiver des états : on les recoupe
			-- une fois quand le PNJ entre dans le champ d'animation.
			disableStates(humanoid)
			npc.nearApplied = true
		end
		local seedValue = npc.model:GetAttribute("AnimSeed")
		local seed = if type(seedValue) == "number" then seedValue else 0
		local state = if type(stateValue) == "string" then stateValue else "idle"
		applyPose(npc, state, now, seed)
	end
end

-- Branche le gestionnaire sur Workspace.Plots (PNJ déjà présents et nouveaux PNJ).
function NpcController.init()
	if initialized then
		return
	end
	initialized = true
	local plotsFolder = Workspace:WaitForChild("Plots")

	local function registerFrom(instance: Instance)
		if instance:IsA("Humanoid") then
			registerHumanoid(instance)
		elseif instance:IsA("Model") then
			local humanoid = instance:FindFirstChildOfClass("Humanoid")
			if humanoid then
				registerHumanoid(humanoid)
			end
		end
	end

	for _, descendant in plotsFolder:GetDescendants() do
		registerFrom(descendant)
	end
	plotsFolder.DescendantAdded:Connect(registerFrom)
	plotsFolder.DescendantRemoving:Connect(function(instance: Instance)
		if instance:IsA("Humanoid") then
			removeHumanoid(instance)
		end
	end)

	-- Boucle d'animation locale : tic à 30 Hz, un seau de PNJ sur deux (15 Hz par PNJ).
	local accumulator = 0
	local bucket = 0
	RunService.Heartbeat:Connect(function(dt: number)
		accumulator += dt
		if accumulator < TICK then
			return
		end
		-- Au plus un tic de retard : pas de rafale après une saccade.
		accumulator = if accumulator > TICK * 2 then 0 else accumulator - TICK
		bucket = (bucket + 1) % BUCKETS
		step(os.clock(), bucket)
	end)
end

return NpcController
