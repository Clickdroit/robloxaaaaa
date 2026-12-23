--!strict
--[[
	AudioController (module client)
	Gère tous les sons de l'interface et du gameplay au même endroit.
	Pour changer un son (identifiant ou volume), modifie uniquement la table SOUNDS ci-dessous.
	Un identifiant vide ("") désactive le son sans rien casser.

	Variété : chaque son dispose de 2 voix (deux Sound identiques) jouées à tour de rôle :
	un gain rapide (deux ventes coup sur coup) ne coupe donc plus le son précédent.
	Les sons fréquents reçoivent en plus une très légère variation de hauteur (pitchVariation)
	pour éviter la répétition mécanique. Les sons sont créés une seule fois au démarrage.
]]

local SoundService = game:GetService("SoundService")

local AudioController = {}

export type SoundName =
	"click"
	| "cashRegister"
	| "ovenDing"
	| "upgrade"
	| "error"
	| "coin"
	| "reward"
	| "prestige"
	| "prestigePerk"
	| "pop"
	| "eventStart"
	| "eventEnd"
	| "starUp"
	| "bigTip"

type SoundConfig = {
	id: string, -- identifiant audio Roblox ("rbxassetid://...") ou "" pour désactiver
	volume: number, -- volume entre 0 et 1
	playbackSpeed: number?, -- hauteur de lecture (1 par défaut) pour varier un même son
	pitchVariation: number?, -- écart aléatoire de hauteur (±) pour les sons très fréquents
}

-- Tous les sons du client : le seul endroit du projet où ils sont définis.
local SOUNDS: { [SoundName]: SoundConfig } = {
	click = { id = "rbxassetid://87437544236708", volume = 0.35, pitchVariation = 0.04 }, -- clic sur un bouton
	cashRegister = { id = "rbxassetid://6658761720", volume = 0.5, pitchVariation = 0.07 }, -- caisse enregistreuse (client servi)
	ovenDing = { id = "rbxassetid://132377870366381", volume = 0.5, pitchVariation = 0.05 }, -- ding quand une pizza est prête
	upgrade = { id = "rbxassetid://112485797063762", volume = 0.55, pitchVariation = 0.03 }, -- achat d'une amélioration
	error = { id = "rbxassetid://91501650514390", volume = 0.4 }, -- action refusée (pas assez d'argent)
	coin = { id = "rbxassetid://6658761720", volume = 0.3, playbackSpeed = 1.35, pitchVariation = 0.08 }, -- petite pièce (pourboire)
	reward = { id = "rbxassetid://112485797063762", volume = 0.5, playbackSpeed = 1.2 }, -- récompense réclamée
	prestige = { id = "rbxassetid://112485797063762", volume = 0.8, playbackSpeed = 0.8 }, -- célébration de Prestige
	prestigePerk = { id = "rbxassetid://132377870366381", volume = 0.6, playbackSpeed = 1.15 }, -- perk acheté
	pop = { id = "rbxassetid://87437544236708", volume = 0.28, playbackSpeed = 1.4 }, -- ouverture d'un panneau
	eventStart = { id = "rbxassetid://132377870366381", volume = 0.55, playbackSpeed = 0.9 }, -- début d'un événement
	eventEnd = { id = "rbxassetid://132377870366381", volume = 0.38, playbackSpeed = 0.68 }, -- fin d'un événement
	starUp = { id = "rbxassetid://132377870366381", volume = 0.42, playbackSpeed = 1.3, pitchVariation = 0.04 }, -- nouvelle étoile / nouvelle note
	bigTip = { id = "rbxassetid://6658761720", volume = 0.58, playbackSpeed = 1.12, pitchVariation = 0.04 }, -- gros pourboire, critique ou VIP
}

-- Nombre de voix par son : deux sons rapprochés ne se coupent plus.
local VOICE_COUNT = 2

local voices: { [SoundName]: { Sound } } = {}
local nextVoice: { [SoundName]: number } = {}

-- Prépare les objets Sound (à appeler une seule fois au démarrage du client).
function AudioController.init()
	if next(voices) ~= nil then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "ClientAudio"
	folder.Parent = SoundService

	for name, config in SOUNDS do
		local list: { Sound } = {}
		for index = 1, VOICE_COUNT do
			local sound = Instance.new("Sound")
			sound.Name = if index == 1 then name else string.format("%s_%d", name, index)
			sound.SoundId = config.id
			sound.Volume = config.volume
			sound.PlaybackSpeed = config.playbackSpeed or 1
			sound.Parent = folder
			list[index] = sound
		end
		voices[name] = list
		nextVoice[name] = 0
	end
end

-- Joue un son par son nom. Ne fait rien si l'identifiant est vide ou absent.
-- Une légère variation de hauteur (pitchVariation) évite la répétition mécanique.
function AudioController.play(name: SoundName)
	local list = voices[name]
	if not list then
		return
	end
	local config = SOUNDS[name]
	if config.id == "" then
		return
	end
	local index = ((nextVoice[name] or 0) % #list) + 1
	nextVoice[name] = index
	local sound = list[index]
	local variation = config.pitchVariation or 0
	local pitch = config.playbackSpeed or 1
	if variation > 0 then
		pitch *= 1 + (math.random() * 2 - 1) * variation
	end
	sound.TimePosition = 0
	sound.PlaybackSpeed = math.clamp(pitch, 0.5, 2)
	sound:Play()
end

-- Joue un son avec une hauteur de lecture précise (1 = normale, 1.3 = plus aigu).
function AudioController.playPitch(name: SoundName, speed: number)
	local list = voices[name]
	if not list then
		return
	end
	if SOUNDS[name].id == "" then
		return
	end
	local sound = list[1]
	sound.TimePosition = 0
	sound.PlaybackSpeed = math.clamp(speed, 0.5, 2)
	sound:Play()
end

return AudioController
