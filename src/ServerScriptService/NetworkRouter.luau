--!strict
--[[
	NetworkRouter (module serveur)
	Point d'entrée unique pour les RemoteEvent du tycoon (le projet n'utilise aucun RemoteFunction).
	Pour chaque remote enregistré, le routeur applique toujours le même ordre :
	1. rate-limiting par joueur et par remote (seau de jetons : `burst` requêtes puis
	   une requête toutes les `cooldown` secondes) ;
	2. validation stricte des types et des valeurs des arguments (le validateur renvoie
	   les arguments nettoyés, ou nil pour refuser) ;
	3. verrou par joueur : deux handlers qui partagent le même verrou (par exemple « economy »)
	   ne peuvent pas s'exécuter en même temps, même si le premier cède le pas (DataStore) ;
	4. exécution du handler sous pcall, avec libération du verrou dans tous les cas.

	Les refus sont silencieux côté client (aucun message à un spammeur) et comptés dans les
	compteurs de diagnostic (NetworkRouter.getMetrics).
]]

local NetworkRouter = {}

local MIN_COOLDOWN = 0.05
local MAX_STRING_ARG_LENGTH = 32

export type Args = { n: number, [number]: any }
export type Validator = (player: Player, args: Args) -> { any }?
export type Handler = (player: Player, ...any) -> ()
export type Metrics = {
	accepted: number,
	rateLimited: number,
	invalid: number,
	locked: number,
	errors: number,
}
export type Options = {
	name: string,
	remote: RemoteEvent,
	cooldown: number, -- secondes entre deux requêtes acceptées
	burst: number?, -- nombre de requêtes autorisées d'un coup (1 par défaut)
	lock: string?, -- verrou partagé entre plusieurs remotes (nom du remote par défaut)
	validate: Validator,
	handler: Handler,
}

type Bucket = { tokens: number, updatedAt: number }
type Registered = {
	options: Options,
	connection: RBXScriptConnection,
	metrics: Metrics,
}

local bucketsByPlayer: { [Player]: { [string]: Bucket } } = {}
local locksByPlayer: { [Player]: { [string]: boolean } } = {}
local registeredByName: { [string]: Registered } = {}

-- Crée ou recharge le seau de jetons (joueur, remote) et consomme un jeton si possible.
local function consumeToken(player: Player, name: string, cooldown: number, burst: number): boolean
	local now = os.clock()
	local safeCooldown = math.max(cooldown, MIN_COOLDOWN)
	local capacity = math.max(1, burst)

	local playerBuckets = bucketsByPlayer[player]
	if not playerBuckets then
		playerBuckets = {}
		bucketsByPlayer[player] = playerBuckets
	end

	local bucket = playerBuckets[name]
	if not bucket then
		-- Première requête : elle consomme un jeton du seau plein.
		playerBuckets[name] = { tokens = capacity - 1, updatedAt = now }
		return true
	end

	local elapsed = math.max(0, now - bucket.updatedAt)
	bucket.tokens = math.min(capacity, bucket.tokens + elapsed / safeCooldown)
	bucket.updatedAt = now
	if bucket.tokens < 1 then
		return false
	end
	bucket.tokens -= 1
	return true
end

local function acquireLock(player: Player, lockKey: string): boolean
	local playerLocks = locksByPlayer[player]
	if not playerLocks then
		playerLocks = {}
		locksByPlayer[player] = playerLocks
	end
	if playerLocks[lockKey] == true then
		return false
	end
	playerLocks[lockKey] = true
	return true
end

local function releaseLock(player: Player, lockKey: string)
	local playerLocks = locksByPlayer[player]
	if playerLocks then
		playerLocks[lockKey] = nil
	end
end

