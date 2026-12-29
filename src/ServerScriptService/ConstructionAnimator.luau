--!strict
--[[
	ConstructionAnimator (module serveur)
	Rendu progressif des constructions du chantier : révèle les pièces du modèle final étape
	par étape, avec un fondu court et une petite poussière de chantier.

	Le modèle final est construit et la possession enregistrée par ConstructionService avant
	toute animation : l'animation est purement visuelle et non bloquante (une tâche par
	construction, sur la seule parcelle concernée). Les pièces des étapes futures sont masquées
	avant que le modèle rejoigne la parcelle (aucun flash du bâtiment complet). Les lumières,
	particules et SurfaceGui/BillboardGui des pièces masquées sont coupés puis rétablis.

	Garanties :
	- un seul déroulé actif par parcelle et par construction (pas de doublon sur un
	  rafraîchissement ou un second déclenchement) ;
	- les collisions et requêtes de rayon d'une pièce ne reviennent qu'à la fin de son fondu
	  (une pièce encore presque invisible ne bloque jamais le joueur) ;
	- à la fin, à l'interruption ou en cas d'erreur, l'état final exact des pièces est
	  réappliqué tant que la parcelle existe (une construction payée n'est jamais laissée
	  invisible ou bloquante) ;
	- à la destruction de la parcelle (départ, Prestige), cancelPlot arrête les tâches et
	  annule les fondus sans toucher au modèle condamné ;
	- à la reconnexion, ConstructionService.ensureOwned reconstruit directement l'état final
	  sans rejouer d'animation.

	Module serveur uniquement : le client ne choisit ni les étapes, ni leur ordre, ni leur
	durée (tout vient de ConstructionProgression et de ce module).
]]

local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local ConstructionProgression = require(script.Parent:WaitForChild("ConstructionProgression"))

local ConstructionAnimator = {}

-- Couleur de la poussière de chantier (pierre claire, cohérente avec le sol du chantier).
local COLOR_DUST = Color3.fromRGB(204, 186, 158)
local DUST_LIFETIME = 1.2

type EffectState = {
	instance: Instance,
	enabled: boolean,
}

type PartState = {
	part: BasePart,
	stage: number, -- étape (1 à N) où la pièce apparaît
	transparency: number,
	canCollide: boolean,
	canQuery: boolean,
	castShadow: boolean,
	effects: { EffectState },
}

type Job = {
	cancelled: boolean,
	started: boolean,
	playback: ConstructionProgression.Playback?,
	revealPlan: { ConstructionProgression.RevealStage }?,
	model: Model,
	parts: { PartState },
	tweens: { Tween },
	cleanup: { Instance }, -- poussières temporaires (retirées par Debris ou à l'annulation)
}

type PlotJobs = { [string]: Job }

-- Déroulés actifs par parcelle (clé = table PlotData), puis par identifiant de construction.
local jobs: { [any]: PlotJobs } = {}

local function isEffect(instance: Instance): boolean
	return instance:IsA("PointLight")
		or instance:IsA("SpotLight")
		or instance:IsA("SurfaceLight")
		or instance:IsA("ParticleEmitter")
		or instance:IsA("Fire")
		or instance:IsA("Smoke")
		or instance:IsA("Sparkles")
		or instance:IsA("SurfaceGui")
		or instance:IsA("BillboardGui")
end

local function isEnabled(instance: Instance): boolean
	local ok, value = pcall(function()
		return (instance :: any).Enabled
	end)
	return ok and value == true
end

local function setEnabled(instance: Instance, enabled: boolean)
	pcall(function()
		(instance :: any).Enabled = enabled
	end)
end

-- Masque une pièce et coupe ses effets (les pièces des étapes futures sont invisibles,
-- sans collision, sans ombre et sans lumière).
local function hidePart(state: PartState)
	local part = state.part
	part.Transparency = 1
	part.CanCollide = false
	part.CanQuery = false
	part.CastShadow = false
	for _, effect in state.effects do
		setEnabled(effect.instance, false)
	end
end

local function cancelTweens(job: Job)
	for _, tween in job.tweens do
		pcall(function()
			tween:Cancel()
		end)
	end
	table.clear(job.tweens)
end

-- Remet une pièce dans son état final exact (transparence, collisions, ombre, effets).
local function restorePart(state: PartState)
	local part = state.part
	part.Transparency = state.transparency
	part.CanCollide = state.canCollide
	part.CanQuery = state.canQuery
	part.CastShadow = state.castShadow
	for _, effect in state.effects do
		if effect.instance.Parent ~= nil then
			setEnabled(effect.instance, effect.enabled)
		end
	end
end

local function restoreAll(job: Job)
	cancelTweens(job)
	for _, state in job.parts do
		if state.part.Parent ~= nil then
			restorePart(state)
		end
	end
end

local function finishJob(data: any, constructionId: string, job: Job)
	local dataJobs = jobs[data]
	if dataJobs ~= nil and dataJobs[constructionId] == job then
		dataJobs[constructionId] = nil
		if next(dataJobs) == nil then
			jobs[data] = nil
		end
	end
	table.clear(job.tweens)
	-- Les poussières restantes sont retirées automatiquement par Debris (durée très courte).
	table.clear(job.cleanup)
end

-- Petite poussière discrète au sommet des pièces qui viennent d'apparaître : une seule
-- gerbe de quelques particules, sans lumière ni texture personnalisée.
local function spawnDust(job: Job, parts: { BasePart })
	local count = 0
	local sumX, sumZ = 0, 0
	local topY = -math.huge
	for _, part in parts do
		if part.Parent ~= nil then
			local position = part.Position
			sumX += position.X
			sumZ += position.Z
			topY = math.max(topY, position.Y + part.Size.Y / 2)
			count += 1
		end
	end
	local parent = job.model.Parent
	if count == 0 or parent == nil then
		return
	end

	local anchor = Instance.new("Part")
	anchor.Name = "BuildDust"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanTouch = false
	anchor.CanQuery = false
	anchor.CastShadow = false
	anchor.Massless = true
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Position = Vector3.new(sumX / count, topY + 0.35, sumZ / count)

	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "Dust"
	emitter.Enabled = true
	emitter.Rate = 0
	emitter.Lifetime = NumberRange.new(0.35, 0.6)
	emitter.SpreadAngle = Vector2.new(70, 70)
	emitter.EmissionDirection = Enum.NormalId.Top
	emitter.Speed = NumberRange.new(1.2, 2.6)
	emitter.Acceleration = Vector3.new(0, 1.4, 0)
	emitter.Drag = 1.6
	emitter.RotSpeed = NumberRange.new(-90, 90)
	emitter.LightEmission = 0
	emitter.LightInfluence = 1
	emitter.Color = ColorSequence.new(COLOR_DUST)
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.5),
		NumberSequenceKeypoint.new(1, 0.95),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Parent = anchor
	anchor.Parent = parent
	emitter:Emit(5)
	table.insert(job.cleanup, anchor)
	Debris:AddItem(anchor, DUST_LIFETIME)
