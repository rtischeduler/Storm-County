--!native
local ZIGZAG = {
	0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, 12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28,
	35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51, 58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63,
}

local COS = {}
for x = 0, 7 do
	for u = 0, 7 do
		local c = u == 0 and math.sqrt(0.5) or 1
		COS[x * 8 + u] = 0.5 * c * math.cos((2 * x + 1) * u * math.pi / 16)
	end
end

local function fromBase64(text)
	local values = {}
	local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	for i = 1, 64 do
		values[string.byte(alphabet, i)] = i - 1
	end
	local out = buffer.create(#text // 4 * 3 + 3)
	local length, held, bits = 0, 0, 0
	for i = 1, #text do
		local v = values[string.byte(text, i)]
		if v then
			held = bit32.band(held * 64 + v, 0xFFFFFF)
			bits += 6
			if bits >= 8 then
				bits -= 8
				buffer.writeu8(out, length, bit32.band(bit32.rshift(held, bits), 255))
				length += 1
			end
		end
	end
	return out, length
end

local function huffman(counts, symbols)
	local tableOut = { min = {}, max = {}, first = {}, symbols = symbols }
	local code, k = 0, 1
	for len = 1, 16 do
		tableOut.first[len] = k
		tableOut.min[len] = code
		code += counts[len]
		k += counts[len]
		tableOut.max[len] = counts[len] > 0 and code - 1 or -1
		code *= 2
	end
	return tableOut
end

local function decode(base64, pause)
	local data, size = fromBase64(base64)
	local at = 0
	local function byte()
		local v = buffer.readu8(data, at)
		at += 1
		return v
	end
	local function word()
		local a = byte()
		return a * 256 + byte()
	end

	local quant, dc, ac = {}, {}, {}
	local width, height, components = 0, 0, {}
	local restart = 0
	local maxH, maxV = 1, 1
	assert(word() == 0xFFD8, "not a JPEG")

	while at < size do
		assert(byte() == 0xFF, "bad marker")
		local marker = byte()
		while marker == 0xFF do
			marker = byte()
		end
		local length = word()
		local stop = at + length - 2
		if marker == 0xDB then
			while at < stop do
				local info = byte()
				local values = {}
				for i = 1, 64 do
					values[i] = info >= 16 and word() or byte()
				end
				quant[info % 16] = values
			end
		elseif marker == 0xC4 then
			while at < stop do
				local info = byte()
				local counts, total = {}, 0
				for i = 1, 16 do
					counts[i] = byte()
					total += counts[i]
				end
				local symbols = {}
				for i = 1, total do
					symbols[i] = byte()
				end
				local target = info >= 16 and ac or dc
				target[info % 16] = huffman(counts, symbols)
			end
		elseif marker == 0xC0 or marker == 0xC1 then
			byte()
			height = word()
			width = word()
			for i = 1, byte() do
				local id = byte()
				local sampling = byte()
				local c = { id = id, h = sampling // 16, v = sampling % 16, q = byte(), pred = 0 }
				maxH, maxV = math.max(maxH, c.h), math.max(maxV, c.v)
				components[i] = c
			end
		elseif marker == 0xC2 then
			error("progressive JPEG is not supported")
		elseif marker == 0xDD then
			restart = word()
		elseif marker == 0xDA then
			for _ = 1, byte() do
				local id = byte()
				local tables = byte()
				for _, c in components do
					if c.id == id then
						c.dc, c.ac = dc[tables // 16], ac[tables % 16]
					end
				end
			end
			at = stop
			break
		end
		at = stop
	end

	local held, bits = 0, 0
	local function bit()
		if bits == 0 then
			held = byte()
			if held == 0xFF then
				byte()
			end
			bits = 8
		end
		bits -= 1
		return bit32.extract(held, bits)
	end
	local function receive(n)
		local v = 0
		for _ = 1, n do
			v = v * 2 + bit()
		end
		return v
	end
	local function symbol(h)
		local code = 0
		for len = 1, 16 do
			code = code * 2 + bit()
			if code <= h.max[len] then
				return h.symbols[h.first[len] + code - h.min[len]]
			end
		end
		error("bad Huffman code")
	end
	local function extend(v, n)
		if n > 0 and v < 2 ^ (n - 1) then
			return v - 2 ^ n + 1
		end
		return v
	end

	local mcusX = math.ceil(width / (8 * maxH))
	local mcusY = math.ceil(height / (8 * maxV))
	for _, c in components do
		c.stride = mcusX * c.h * 8
		c.rows = mcusY * c.v * 8
		c.plane = buffer.create(c.stride * c.rows)
	end

	local block = table.create(64, 0)
	local temp = table.create(64, 0)
	local function decodeBlock(c, bx, by)
		local q = quant[c.q]
		for i = 1, 64 do
			block[i] = 0
		end
		local n = symbol(c.dc)
		c.pred += extend(receive(n), n)
		block[1] = c.pred * q[1]
		local k = 2
		local flat = true
		while k <= 64 do
			local rs = symbol(c.ac)
			local run, s = rs // 16, rs % 16
			if s == 0 then
				if run ~= 15 then
					break
				end
				k += 16
			else
				k += run
				block[ZIGZAG[k] + 1] = extend(receive(s), s) * q[k]
				flat = false
				k += 1
			end
		end
		local base = by * 8 * c.stride + bx * 8
		if flat then
			local v = math.clamp(math.floor(block[1] / 8 + 128.5), 0, 255)
			for y = 0, 7 do
				buffer.fill(c.plane, base + y * c.stride, v, 8)
			end
			return
		end
		for v = 0, 7 do
			local r = v * 8
			for x = 0, 7 do
				local m = x * 8
				temp[r + x + 1] = block[r + 1] * COS[m] + block[r + 2] * COS[m + 1] + block[r + 3] * COS[m + 2] + block[r + 4] * COS[m + 3]
					+ block[r + 5] * COS[m + 4] + block[r + 6] * COS[m + 5] + block[r + 7] * COS[m + 6] + block[r + 8] * COS[m + 7]
			end
		end
		for y = 0, 7 do
			local m = y * 8
			for x = 1, 8 do
				local sum = temp[x] * COS[m] + temp[x + 8] * COS[m + 1] + temp[x + 16] * COS[m + 2] + temp[x + 24] * COS[m + 3]
					+ temp[x + 32] * COS[m + 4] + temp[x + 40] * COS[m + 5] + temp[x + 48] * COS[m + 6] + temp[x + 56] * COS[m + 7]
				buffer.writeu8(c.plane, base + y * c.stride + x - 1, math.clamp(math.floor(sum + 128.5), 0, 255))
			end
		end
	end

	local count = 0
	for my = 0, mcusY - 1 do
		for mx = 0, mcusX - 1 do
			if restart > 0 and count > 0 and count % restart == 0 then
				bits = 0
				at += 2
				for _, c in components do
					c.pred = 0
				end
			end
			for _, c in components do
				for v = 0, c.v - 1 do
					for h = 0, c.h - 1 do
						decodeBlock(c, mx * c.h + h, my * c.v + v)
					end
				end
			end
			count += 1
		end
		if pause then
			pause()
		end
	end

	local function sample(c, x, y)
		local fx = math.max(0, (x + 0.5) * c.h / maxH - 0.5)
		local fy = math.max(0, (y + 0.5) * c.v / maxV - 0.5)
		local x0, y0 = math.floor(fx), math.floor(fy)
		local limitX = math.ceil(width * c.h / maxH) - 1
		local limitY = math.ceil(height * c.v / maxV) - 1
		local x1, y1 = math.min(x0 + 1, limitX), math.min(y0 + 1, limitY)
		local tx, ty = fx - x0, fy - y0
		local top = buffer.readu8(c.plane, y0 * c.stride + x0) * (1 - tx) + buffer.readu8(c.plane, y0 * c.stride + x1) * tx
		local bottom = buffer.readu8(c.plane, y1 * c.stride + x0) * (1 - tx) + buffer.readu8(c.plane, y1 * c.stride + x1) * tx
		return top * (1 - ty) + bottom * ty
	end

	local pixels = buffer.create(width * height * 4)
	for y = 0, height - 1 do
		for x = 0, width - 1 do
			local Y = sample(components[1], x, y)
			local r, g, b = Y, Y, Y
			if components[3] then
				local cb = sample(components[2], x, y) - 128
				local cr = sample(components[3], x, y) - 128
				r = Y + 1.402 * cr
				g = Y - 0.344136 * cb - 0.714136 * cr
				b = Y + 1.772 * cb
			end
			local o = (y * width + x) * 4
			buffer.writeu8(pixels, o, math.clamp(math.floor(r + 0.5), 0, 255))
			buffer.writeu8(pixels, o + 1, math.clamp(math.floor(g + 0.5), 0, 255))
			buffer.writeu8(pixels, o + 2, math.clamp(math.floor(b + 0.5), 0, 255))
			buffer.writeu8(pixels, o + 3, 255)
		end
		if pause and y % 16 == 0 then
			pause()
		end
	end

	return pixels, width, height
end

return decode
