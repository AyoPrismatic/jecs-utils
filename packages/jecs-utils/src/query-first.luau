local jecs = require(script.Parent.Parent.jecs)

--- Returns the first entity in the query.
--- @param query: the query to get the first entity from
--- @param predicator: optional filter, if provided, it will return the first entity that matches the predicator
--- @return entity, T... : the first entity in the query and its component values
function query_first<T...>(query: jecs.Query<T...>, predicator: ((jecs.Entity, T...) -> boolean)?): (jecs.Entity, T...)
	local iterator = query:iter()
	if predicator then
		local found: any

		local function check(entity: any, ...): boolean
			if entity == nil then
				return true
			end
			if predicator(entity, ...) then
				found = table.pack(entity, ...)
				return true
			end
			return false
		end

		repeat
		until check(iterator())

		if not found then
			return nil :: any
		end
		return table.unpack(found, 1, found.n)
	else
		return iterator()
	end
end

return query_first
