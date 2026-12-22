--!strict
--[[
	VisitService (module serveur)
	Gère les visites et les avis sur les parcelles :
	- détecte quand un joueur entre dans la parcelle d'un autre joueur ;
	- propose de laisser une note de 1 à 5 étoiles (une seule par couple
	  joueur/parcelle toutes les Config.REVIEW_COOLDOWN_SECONDS secondes) ;
	- calcule la note moyenne et le bonus de pourboires du propriétaire.

	Le serveur vérifie la position réelle du personnage et le délai.
	Le client n'envoie que le nombre d'étoiles (SubmitReview), jamais de pseudo ni de montant.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = Shared:WaitForChild("Remotes")
local SubmitReview = Remotes:WaitForChild("SubmitReview") :: RemoteEvent
local ReviewOffer = Remotes:WaitForChild("ReviewOffer") :: RemoteEvent
local Notify = Remotes:WaitForChild("Notify") :: RemoteEvent

local SUBMIT_COOLDOWN = 0.5

type VisitState = {
	ratingSum: number,
	ratingCount: number,
	given: { [string]: number },
	insideOwner: Player?,
	lastSubmit: number,
}

-- Partie de la fiche joueur gérée par ce module.
export type SavedVisit = {
	ratingSum: number,
	ratingCount: number,
	reviewsGiven: { [string]: number },
}

export type SnapshotVisit = SavedVisit

export type Context = {
	getPlotCenter: (player: Player) -> Vector3?,
}

local VisitService = {}

local visitsByPlayer: { [Player]: VisitState } = {}
local context: Context? = nil

------------------------------------------------------------------------------
-- Petites fonctions
------------------------------------------------------------------------------

local function getCharacterPosition(player: Player): Vector3?
	local character = player.Character
	if not character then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

-- Le personnage est-il dans les limites de la parcelle centrée sur "center" ?
local function isInsidePlot(position: Vector3, center: Vector3): boolean
	local half = Config.PLOT_SIZE / 2
	if math.abs(position.X - center.X) > half or math.abs(position.Z - center.Z) > half then
		return false
	end
	return position.Y >= -10 and position.Y <= Config.VISIT_MAX_HEIGHT
end

-- Temps restant avant qu'un joueur puisse de nouveau noter cette parcelle.
local function getCooldownRemaining(state: VisitState, owner: Player, now: number): number
	local given = state.given[tostring(owner.UserId)]
	if not given then
		return 0
	end
	local elapsed = now - given
	if elapsed < Config.REVIEW_COOLDOWN_SECONDS then
		return math.clamp(Config.REVIEW_COOLDOWN_SECONDS - elapsed, 0, Config.REVIEW_COOLDOWN_SECONDS)
	end
	return 0
end

-- Construit et envoie la proposition d'avis au visiteur.
local function sendOffer(visitor: Player, owner: Player)
	local state = visitsByPlayer[visitor]
	if not state then
		return
	end
	local ownerState = visitsByPlayer[owner]
	local ratingSum = 0
	local ratingCount = 0
	if ownerState then
		ratingSum = ownerState.ratingSum
		ratingCount = ownerState.ratingCount
	end
	local average = if ratingCount > 0 then ratingSum / ratingCount else 0
	local remaining = getCooldownRemaining(state, owner, os.time())
	ReviewOffer:FireClient(visitor, {
		active = true,
		ownerName = owner.DisplayName,
		canRate = remaining <= 0,
		cooldownRemaining = remaining,
		average = average,
		ratingCount = ratingCount,
	})
end

local function closeOffer(visitor: Player)
	ReviewOffer:FireClient(visitor, { active = false })
end

------------------------------------------------------------------------------
-- API publique
------------------------------------------------------------------------------

-- Prépare l'état d'un joueur chargé (saved = nil si le chargement a échoué).
function VisitService.onPlayerLoaded(player: Player, saved: SavedVisit?)
	local state: VisitState = {
		ratingSum = 0,
		ratingCount = 0,
		given = {},
		insideOwner = nil,
		lastSubmit = -1,
	}
	if saved then
		state.ratingSum = saved.ratingSum
		state.ratingCount = saved.ratingCount
		for key, value in saved.reviewsGiven do
			state.given[key] = value
		end
	end
	visitsByPlayer[player] = state
end

-- Oublie toutes les données d'un joueur (appelé à son départ).
function VisitService.removePlayer(player: Player)
	visitsByPlayer[player] = nil
end

-- Copie l'état de visite pour la sauvegarde (tables neuves).
function VisitService.buildSnapshot(player: Player): SnapshotVisit?
	local state = visitsByPlayer[player]
	if not state then
		return nil
	end
	local given: { [string]: number } = {}
	for key, value in state.given do
		given[key] = value
	end
	return {
		ratingSum = state.ratingSum,
		ratingCount = state.ratingCount,
		reviewsGiven = given,
	}
end

-- Note moyenne d'une parcelle (pour le classement).
function VisitService.getRating(player: Player): { average: number, count: number, sum: number }
	local state = visitsByPlayer[player]
	if not state then
		return { average = 0, count = 0, sum = 0 }
	end
	local average = if state.ratingCount > 0 then state.ratingSum / state.ratingCount else 0
	return { average = average, count = state.ratingCount, sum = state.ratingSum }
end

-- Taux de pourboire du propriétaire (0 à 0,05), calculé depuis sa note moyenne.
function VisitService.getTipRate(player: Player): number
	local state = visitsByPlayer[player]
	if not state then
		return 0
	end
	return Config.getReviewTipRate(state.ratingSum, state.ratingCount)
end

-- Réception d'un avis : le client envoie seulement le nombre d'étoiles.
local function onSubmitReview(player: Player, stars: any)
	local state = visitsByPlayer[player]
	local ctx = context
	if not state or not ctx then
		return
	end

	-- 1. Argument : entier entre 1 et 5.
	if
		type(stars) ~= "number"
		or stars ~= stars
		or stars < Config.REVIEW_MIN_STARS
		or stars > Config.REVIEW_MAX_STARS
		or stars ~= math.floor(stars)
	then
		return
	end
	local value = math.floor(stars)

	-- 2. Anti-spam : une seule demande toutes les 0,5 seconde.
	local clock = os.clock()
	if clock - state.lastSubmit < SUBMIT_COOLDOWN then
		return
	end
	state.lastSubmit = clock

	-- 3. Le visiteur doit être dans la parcelle d'un autre joueur, qui possède encore une parcelle.
	local owner = state.insideOwner
	if not owner or owner == player or owner.Parent == nil then
		return
	end
	local center = ctx.getPlotCenter(owner)
	local position = getCharacterPosition(player)
	if not center or not position or not isInsidePlot(position, center) then
		return
	end
	local ownerState = visitsByPlayer[owner]
	if not ownerState then
		return
	end
	if ownerState.ratingCount >= Config.REVIEW_MAX_COUNT then
		return
	end

	-- 4. Un seul avis par couple joueur/parcelle toutes les X minutes.
	local now = os.time()
	if getCooldownRemaining(state, owner, now) > 0 then
		sendOffer(player, owner)
		return
	end

	-- 5. Avis accepté : vérification et modification dans le même fil, sans attente.
	state.given[tostring(owner.UserId)] = now
	ownerState.ratingCount += 1
	ownerState.ratingSum = math.min(ownerState.ratingSum + value, Config.REVIEW_MAX_STARS * Config.REVIEW_MAX_COUNT)

	-- 6. Fermer le panneau du visiteur et prévenir les deux joueurs.
	ReviewOffer:FireClient(player, { active = false })
	local plural = if value > 1 then "s" else ""
	Notify:FireClient(
		player,
		"review",
		string.format("Merci ! Avis %d étoile%s envoyé pour la pizzeria de %s.", value, plural, owner.DisplayName)
	)

	local average = ownerState.ratingSum / ownerState.ratingCount
	local averageText = (string.gsub(string.format("%.1f", average), "%.", ","))
	local tipPercent = math.floor(Config.getReviewTipRate(ownerState.ratingSum, ownerState.ratingCount) * 100 + 0.5)
	Notify:FireClient(
		owner,
		"review",
		string.format(
			"Nouvel avis : %d étoile%s ! Moyenne %s/5 — bonus pourboires +%d %%.",
			value,
			plural,
			averageText,
			tipPercent
		)
	)
end

-- Branche le message d'avis et la détection des visiteurs.
function VisitService.start(ctx: Context)
	context = ctx
	SubmitReview.OnServerEvent:Connect(onSubmitReview)

	task.spawn(function()
		while true do
			task.wait(Config.VISIT_CHECK_INTERVAL)

			-- 1. Liste des parcelles occupées (propriétaire + centre).
			local plotOwners: { { player: Player, center: Vector3 } } = {}
			for player in visitsByPlayer do
				local center = ctx.getPlotCenter(player)
				if center then
					table.insert(plotOwners, { player = player, center = center })
				end
			end

			-- 2. Pour chaque joueur, voir dans quelle parcelle il se trouve.
			for visitor, state in visitsByPlayer do
				local target: Player? = nil
				local position = getCharacterPosition(visitor)
				if position then
					for _, info in plotOwners do
						if info.player ~= visitor and isInsidePlot(position, info.center) then
							target = info.player
							break
						end
					end
				end

				if target ~= state.insideOwner then
					state.insideOwner = target
					if target then
						sendOffer(visitor, target)
					else
						closeOffer(visitor)
					end
				end
			end
		end
	end)
end

return VisitService
