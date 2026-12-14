--[[
	Mari0 pour WallPlay.

	Quand WallPlay lance le jeu (variable d'environnement WALLPLAY_URL), ce module :
	  - se connecte à WallPlay et dit bonjour (hello) ;
	  - transforme le niveau reçu (les formes tracées sur le mur) en carte Mari0 ;
	  - remplace le clavier, la souris et les manettes par les commandes envoyées par WallPlay ;
	  - termine la partie quand un joueur touche l'arrivée (end), et répond à stop par end puis bye.

	Le reste de Mari0 tourne sans changement : physique, ennemis, portails, blocs.
]]

local json = require("wallplay.json")
local websocket = require("wallplay.websocket")

local wp = {}

wp.GAME_ID = "mari0"
wp.GAME_VERSION = "0.1.0"
wp.TAG_PREFIX = "mari0"

-- Tuiles et entités de Mari0 (voir graphics/SMB/smbtiles.png et entity.lua).
local TILE_EMPTY = 1
local TILE_GROUND = 2
local TILE_BRICK = 7
local TILE_QUESTION = 8
local ENTITY_MUSHROOM = 2
local ENTITY_GOOMBA = 6
local ENTITY_KOOPA = 7

local ROWS = 15             -- hauteur d'une carte Mari0, en tuiles
local VISIBLE_HEIGHT = 224  -- hauteur visible, en pixels Mari0 (14 tuiles : la 1re et la 15e sont à moitié cachées)

local STICK_THRESHOLD = 0.3
local VERTICAL_THRESHOLD = 0.5

wp.connected = false
wp.level = nil
wp.started = false
wp.paused = false
wp.ended = false
wp.inputs = {}      -- dernier état des commandes, par index de joueur WallPlay
wp.previous = {}    -- état de l'image précédente, pour détecter les appuis
wp.aim = {}         -- dernier angle de visée par joueur Mari0
wp.playerindex = {} -- joueur Mari0 (1..4) -> index WallPlay
wp.goals = {}       -- polygones de l'arrivée, en pixels de sortie
wp.spawns = {}      -- points de départ des joueurs, en coordonnées de carte

---------------------------------------------------------------- connexion et messages

function wp.send(message)
	if wp.ws and not wp.ws.closed then
		wp.ws:send(json.encode(message))
	end
end

function wp.log(level, message)
	print("[wallplay] " .. message)
	wp.send({ type = "log", level = level, message = message })
end

local function fail(message)
	print("[wallplay] " .. message)
	if wp.ws then
		wp.log("error", message)
		wp.ws:close()
	end
	love.event.quit(1)
end

function wp.load()
	gamestate = "wallplay"
	love.graphics.setBackgroundColor(0, 0, 0)

	local url = os.getenv("WALLPLAY_URL")
	local token = os.getenv("WALLPLAY_TOKEN") or ""
	local ws, err = websocket.connect(url, 5)
	if not ws then
		fail(err)
		return
	end
	wp.ws = ws
	wp.send({
		type = "hello",
		protocol = 1,
		token = token,
		gameId = wp.GAME_ID,
		gameVersion = wp.GAME_VERSION,
	})
	wp.connected = true

	-- Mari0 relance le niveau après chaque mort : on replace alors les joueurs sur leurs départs.
	local originalstartlevel = startlevel
	startlevel = function(...)
		originalstartlevel(...)
		wp.placeplayers()
	end
end

local function handle(message)
	local t = message.type
	if t == "welcome" then
		wp.log("info", "Mari0 connecté à WallPlay (session " .. tostring(message.sessionId) .. ")")
	elseif t == "level" then
		local ok, err = pcall(wp.buildlevel, message.level)
		if not ok then
			fail("niveau impossible à construire : " .. tostring(err))
			return
		end
		wp.send({ type = "ready" })
	elseif t == "start" then
		wp.start()
	elseif t == "input" then
		wp.inputs[message.player] = message
	elseif t == "pause" then
		if not wp.paused then
			wp.paused = true
			wp.pausedsources = love.audio.pause()
		end
	elseif t == "resume" then
		if wp.paused then
			wp.paused = false
			if wp.pausedsources then
				love.audio.play(wp.pausedsources)
				wp.pausedsources = nil
			end
		end
	elseif t == "stop" then
		wp.stop(message.reason)
	end
	-- Les types inconnus sont ignorés, comme le demande le protocole.
end

-- Appelé au début de love.update. Renvoie true si le jeu doit avancer pendant cette image.
function wp.update(dt)
	if not wp.ws then
		return false
	end
	for _, raw in ipairs(wp.ws:poll()) do
		local ok, message = pcall(json.decode, raw)
		if ok and type(message) == "table" then
			handle(message)
		else
			wp.log("warn", "message illisible ignoré")
		end
		if wp.quitting then
			return false
		end
	end
	if wp.ws.closed and not wp.quitting then
		-- WallPlay a coupé la connexion : on s'en va.
		wp.quitting = true
		love.event.quit()
		return false
	end

	if not wp.started or wp.paused or wp.quitting then
		return false
	end

	-- Banc d'essai : captures d'écran dans le dossier de sauvegarde (WALLPLAY_DEBUG_SHOTS=1).
	if os.getenv("WALLPLAY_DEBUG_SHOTS") then
		wp.shottime = (wp.shottime or 0) + dt
		wp.shotn = wp.shotn or 0
		local times = { 0.5, 2.0, 6.5 }
		if times[wp.shotn + 1] and wp.shottime >= times[wp.shotn + 1] then
			wp.shotn = wp.shotn + 1
			local name = "shot-" .. wp.shotn .. ".png"
			love.graphics.captureScreenshot(function(img)
				img:encode("png", name)
				print("[wallplay] capture : " .. love.filesystem.getSaveDirectory() .. "/" .. name)
			end)
		end
	end

	if gamestate == "game" and objects and objects["player"] then
		wp.dispatchinputs()
		if not wp.ended then
			wp.checkgoal()
		end
	end
	return not wp.ended
end

function wp.start()
	wp.started = true
	gamestate = "game"
	startlevel(marioworld .. "-" .. mariolevel)
	wp.send({ type = "state", status = "Course vers l'arrivée !" })
end

function wp.scores(winner)
	local scores = {}
	for i = 1, players do
		scores[i] = { player = wp.playerindex[i], score = (i == winner) and 1 or 0 }
	end
	return scores
end

function wp.finish(winner)
	if wp.ended then
		return
	end
	wp.ended = true
	wp.send({
		type = "end",
		scores = wp.scores(winner),
		winner = winner and wp.playerindex[winner] or json.null,
	})
end

function wp.stop(reason)
	if wp.started and not wp.ended then
		wp.finish(nil)
	end
	wp.send({ type = "bye" })
	wp.ws:close()
	wp.quitting = true
	love.event.quit()
end

---------------------------------------------------------------- commandes

local function inputof(i)
	return wp.inputs[wp.playerindex[i]]
end

local function axes(i)
	local input = inputof(i)
	if not input or type(input.axes) ~= "table" then
		return 0, 0, 0, 0
	end
	local a = input.axes
	return tonumber(a.moveX) or 0, tonumber(a.moveY) or 0, tonumber(a.aimX) or 0, tonumber(a.aimY) or 0
end

local function button(i, name)
	local input = inputof(i)
	return input ~= nil and type(input.buttons) == "table" and input.buttons[name] == true
end

-- État d'une commande Mari0 (utilisé par checkkey dans game.lua).
function wp.key(i, name)
	local mx, my = axes(i)
	if name == "right" then
		return mx > STICK_THRESHOLD
	elseif name == "left" then
		return mx < -STICK_THRESHOLD
	elseif name == "down" then
		return my > VERTICAL_THRESHOLD
	elseif name == "up" then
		return my < -VERTICAL_THRESHOLD
	elseif name == "run" then
		return button(i, "fire")
	elseif name == "jump" then
		return button(i, "jump")
	end
	return false
end

-- Angle de visée du pistolet à portails, dans la convention de Mari0 (0 = vers le haut, -pi/2 = vers la droite).
-- Le stick droit vise ; sans stick droit (clavier), on vise dans la direction du déplacement.
function wp.aimangle(i)
	local mx, my, ax, ay = axes(i)
	if ax * ax + ay * ay > STICK_THRESHOLD * STICK_THRESHOLD then
		wp.aim[i] = math.atan2(-ax, -ay)
	elseif mx * mx + my * my > STICK_THRESHOLD * STICK_THRESHOLD then
		wp.aim[i] = math.atan2(-mx, -my)
	end
	return wp.aim[i]
end

local function snapshot(i)
	return {
		jump = wp.key(i, "jump"),
		fire = wp.key(i, "run"),
		left = wp.key(i, "left"),
		right = wp.key(i, "right"),
		up = wp.key(i, "up"),
		action = button(i, "action"),
		alt = button(i, "alt"),
	}
end

-- Transforme les changements d'état en appuis / relâchements, comme le faisaient les touches.
function wp.dispatchinputs()
	for i = 1, players do
		local p = objects["player"][i]
		local now = snapshot(i)
		local before = wp.previous[i] or {}
		wp.previous[i] = now
		if p then
			local free = not noupdate and p.controlsenabled
			if now.jump and not before.jump then
				p:jump()
			elseif before.jump and not now.jump then
				p:stopjump()
			end
			if now.fire and not before.fire then
				p:fire()
			end
			if now.left and not before.left then
				p:leftkey()
			end
			if now.right and not before.right then
				p:rightkey()
			end
			if now.up and not before.up and free then
				p:use()
			end
			if free and not p.vine then
				if now.action and not before.action then
					shootportal(i, 1, p.x + 6/16, p.y + 6/16, p.pointingangle)
				end
				if now.alt and not before.alt then
					shootportal(i, 2, p.x + 6/16, p.y + 6/16, p.pointingangle)
				end
			end
		end
	end
end

-- Commandes Mari0 qui renvoient vers WallPlay (voir checkkey dans game.lua).
local function wallplaycontrols(i)
	local c = {}
	for _, name in ipairs({ "right", "left", "down", "up", "run", "jump" }) do
		c[name] = { "wp", i, name }
	end
	-- Ces actions sont déclenchées par wp.dispatchinputs, pas par une touche.
	for _, name in ipairs({ "aimx", "aimy", "portal1", "portal2", "reload", "use" }) do
		c[name] = { "wp", i, "none" }
	end
	return c
end

---------------------------------------------------------------- géométrie

local function pointinpolygon(x, y, poly)
	local inside = false
	local n = #poly
	local j = n
	for i = 1, n do
		local xi, yi = poly[i].x, poly[i].y
		local xj, yj = poly[j].x, poly[j].y
		if (yi > y) ~= (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi then
			inside = not inside
		end
		j = i
	end
	return inside
end

local function pointinshape(x, y, shape)
	for _, poly in ipairs(shape.polygons) do
		if pointinpolygon(x, y, poly) then
			return true
		end
	end
	return false
end

local function hastag(shape, tag)
	if type(shape.tags) ~= "table" then
		return false
	end
	for _, t in ipairs(shape.tags) do
		if t == tag then
			return true
		end
	end
	return false
end

-- Une tuile de carte (x, y) en pixels de sortie : la tuile y couvre de ((y-1)*16-8) à (y*16-8) pixels Mari0.
local function cellrect(x, y)
	local s = 16 * scale
	local x0 = (x - 1) * s
	local y0 = ((y - 1) * 16 - 8) * scale
	return x0, y0, x0 + s, y0 + s
end

-- Part de la tuile couverte par la forme (échantillonnage 4 × 4, limité à l'image projetée).
local function coverage(shape, x, y, outw, outh)
	local x0, y0, x1, y1 = cellrect(x, y)
	x1 = math.min(x1, outw)
	y0 = math.max(y0, 0)
	y1 = math.min(y1, outh)
	if x1 <= x0 or y1 <= y0 then
		return 0
	end
	local b = shape.bounds
	if b and (b.x > x1 or b.y > y1 or b.x + b.width < x0 or b.y + b.height < y0) then
		return 0
	end
	local hits = 0
	for sy = 0, 3 do
		for sx = 0, 3 do
			local px = x0 + (sx + 0.5) * (x1 - x0) / 4
			local py = y0 + (sy + 0.5) * (y1 - y0) / 4
			if pointinshape(px, py, shape) then
				hits = hits + 1
			end
		end
	end
	return hits / 16
end

-- Pixels de sortie -> coordonnées de carte Mari0 (en tuiles).
local function tomap(px, py)
	return px / (16 * scale), (py / scale + 8) / 16
end

-- Pixels de sortie -> tuile (colonne, ligne).
local function tocell(px, py)
	local mx, my = tomap(px, py)
	return math.floor(mx) + 1, math.floor(my) + 1
end

---------------------------------------------------------------- niveau

local function shapesof(level, role)
	local list = {}
	for _, s in ipairs(level.shapes) do
		if s.role == role then
			list[#list+1] = s
		end
	end
	return list
end

local function solid(cells, x, y)
	local c = cells[x] and cells[x][y]
	return c == nil or c.tile ~= TILE_EMPTY
end

-- Remonte depuis (x, y) jusqu'à une tuile libre.
local function freecell(cells, x, y)
	x = math.max(1, math.min(#cells, x))
	y = math.max(1, math.min(ROWS - 1, y))
	while y > 1 and solid(cells, x, y) do
		y = y - 1
	end
	return x, y
end

local function setwindow(outw, outh)
	scale = outh / VISIBLE_HEIGHT
	width = math.ceil(outw / (16 * scale) - 0.001)
	love.window.setMode(outw, outh, { borderless = true, fullscreen = false, vsync = vsync, resizable = false })
	love.window.setTitle("Mari0")
	uispace = math.floor(width * 16 * scale / 4)
	gamewidth = love.graphics.getWidth()
	gameheight = love.graphics.getHeight()
	if shaders then
		shaders:refresh()
	end
	love.graphics.setPointSize(3 * scale)
	love.graphics.setLineWidth(3 * scale)
end

local function hexcolor(hex)
	local r, g, b = tostring(hex):match("^#(%x%x)(%x%x)(%x%x)$")
	if not r then
		return nil
	end
	return { tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255 }
end

function wp.buildlevel(level)
	wp.level = level
	local outw, outh = level.output.width, level.output.height
	setwindow(outw, outh)

	-- Joueurs : 4 au plus, comme dans Mari0.
	players = math.min(#level.players, 4)
	wp.playerindex = {}
	mouseowner = 0
	for i = 1, players do
		local p = level.players[i]
		wp.playerindex[i] = p.index
		controls[i] = wallplaycontrols(i)
		local color = hexcolor(p.color)
		if color and mariocolors[i] then
			mariocolors[i][1] = color -- casquette et salopette à la couleur du joueur
		end
	end

	-- 1. Les tuiles : hors du terrain = solide (WallPlay le laisse noir), obstacles = blocs.
	local playables = shapesof(level, "playable")
	local obstacles = shapesof(level, "obstacle")
	-- Les zones interdites (fenêtre, miroir) restent noires mais bloquent comme un obstacle.
	for _, s in ipairs(shapesof(level, "forbidden")) do
		obstacles[#obstacles+1] = s
	end

	local function tilefor(shape)
		if hastag(shape, wp.TAG_PREFIX .. ":brick") then
			return TILE_BRICK
		elseif hastag(shape, wp.TAG_PREFIX .. ":question") then
			return TILE_QUESTION
		end
		return TILE_GROUND
	end

	local cells = {}
	for x = 1, width do
		cells[x] = {}
		for y = 1, ROWS do
			local open = 0
			for _, s in ipairs(playables) do
				open = math.max(open, coverage(s, x, y, outw, outh))
			end
			cells[x][y] = { tile = (open < 0.5 or y == ROWS) and TILE_GROUND or TILE_EMPTY }
		end
	end

	-- Chaque obstacle remplit les tuiles qu'il couvre au moins à moitié. Une forme plus fine qu'une tuile
	-- (une étagère) garde quand même, dans chaque colonne qu'elle traverse, sa tuile la plus couverte.
	for _, s in ipairs(obstacles) do
		local tile = tilefor(s)
		for x = 1, width do
			local besty, bestcover = nil, 0
			local filled = false
			for y = 1, ROWS - 1 do
				local c = coverage(s, x, y, outw, outh)
				if c >= 0.5 then
					cells[x][y].tile = tile
					filled = true
				elseif c > bestcover then
					besty, bestcover = y, c
				end
			end
			if not filled and besty and bestcover >= 0.125 then
				cells[x][besty].tile = tile
			end
		end
	end

	-- 2. Un champignon dans le bloc « ? » le plus proche du centre de chaque forme « ? ».
	for _, s in ipairs(obstacles) do
		if hastag(s, wp.TAG_PREFIX .. ":question") then
			local cx, cy = tocell(s.bounds.x + s.bounds.width / 2, s.bounds.y + s.bounds.height / 2)
			local best, bestd
			for x = 1, width do
				for y = 1, ROWS do
					if cells[x][y].tile == TILE_QUESTION then
						local d = (x - cx) ^ 2 + (y - cy) ^ 2
						if not bestd or d < bestd then
							best, bestd = cells[x][y], d
						end
					end
				end
			end
			if best then
				best.entity = ENTITY_MUSHROOM
			end
		end
	end

	-- 3. Départs : ennemis (étiquettes) et joueurs (sans étiquette).
	wp.spawns = {}
	for _, s in ipairs(shapesof(level, "spawn")) do
		local b = s.bounds
		local cx, cy = tocell(b.x + b.width / 2, b.y + b.height - 1)
		local x, y = freecell(cells, cx, cy)
		if hastag(s, wp.TAG_PREFIX .. ":goomba") then
			cells[x][y].entity = ENTITY_GOOMBA
		elseif hastag(s, wp.TAG_PREFIX .. ":koopa") then
			cells[x][y].entity = ENTITY_KOOPA
		else
			local mx = tomap(b.x + b.width / 2, 0)
			wp.spawns[#wp.spawns+1] = { x = mx, row = y }
		end
	end
	if #wp.spawns == 0 then
		-- Pas de départ : la première tuile libre posée sur un sol, en partant de la gauche.
		for x = 1, width do
			for y = ROWS - 1, 2, -1 do
				if not solid(cells, x, y) and solid(cells, x, y + 1) then
					wp.spawns[1] = { x = x - 0.5, row = y }
					break
				end
			end
			if #wp.spawns > 0 then
				break
			end
		end
		if #wp.spawns == 0 then
			wp.spawns[1] = { x = 2.5, row = 2 }
		end
	end

	-- 4. L'arrivée : ses polygones, pour la détection et le dessin.
	wp.goals = {}
	for _, s in ipairs(shapesof(level, "goal")) do
		wp.goals[#wp.goals+1] = s
	end

	-- 5. La carte au format Mari0, dans un mappack à part.
	local entries = {}
	for y = 1, ROWS do
		for x = 1, width do
			local c = cells[x][y]
			entries[#entries+1] = c.entity and (c.tile .. "-" .. c.entity) or tostring(c.tile)
		end
	end
	local mapdata = table.concat(entries, ",") .. ";background=2;spriteset=1;music=2;timelimit=400"

	mappack = "wallplay"
	love.filesystem.createDirectory("mappacks/" .. mappack)
	assert(love.filesystem.write("mappacks/" .. mappack .. "/1-1.txt", mapdata))
	assert(love.filesystem.write("mappacks/" .. mappack .. "/settings.txt", "name=wallplay\nlives=0\n"))

	-- Pas de compte à rebours ni d'écran « monde 1-1 » trop long : on joue sur un mur, pas dans un menu.
	infinitetime = true
	levelscreentime = 1
	editormode = false
	testlevel = false

	game_load()
	gamestate = "wallplay"
	love.graphics.setBackgroundColor(0, 0, 0)

	wp.log("info", string.format("niveau Mari0 : %d x %d tuiles (%.2f px par pixel Mari0), %d joueur(s), %d arrivée(s)",
		width, ROWS, scale, players, #wp.goals))
end

-- Place chaque joueur sur un départ (appelé après chaque startlevel).
function wp.placeplayers()
	if not objects or not objects["player"] then
		return
	end
	for i = 1, players do
		local p = objects["player"][i]
		local s = wp.spawns[(i - 1) % #wp.spawns + 1]
		local extra = math.floor((i - 1) / #wp.spawns) * 0.5
		if p and s then
			p.x = s.x - p.width / 2 + extra
			p.y = s.row - p.height
			p.speedx, p.speedy = 0, 0
		end
	end
	wp.previous = {}
end

---------------------------------------------------------------- arrivée

function wp.checkgoal()
	if #wp.goals == 0 or levelfinished then
		return
	end
	for i = 1, players do
		local p = objects["player"][i]
		if p and not p.dead then
			-- centre du joueur, en pixels de sortie
			local px = (p.x + p.width / 2) * 16 * scale
			local py = ((p.y + p.height / 2) * 16 - 8) * scale
			for _, g in ipairs(wp.goals) do
				if pointinshape(px, py, g) then
					love.audio.stop()
					playsound(levelendsound)
					wp.finish(i)
					wp.log("info", "le joueur " .. wp.playerindex[i] .. " a atteint l'arrivée")
					return
				end
			end
		end
	end
end

-- Dessine l'arrivée par-dessus le jeu : un contour doré qui pulse et une étoile qui tourne.
function wp.draw()
	if gamestate ~= "game" or #wp.goals == 0 then
		return
	end
	love.graphics.push()
	love.graphics.origin()
	love.graphics.setScissor()
	local t = love.timer.getTime()
	local pulse = 0.6 + 0.4 * math.sin(t * 4)
	love.graphics.setLineWidth(math.max(2, 1.5 * scale))
	love.graphics.setLineJoin("bevel")
	for _, g in ipairs(wp.goals) do
		for _, poly in ipairs(g.polygons) do
			local pts = {}
			for _, p in ipairs(poly) do
				pts[#pts+1] = p.x
				pts[#pts+1] = p.y
			end
			love.graphics.setColor(1, 0.85, 0.2, 0.25 * pulse)
			if #poly >= 3 then
				local ok, triangles = pcall(love.math.triangulate, pts)
				if ok then
					for _, tri in ipairs(triangles) do
						love.graphics.polygon("fill", tri)
					end
				end
			end
			love.graphics.setColor(1, 0.85, 0.2, pulse)
			love.graphics.polygon("line", pts)
		end
		local b = g.bounds
		if starimg and starquad then
			local frame = math.floor(t * 8) % 4 + 1
			love.graphics.setColor(1, 1, 1, 1)
			local size = math.min(2, math.max(1, math.min(b.width, b.height) / (16 * scale) * 0.6))
			love.graphics.draw(starimg, starquad[frame], b.x + b.width / 2, b.y + b.height / 2, 0,
				scale * size, scale * size, 8, 8)
		end
	end
	love.graphics.setColor(1, 1, 1, 1)
	love.graphics.setLineWidth(3 * scale)
	love.graphics.pop()
end

return wp
