--!strict

return function(seed: number)
	return function(limit: number): number
		seed = (seed * 48271) % 2147483647
		return seed % limit
	end
end
