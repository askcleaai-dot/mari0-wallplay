-- Petit encodeur / décodeur JSON pour le protocole WallPlay.
-- json.null représente la valeur JSON null (dans les deux sens).

local json = {}

json.null = setmetatable({}, { __tostring = function() return "null" end })

---------------------------------------------------------------- encodage

local escapes = { ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

local function encodestring(s)
	return '"' .. s:gsub('[%c"\\]', function(c)
		return escapes[c] or string.format("\\u%04x", c:byte())
	end) .. '"'
end

local function isarray(t)
	if next(t) == nil then
		return getmetatable(t) == json.array
	end
	local n = 0
	for k in pairs(t) do
		if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
			return false
		end
		n = math.max(n, k)
	end
	return n == #t
end

-- Marque une table vide comme tableau JSON : setmetatable({}, json.array)
json.array = {}

local encode

encode = function(v, out)
	local t = type(v)
	if v == nil or v == json.null then
		out[#out+1] = "null"
	elseif t == "boolean" then
		out[#out+1] = v and "true" or "false"
	elseif t == "number" then
		if v ~= v or v == math.huge or v == -math.huge then
			out[#out+1] = "null"
		elseif math.floor(v) == v and math.abs(v) < 1e15 then
			out[#out+1] = string.format("%d", v)
		else
			out[#out+1] = string.format("%.14g", v)
		end
	elseif t == "string" then
		out[#out+1] = encodestring(v)
	elseif t == "table" then
		if isarray(v) then
			out[#out+1] = "["
			for i = 1, #v do
				if i > 1 then out[#out+1] = "," end
				encode(v[i], out)
			end
			out[#out+1] = "]"
		else
			out[#out+1] = "{"
			local first = true
			for k, val in pairs(v) do
				if not first then out[#out+1] = "," end
				first = false
				out[#out+1] = encodestring(tostring(k))
				out[#out+1] = ":"
				encode(val, out)
			end
			out[#out+1] = "}"
		end
	else
		error("json: impossible d'encoder une valeur de type " .. t)
	end
end

function json.encode(v)
	local out = {}
	encode(v, out)
	return table.concat(out)
end

---------------------------------------------------------------- décodage

local function decodeerror(s, i, msg)
	error(string.format("json: %s à la position %d", msg, i), 0)
end

local function skip(s, i)
	return s:find("[^ \t\r\n]", i) or #s + 1
end

local function utf8char(code)
	if code < 0x80 then
		return string.char(code)
	elseif code < 0x800 then
		return string.char(0xC0 + math.floor(code / 0x40), 0x80 + code % 0x40)
	elseif code < 0x10000 then
		return string.char(0xE0 + math.floor(code / 0x1000), 0x80 + math.floor(code / 0x40) % 0x40, 0x80 + code % 0x40)
	else
		return string.char(0xF0 + math.floor(code / 0x40000), 0x80 + math.floor(code / 0x1000) % 0x40,
			0x80 + math.floor(code / 0x40) % 0x40, 0x80 + code % 0x40)
	end
end

local decodevalue

local function decodestring(s, i)
	-- s:sub(i, i) == '"'
	local parts = {}
	local j = i + 1
	while true do
		local k = s:find('["\\]', j)
		if not k then
			decodeerror(s, i, "chaîne non terminée")
		end
		parts[#parts+1] = s:sub(j, k - 1)
		if s:sub(k, k) == '"' then
			return table.concat(parts), k + 1
		end
		local c = s:sub(k + 1, k + 1)
		if c == "u" then
			local code = tonumber(s:sub(k + 2, k + 5), 16)
			if not code then
				decodeerror(s, k, "échappement \\u invalide")
			end
			local nextj = k + 6
			if code >= 0xD800 and code <= 0xDBFF and s:sub(nextj, nextj + 1) == "\\u" then
				local low = tonumber(s:sub(nextj + 2, nextj + 5), 16)
				if low and low >= 0xDC00 and low <= 0xDFFF then
					code = 0x10000 + (code - 0xD800) * 0x400 + (low - 0xDC00)
					nextj = nextj + 6
				end
			end
			parts[#parts+1] = utf8char(code)
			j = nextj
		else
			local map = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
			if not map[c] then
				decodeerror(s, k, "échappement invalide")
			end
			parts[#parts+1] = map[c]
			j = k + 2
		end
	end
end

decodevalue = function(s, i)
	i = skip(s, i)
	local c = s:sub(i, i)
	if c == "{" then
		local obj = {}
		i = skip(s, i + 1)
		if s:sub(i, i) == "}" then
			return obj, i + 1
		end
		while true do
			i = skip(s, i)
			if s:sub(i, i) ~= '"' then
				decodeerror(s, i, "clé attendue")
			end
			local key
			key, i = decodestring(s, i)
			i = skip(s, i)
			if s:sub(i, i) ~= ":" then
				decodeerror(s, i, "':' attendu")
			end
			obj[key], i = decodevalue(s, i + 1)
			i = skip(s, i)
			local d = s:sub(i, i)
			if d == "}" then
				return obj, i + 1
			elseif d ~= "," then
				decodeerror(s, i, "',' ou '}' attendu")
			end
			i = i + 1
		end
	elseif c == "[" then
		local arr = setmetatable({}, json.array)
		i = skip(s, i + 1)
		if s:sub(i, i) == "]" then
			return arr, i + 1
		end
		local n = 0
		while true do
			n = n + 1
			arr[n], i = decodevalue(s, i)
			i = skip(s, i)
			local d = s:sub(i, i)
			if d == "]" then
				return arr, i + 1
			elseif d ~= "," then
				decodeerror(s, i, "',' ou ']' attendu")
			end
			i = i + 1
		end
	elseif c == '"' then
		return decodestring(s, i)
	elseif s:sub(i, i + 3) == "true" then
		return true, i + 4
	elseif s:sub(i, i + 4) == "false" then
		return false, i + 5
	elseif s:sub(i, i + 3) == "null" then
		return json.null, i + 4
	else
		local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", i)
		if not num or num == "" or not tonumber(num) then
			decodeerror(s, i, "valeur inattendue")
		end
		return tonumber(num), i + #num
	end
end

function json.decode(s)
	local v, i = decodevalue(s, 1)
	i = skip(s, i)
	if i <= #s then
		decodeerror(s, i, "texte en trop")
	end
	return v
end

return json