local function dispatch(spec: Registered, player: Player, ...: any)
	local options = spec.options
	local metrics = spec.metrics

	-- 1. Anti-spam : une requête trop rapide est ignorée sans rien exécuter.
	if not consumeToken(player, options.name, options.cooldown, options.burst or 1) then
		metrics.rateLimited += 1
		return
	end

	-- 2. Validation stricte : types, nombre d'arguments, valeurs autorisées.
	local rawArgs: Args = table.pack(...) :: any
	local okValidate, sanitized = pcall(options.validate, player, rawArgs)
	if not okValidate or type(sanitized) ~= "table" then
		metrics.invalid += 1
		return
	end
	local args = sanitized :: { any }

	-- 3. Verrou par joueur : pas de deuxième achat / Prestige pendant qu'un handler cède le pas.
	local lockKey = options.lock or options.name
	if not acquireLock(player, lockKey) then
		metrics.locked += 1
		return
	end

	-- 4. Exécution protégée : le verrou est toujours libéré, même en cas d'erreur.
	local ok, err = pcall(options.handler, player, table.unpack(args, 1, #args))
	releaseLock(player, lockKey)
	if not ok then
		metrics.errors += 1
		warn(string.format("[NetworkRouter] %s : %s", options.name, tostring(err)))
		return
	end
	metrics.accepted += 1
end

-- Enregistre un RemoteEvent : branche OnServerEvent avec validation, anti-spam et verrou.
-- À appeler une seule fois par remote, au démarrage du serveur.
function NetworkRouter.register(options: Options)
	if registeredByName[options.name] then
		error(string.format("NetworkRouter : le remote « %s » est déjà enregistré", options.name), 2)
	end

	local metrics: Metrics = { accepted = 0, rateLimited = 0, invalid = 0, locked = 0, errors = 0 }
	local spec: Registered
	local connection = options.remote.OnServerEvent:Connect(function(player: Player, ...: any)
		dispatch(spec, player, ...)
	end)
	spec = {
		options = options,
		connection = connection,
		metrics = metrics,
	}
	registeredByName[options.name] = spec
end

-- Vrai si la valeur est un identifiant court et sûr (lettres, chiffres, underscore).
local function isIdentifier(value: any): boolean
	if type(value) ~= "string" then
		return false
	end
	local length = #value
	if length < 1 or length > MAX_STRING_ARG_LENGTH then
		return false
	end
	return string.match(value, "^[%w_]+$") ~= nil
end

-- Validateur : refuse tout argument (les remotes sans paramètre n'en acceptent aucun).
function NetworkRouter.expectNoArgs(_player: Player, args: Args): { any }?
	if args.n ~= 0 then
		return nil
	end
	return {}
end

-- Extrait un unique argument chaîne sûr (exactement un argument), ou nil.
function NetworkRouter.singleStringArg(args: Args): string?
	if args.n ~= 1 then
		return nil
	end
	local value = args[1]
	if not isIdentifier(value) then
		return nil
	end
	return value :: string
end

-- Extrait exactement deux arguments chaînes sûrs, ou nil, nil.
function NetworkRouter.stringPair(args: Args): (string?, string?)
	if args.n ~= 2 then
		return nil, nil
	end
	local first = args[1]
	local second = args[2]
	if not isIdentifier(first) or not isIdentifier(second) then
		return nil, nil
	end
	return first :: string, second :: string
end

-- Libère les seaux et verrous d'un joueur (à appeler sur PlayerRemoving).
function NetworkRouter.releasePlayer(player: Player)
	bucketsByPlayer[player] = nil
	locksByPlayer[player] = nil
end

-- Compteurs par remote (diagnostic / tests) : copie que l'appelant peut lire sans risque.
function NetworkRouter.getMetrics(): { [string]: Metrics }
	local copy: { [string]: Metrics } = {}
	for name, spec in registeredByName do
		local m = spec.metrics
		copy[name] = {
			accepted = m.accepted,
			rateLimited = m.rateLimited,
			invalid = m.invalid,
			locked = m.locked,
			errors = m.errors,
		}
	end
	return copy
end

return NetworkRouter
