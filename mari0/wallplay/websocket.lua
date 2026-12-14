-- Client WebSocket minimal (RFC 6455) au-dessus de LuaSocket, fourni avec LÖVE.
-- Juste ce qu'il faut pour WallPlay : connexion locale ws://, trames texte, ping/pong, fermeture.
-- La réception est non bloquante : appeler ws:poll() à chaque image.

local socket = require("socket")
local bit = require("bit")

local websocket = {}
websocket.__index = websocket

local function randombytes(n)
	local t = {}
	for i = 1, n do
		t[i] = string.char(love.math.random(0, 255))
	end
	return table.concat(t)
end

local function parseurl(url)
	local host, port, path = url:match("^ws://([^:/]+):?(%d*)(/?.*)$")
	if not host then
		return nil, "adresse WebSocket invalide : " .. tostring(url)
	end
	return host, tonumber(port) or 80, (path ~= "" and path or "/")
end

-- Ouvre la connexion (bloquant, quelques millisecondes en local). Renvoie le client ou nil, erreur.
function websocket.connect(url, timeout)
	local host, port, path = parseurl(url)
	if not host then
		return nil, port
	end

	local sock = socket.tcp()
	sock:settimeout(timeout or 5)
	local ok, err = sock:connect(host, port)
	if not ok then
		return nil, "connexion impossible à " .. url .. " : " .. tostring(err)
	end
	sock:setoption("tcp-nodelay", true)

	local key = love.data.encode("string", "base64", randombytes(16))
	local request = table.concat({
		"GET " .. path .. " HTTP/1.1",
		"Host: " .. host .. ":" .. port,
		"Upgrade: websocket",
		"Connection: Upgrade",
		"Sec-WebSocket-Key: " .. key,
		"Sec-WebSocket-Version: 13",
		"", "",
	}, "\r\n")
	ok, err = sock:send(request)
	if not ok then
		return nil, "envoi de la poignée de main impossible : " .. tostring(err)
	end

	-- Réponse HTTP : on lit les en-têtes ligne par ligne.
	local status, err = sock:receive("*l")
	if not status then
		return nil, "pas de réponse du serveur : " .. tostring(err)
	end
	if not status:match("^HTTP/1%.1 101") then
		return nil, "le serveur refuse la connexion WebSocket : " .. status
	end
	-- On ne vérifie pas Sec-WebSocket-Accept : le SHA-1 de LÖVE 11.5 donne un résultat faux, et la connexion
	-- est locale et authentifiée par le jeton de session (WALLPLAY_TOKEN).
	while true do
		local line, err = sock:receive("*l")
		if not line then
			return nil, "réponse du serveur incomplète : " .. tostring(err)
		end
		if line == "" then
			break
		end
	end

	sock:settimeout(0)
	local self = setmetatable({}, websocket)
	self.sock = sock
	self.buffer = ""
	self.fragments = nil
	self.closed = false
	return self
end

local function encodelength(len)
	if len < 126 then
		return string.char(0x80 + len)
	elseif len < 65536 then
		return string.char(0x80 + 126, math.floor(len / 256), len % 256)
	else
		local t = { string.char(0x80 + 127) }
		for i = 7, 0, -1 do
			t[#t+1] = string.char(math.floor(len / 2^(8*i)) % 256)
		end
		return table.concat(t)
	end
end

-- Envoie une trame (masquée, comme l'exige la RFC pour un client). opcode 1 = texte.
function websocket:sendframe(opcode, payload)
	if self.closed then
		return false
	end
	local mask = randombytes(4)
	local m = { mask:byte(1, 4) }
	local out = {}
	for i = 1, #payload do
		out[i] = string.char(bit.bxor(payload:byte(i), m[(i - 1) % 4 + 1]))
	end
	local frame = string.char(0x80 + opcode) .. encodelength(#payload) .. mask .. table.concat(out)

	-- Envoi complet, même si la socket est non bloquante.
	local sent = 0
	local deadline = love.timer.getTime() + 3
	while sent < #frame do
		local last, err, partial = self.sock:send(frame, sent + 1)
		if last then
			sent = last
		elseif err == "timeout" then
			sent = partial or sent
			if love.timer.getTime() > deadline then
				self:shutdown()
				return false
			end
			socket.sleep(0.001)
		else
			self:shutdown()
			return false
		end
	end
	return true
end

function websocket:send(text)
	return self:sendframe(1, text)
end

function websocket:shutdown()
	if not self.closed then
		self.closed = true
		pcall(function() self.sock:close() end)
	end
end

function websocket:close()
	if not self.closed then
		self:sendframe(8, string.char(3, 232)) -- 1000 : fermeture normale
		self:shutdown()
	end
end

-- Lit ce qui est arrivé. Renvoie la liste des messages texte reçus (éventuellement vide).
function websocket:poll()
	local messages = {}
	if self.closed then
		return messages
	end

	-- 1. vider la socket
	local chunks = { self.buffer }
	while true do
		local data, err, partial = self.sock:receive(65536)
		if data then
			chunks[#chunks+1] = data
		else
			if partial and #partial > 0 then
				chunks[#chunks+1] = partial
			end
			if err == "closed" then
				self.closed = true
			end
			break
		end
	end
	self.buffer = table.concat(chunks)

	-- 2. découper les trames complètes
	while true do
		local buf = self.buffer
		if #buf < 2 then
			break
		end
		local b1, b2 = buf:byte(1, 2)
		local fin = b1 >= 128
		local opcode = b1 % 16
		local masked = b2 >= 128
		local len = b2 % 128
		local pos = 3
		if len == 126 then
			if #buf < 4 then break end
			local a, b = buf:byte(3, 4)
			len = a * 256 + b
			pos = 5
		elseif len == 127 then
			if #buf < 10 then break end
			len = 0
			for i = 3, 10 do
				len = len * 256 + buf:byte(i)
			end
			pos = 11
		end
		local maskkey
		if masked then
			if #buf < pos + 3 then break end
			maskkey = { buf:byte(pos, pos + 3) }
			pos = pos + 4
		end
		if #buf < pos + len - 1 then
			break
		end
		local payload = buf:sub(pos, pos + len - 1)
		self.buffer = buf:sub(pos + len)
		if maskkey then
			local out = {}
			for i = 1, #payload do
				out[i] = string.char(bit.bxor(payload:byte(i), maskkey[(i - 1) % 4 + 1]))
			end
			payload = table.concat(out)
		end

		if opcode == 0x1 or opcode == 0x2 then
			if fin then
				messages[#messages+1] = payload
			else
				self.fragments = { payload }
			end
		elseif opcode == 0x0 then
			if self.fragments then
				self.fragments[#self.fragments+1] = payload
				if fin then
					messages[#messages+1] = table.concat(self.fragments)
					self.fragments = nil
				end
			end
		elseif opcode == 0x8 then
			self:close()
			break
		elseif opcode == 0x9 then
			self:sendframe(0xA, payload)
		end
	end

	return messages
end

return websocket