end

-- Révèle les pièces de l'étape : ombre et effets rétablis tout de suite, fondu de la
-- transparence vers la valeur finale sur la durée de l'étape. Les collisions et les requêtes
-- de rayon ne sont rétablies qu'à la fin du fondu : une pièce encore presque invisible ne
-- bloque jamais le joueur qui se tient sur la parcelle.
local function revealStage(job: Job, stageIndex: number, stage: ConstructionProgression.RevealStage)
	local revealed: { BasePart } = {}
	local pendingCollision: { PartState } = {}
	for _, state in job.parts do
		local part = state.part
		if state.stage == stageIndex and part.Parent ~= nil then
			part.CastShadow = state.castShadow
			for _, effect in state.effects do
				setEnabled(effect.instance, effect.enabled)
			end
			if state.transparency >= 1 then
				-- Pièce d'origine invisible (repère, décor masqué) : elle reste invisible, ne
				-- déclenche ni fondu ni poussière et retrouve tout de suite ses collisions d'origine.
				part.Transparency = state.transparency
				part.CanCollide = state.canCollide
				part.CanQuery = state.canQuery
			else
				part.Transparency = 1
				local tween = TweenService:Create(
					part,
					TweenInfo.new(stage.duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ Transparency = state.transparency }
				)
				table.insert(job.tweens, tween)
				tween:Play()
				table.insert(revealed, part)
				table.insert(pendingCollision, state)
			end
		end
	end
	if #revealed > 0 then
		spawnDust(job, revealed)
	end
	if #pendingCollision > 0 then
		task.delay(stage.duration, function()
			if job.cancelled then
				return
			end
			for _, state in pendingCollision do
				local part = state.part
				if part.Parent ~= nil then
					part.CanCollide = state.canCollide
					part.CanQuery = state.canQuery
				end
			end
		end)
	end
end

