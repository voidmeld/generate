--!strict

local crypto = require "@lute/crypto"

return function(bytes: string): string
	local digest = crypto.digest(crypto.hash.sha256, bytes)
	local pieces = table.create(buffer.len(digest), "")
	for index = 0, buffer.len(digest) - 1 do
		pieces[index + 1] = string.format("%02x", buffer.readu8(digest, index))
	end
	return table.concat(pieces)
end
