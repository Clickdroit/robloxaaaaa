--!strict
--[[
	ReviewService (module serveur)
	Visite & avis : un joueur qui entre dans la parcelle d'un autre joueur peut laisser une
	note de 1 à 5 étoiles.

	- Détection : toutes les ServerConfig.REVIEW_DETECT_INTERVAL (0,5 s), le serveur regarde la
	  position réelle de chaque joueur. S'il est dans la parcelle d'un autre joueur, le client
	  reçoit l'état ReviewState (propriétaire, note moyenne, droit de noter, fin du délai).
	- Envoi : le client envoie seulement le nombre d'étoiles (SubmitReview). Le serveur
	  revérifie la position, le type et la valeur (entier de 1 à 5), le cooldown anti-spam
	  et le délai par couple visiteur/pizzeria (Config.Reviews.cooldownSeconds, 10 min).
	  L'historique des avis récents est enregistré dans la fiche du joueur (PlayerStore).
	- Effet : l'avis augmente la note moyenne du propriétaire (LeaderboardService.addRating),
	  ce qui lui donne un léger bonus de pourboires (ServerConfig.getReputationMultiplier), et fait
	  avancer une éventuelle quête « Donner un avis » du visiteur.
	- La note affichée est une note globale : elle combine les avis des visiteurs et la note
	  d'ambiance de la pizzeria (propreté, déco, vitesse de service — voir ServerConfig.Ambiance).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local ServerStorage = game:GetService("ServerStorage")
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local Remotes = Shared:WaitForChild("Remotes")
local SubmitReview = Remotes:WaitForChild("SubmitReview") :: RemoteEvent
local ReviewState = Remotes:WaitForChild("ReviewState") :: RemoteEvent
-- Bannière/son éphémères (payload < 400 octets) : l'état réel passe par ReviewState.
local RetentionNotice = Remotes:WaitForChild("RetentionNotice") :: UnreliableRemoteEvent

local USER_ID_KEY_MAX_LENGTH = 20

-- Rappels fournis par TycoonServer.
export type Hooks = {
	-- Position du personnage du joueur (nil s'il n'a pas de personnage vivant).
	getPosition: (player: Player) -> Vector3?,
	-- Propriétaire de la parcelle qui contient ce point (nil si aucune parcelle).
	findPlotOwnerAt: (position: Vector3) -> Player?,
	-- Enregistre un avis reçu par le propriétaire (note moyenne + bonus de réputation).
	addRating: (owner: Player, stars: number) -> boolean,
	-- Ajoute de la progression aux quêtes du visiteur (« review »).
	addQuestProgress: (visitor: Player, kind: string, amount: number) -> (),
	-- Note moyenne, nombre d'avis, note d'ambiance et bonus de pourboires (%) du propriétaire.
	getReputation: (
		owner: Player
	) -> {
		average: number,
		count: number,
		bonusPercent: number,
		ambianceStars: number,
	},
	-- Sauvegarde la fiche du visiteur (historique d'avis pour le délai de 10 minutes).
	savePlayer: (visitor: Player) -> (),
}

export type ReviewHistory = { [string]: number }

type ReviewPayload = {
	ownerUserId: number,
	ownerName: string,
	canReview: boolean,
	availableAt: number, -- os.time() à partir duquel un nouvel avis est possible (0 si possible tout de suite)
	average: number, -- note globale (avis + ambiance)
	ratingCount: number,
	reputationPercent: number, -- bonus de pourboires total (avis + ambiance) en %
	ambianceStars: number, -- note d'ambiance seule (propreté, déco, vitesse de service)
}

type Presence = {
	owner: Player,
	payload: ReviewPayload,
}

local ReviewService = {}

local loadedByPlayer: { [Player]: boolean } = {}
local historyByPlayer: { [Player]: ReviewHistory } = {}
local lastSubmitByPlayer: { [Player]: number } = {}
local sentSignatureByPlayer: { [Player]: string } = {}
local presenceByPlayer: { [Player]: Presence? } = {}
local hooks: Hooks? = nil
local started = false

------------------------------------------------------------------------------
-- Historique des avis (cooldown par couple visiteur/pizzeria)
------------------------------------------------------------------------------

-- Copie de l'historique en ne gardant que les avis encore utiles (cooldown en cours).
local function activeHistory(history: ReviewHistory, now: number): ReviewHistory
	local result: ReviewHistory = {}
	for key, timestamp in history do
		if now - timestamp < Config.Reviews.cooldownSeconds then
			result[key] = timestamp
		end
	end
	return result
end

-- Vrai si cet identifiant ressemble à un UserId en texte.
local function isValidKey(key: any): boolean
	return type(key) == "string" and #key > 0 and #key <= USER_ID_KEY_MAX_LENGTH and string.match(key, "^%d+$") ~= nil
end

-- Fin du cooldown pour un couple (visiteur, propriétaire) : os.time() ou 0 si aucun cooldown.
local function cooldownEndsAt(visitor: Player, owner: Player, now: number): number
	local history = historyByPlayer[visitor]
	if not history then
		return 0
	end
	local lastAt = history[tostring(owner.UserId)]
	if lastAt == nil or now - lastAt >= Config.Reviews.cooldownSeconds then
		return 0
	end
	return lastAt + Config.Reviews.cooldownSeconds
end

------------------------------------------------------------------------------
-- Détection du visiteur dans une parcelle
------------------------------------------------------------------------------

-- Construit l'état d'avis du joueur selon sa position actuelle (nil s'il n'est pas chez un autre joueur).
local function buildPresence(player: Player): Presence?
	local currentHooks = hooks
	if not currentHooks or not loadedByPlayer[player] then
		return nil
	end
	local position = currentHooks.getPosition(player)
	if not position then
		return nil
	end
	local owner = currentHooks.findPlotOwnerAt(position)
	if owner == nil or owner == player or not loadedByPlayer[owner] then
		return nil
	end

	local now = os.time()
	local endsAt = cooldownEndsAt(player, owner, now)
	local reputation = currentHooks.getReputation(owner)
	local payload: ReviewPayload = {
		ownerUserId = owner.UserId,
		ownerName = ServerConfig.shortenName(owner.DisplayName),
		canReview = endsAt == 0,
		availableAt = endsAt,
		average = reputation.average,
		ratingCount = reputation.count,
		reputationPercent = reputation.bonusPercent,
		ambianceStars = reputation.ambianceStars or 0,
	}
	return { owner = owner, payload = payload }
end

-- Signature de l'état : évite de renvoyer le même message à chaque passage de la boucle.
local function signatureOf(presence: Presence?): string
	if presence == nil then
		return "none"
	end
	local p = presence.payload
	return string.format(
		"%d|%s|%d|%d|%.2f|%d|%.1f",
		p.ownerUserId,
		tostring(p.canReview),
		p.availableAt,
		p.ratingCount,
		p.average,
		p.reputationPercent,
		p.ambianceStars
	)
end

-- Recalcule l'état d'avis du joueur et l'envoie au client s'il a changé (ou si force = true).
local function pushState(player: Player, force: boolean)
	if not loadedByPlayer[player] then
		return
	end
	local presence = buildPresence(player)
	presenceByPlayer[player] = presence
	local signature = signatureOf(presence)
	if not force and sentSignatureByPlayer[player] == signature then
		return
	end
	sentSignatureByPlayer[player] = signature
	if player.Parent ~= Players then
		return
	end
	if presence then
		ReviewState:FireClient(player, presence.payload)
	else
		ReviewState:FireClient(player, false) -- false = plus dans la parcelle d'un autre joueur
	end
end

------------------------------------------------------------------------------
-- API publique
------------------------------------------------------------------------------

-- Charge l'historique d'avis d'un joueur à partir de sa fiche PlayerStore.
function ReviewService.loadPlayer(player: Player, rawHistory: any)
	local now = os.time()
	local history: ReviewHistory = {}
	if type(rawHistory) == "table" then
		for key, timestamp in rawHistory do
			if isValidKey(key) and type(timestamp) == "number" and timestamp >= 0 and timestamp < math.huge then
				local at = math.floor(timestamp)
				if at <= now + 60 and now - at < Config.Reviews.cooldownSeconds then
					history[key] = at
				end
			end
		end
	end
	loadedByPlayer[player] = true
	historyByPlayer[player] = history
	sentSignatureByPlayer[player] = ""
	presenceByPlayer[player] = nil
end

-- Oublie les données d'avis d'un joueur qui quitte la partie.
function ReviewService.unloadPlayer(player: Player)
	loadedByPlayer[player] = nil
	historyByPlayer[player] = nil
	lastSubmitByPlayer[player] = nil
	sentSignatureByPlayer[player] = nil
	presenceByPlayer[player] = nil
end

-- Copie de l'historique des avis encore utiles pour la sauvegarde (PlayerStore).
function ReviewService.getReviewData(player: Player): ReviewHistory
	local history = historyByPlayer[player]
	if not history then
		return {}
	end
	return activeHistory(history, os.time())
end

-- Envoie tout de suite l'état d'avis courant au client (réponse à RequestRetentionState).
function ReviewService.sendState(player: Player)
	pushState(player, true)
end

-- Enregistre un avis envoyé par un visiteur (étoiles uniquement). Renvoie true s'il est accepté.
function ReviewService.submitReview(player: Player, stars: any): boolean
	local currentHooks = hooks
	if not currentHooks or not loadedByPlayer[player] then
		return false
	end

	-- 1. Argument : un entier de 1 à 5 (ni texte, ni décimal, ni NaN).
	if type(stars) ~= "number" or stars ~= stars then
		return false
	end
	if stars ~= math.floor(stars) or stars < 1 or stars > 5 then
		return false
	end

	-- 2. Anti-spam des demandes.
	local nowClock = os.clock()
	local last = lastSubmitByPlayer[player]
	if last and nowClock - last < ServerConfig.REVIEW_SUBMIT_COOLDOWN then
		return false
	end
	lastSubmitByPlayer[player] = nowClock

	-- 3. Position vérifiée côté serveur : le joueur doit être dans la parcelle d'un autre joueur.
	local presence = buildPresence(player)
	if not presence then
		return false
	end
	local owner = presence.owner
	if not presence.payload.canReview then
		return false
	end

	-- 4. Avis accepté : on note l'horodatage UTC et on applique les effets tout de suite.
	local now = os.time()
	local history = historyByPlayer[player]
	if not history then
		history = {}
		historyByPlayer[player] = history
	end
	history[tostring(owner.UserId)] = now

	if currentHooks.addRating(owner, stars) then
		currentHooks.addQuestProgress(player, "review", 1)
	end

	-- 5. Messages aux deux joueurs, puis nouvel état pour le visiteur.
	local reputation = currentHooks.getReputation(owner)
	local visitorName = ServerConfig.shortenName(player.DisplayName)
	local ownerName = ServerConfig.shortenName(owner.DisplayName)
	local starsText = ServerConfig.formatStars(stars)
	local averageText = (string.gsub(string.format("%.1f", reputation.average), "%.", ","))

	local ambianceText = (string.gsub(string.format("%.1f", reputation.ambianceStars or 0), "%.", ","))
	RetentionNotice:FireClient(
		owner,
		"review",
		"Nouvel avis !",
		string.format(
			"%s vous a donné %s. Note globale : ★ %s (%d avis + ambiance ★ %s) · pourboires +%d %% · note 4,5+ : chance VIP ×1,60.",
			visitorName,
			starsText,
			averageText,
			reputation.count,
			ambianceText,
			reputation.bonusPercent
		)
	)
	RetentionNotice:FireClient(
		player,
		"reviewThanks",
		"Merci pour votre avis !",
		string.format("Vous avez noté la pizzeria de %s : %s.", ownerName, starsText)
	)

	pushState(player, true)
	-- Sauvegarde immédiate : le délai de 10 minutes survit à un crash du serveur.
	currentHooks.savePlayer(player)
	return true
end

-- Démarre la détection des visiteurs et le RemoteEvent SubmitReview (une seule fois).
function ReviewService.init(newHooks: Hooks)
	hooks = newHooks
	if started then
		return
	end
	started = true

	SubmitReview.OnServerEvent:Connect(function(player: Player, stars: any)
		ReviewService.submitReview(player, stars)
	end)

	-- Boucle de détection : le joueur vient-il d'entrer dans / sortir de la parcelle d'un autre ?
	task.spawn(function()
		while true do
			task.wait(ServerConfig.REVIEW_DETECT_INTERVAL)
			for player in loadedByPlayer do
				pushState(player, false)
			end
		end
	end)
end

return ReviewService