-- Prépare l'animation progressive d'un modèle final (idéalement pas encore parenté à la
-- parcelle) : toutes les pièces sont masquées et les effets coupés, puis le déroulé est
-- enregistré. Renvoie true si le modèle sera animé (appeler start après l'avoir parenté).
-- Un seul déroulé par parcelle et construction : une animation en cours n'est jamais doublée.
function ConstructionAnimator.prepare(data: any, constructionId: string, model: Model): boolean
	local plan = ConstructionProgression.getPlan(constructionId)
	if plan == nil or #plan == 0 then
		return false
	end
	local dataJobs = jobs[data]
	if dataJobs ~= nil and dataJobs[constructionId] ~= nil then
		return false
	end

	local parts: { PartState } = {}
	local partNames: { string } = {}
	local ok, err = pcall(function()
		for _, descendant in model:GetDescendants() do
			if descendant:IsA("BasePart") then
				local stage = ConstructionProgression.getStageForPart(constructionId, descendant.Name) or #plan
				local effects: { EffectState } = {}
				for _, child in descendant:GetDescendants() do
					if isEffect(child) then
						table.insert(effects, { instance = child, enabled = isEnabled(child) })
					end
				end
				table.insert(parts, {
					part = descendant,
					stage = stage,
					transparency = descendant.Transparency,
					canCollide = descendant.CanCollide,
					canQuery = descendant.CanQuery,
					castShadow = descendant.CastShadow,
					effects = effects,
				})
				table.insert(partNames, descendant.Name)
			end
		end
	end)
	if not ok then
		warn(string.format("Construction %s : lecture du modèle impossible (%s)", constructionId, tostring(err)))
		return false
	end
	if #parts == 0 then
		return false
	end
	local revealPlan = ConstructionProgression.buildRevealPlan(constructionId, partNames)
	local playback = ConstructionProgression.createPlayback(constructionId)
	if revealPlan == nil or playback == nil then
		return false
	end

	local job: Job = {
		cancelled = false,
		started = false,
		playback = playback,
		revealPlan = revealPlan,
		model = model,
		parts = parts,
		tweens = {},
		cleanup = {},
	}
	-- Masque toutes les pièces avant que le modèle rejoigne la parcelle : le bâtiment
	-- complet n'est jamais répliqué aux clients, même une seule image.
	for _, state in parts do
		hidePart(state)
	end
	if dataJobs == nil then
		dataJobs = {}
		jobs[data] = dataJobs
	end
	dataJobs[constructionId] = job
	return true
end

-- Démarre le déroulé préparé (non bloquant : le déroulé tourne dans sa propre tâche).
-- À la fin, à l'interruption ou en cas d'erreur, l'état final exact est réappliqué tant que
-- la parcelle existe : une construction payée n'est jamais laissée invisible ou bloquante.
function ConstructionAnimator.start(data: any, constructionId: string)
	local dataJobs = jobs[data]
	if dataJobs == nil then
		return
	end
	local job = dataJobs[constructionId]
	if job == nil or job.started then
		return
	end
	job.started = true
	local playback = job.playback
	local revealPlan = job.revealPlan
	if playback == nil or revealPlan == nil then
		restoreAll(job)
		finishJob(data, constructionId, job)
		return
	end

	local ownerName = "?"
	local ownerOk, owner = pcall(function()
		return (data :: any).owner
	end)
	if ownerOk and owner ~= nil then
		ownerName = tostring((owner :: any).Name)
	end

	task.spawn(function()
		local driveOk, driveErr = pcall(function()
			ConstructionProgression.drive(playback, revealPlan, {
				wait = function(seconds: number)
					task.wait(seconds)
				end,
				isCancelled = function(): boolean
					return job.cancelled or job.model.Parent == nil or data.model == nil or data.model.Parent == nil
				end,
				reveal = function(stage: ConstructionProgression.RevealStage, index: number)
					if not job.cancelled then
						revealStage(job, index, stage)
					end
				end,
				onError = function(stage: ConstructionProgression.RevealStage, _index: number, err: any)
					warn(
						string.format(
							"Construction %s (%s) : étape %s en échec pour %s : %s",
							constructionId,
							stage.id,
							stage.label,
							ownerName,
							tostring(err)
						)
					)
				end,
			})
		end)
		if not driveOk then
			warn(
				string.format(
					"Construction %s : animation en échec pour %s : %s",
					constructionId,
					ownerName,
					tostring(driveErr)
				)
			)
			ConstructionProgression.fail(playback)
		end
		-- Fin normale : laisse le fondu de la dernière étape se terminer avant l'état final exact.
		if playback.status == "done" and not job.cancelled then
			local last = revealPlan[#revealPlan]
			if last ~= nil and last.duration > 0 then
				task.wait(last.duration)
			end
		end
		-- Tant que la parcelle existe et que l'animation n'a pas été annulée par cancelPlot,
		-- on remet les valeurs finales exactes (réussite, interruption ou erreur).
		if not job.cancelled and job.model.Parent ~= nil then
			restoreAll(job)
		end
		finishJob(data, constructionId, job)
	end)
end

-- Vrai si une animation est en cours (ou en attente) pour cette parcelle et cette construction.
function ConstructionAnimator.isPlaying(data: any, constructionId: string): boolean
	local dataJobs = jobs[data]
	return dataJobs ~= nil and dataJobs[constructionId] ~= nil
end

-- Annule toutes les animations d'une parcelle (départ du joueur, destruction, Prestige).
-- restore = true remet les pièces dans leur état final avant de rendre la main ; false
-- laisse la parcelle être détruite (aucune écriture inutile sur un modèle condamné).
function ConstructionAnimator.cancelPlot(data: any, restore: boolean?)
	local dataJobs = jobs[data]
	if dataJobs == nil then
		return
	end
	jobs[data] = nil
	for _, job in dataJobs do
		job.cancelled = true
		local playback = job.playback
		if playback ~= nil then
			ConstructionProgression.interrupt(playback)
		end
		cancelTweens(job)
		if restore == true then
			restoreAll(job)
		end
		for _, instance in job.cleanup do
			if instance.Parent ~= nil then
				instance:Destroy()
			end
		end
		table.clear(job.cleanup)
	end
end

return ConstructionAnimator
