local jecs = require(script.Parent.Parent.jecs)

-- jecs returns nothing at all if there is no match, a caller such as `source(query_first(query))` needs a nil
local function or_nil(...)
	if select("#", ...) == 0 then
		return nil
	end
	return ...
end

--- Returns the first entity in the query.
--- @param query: the query to get the first entity from
--- @param predicator: optional filter, if provided, it will return the first entity that matches the predicator
--- @return entity, T... : the first entity in the query and its component values
function query_first<T...>(query: jecs.Query<T...>, predicator: ((jecs.Entity, T...) -> boolean)?): (jecs.Entity?, T...)
	local iterator = query:iter()
	if predicator then
		-- the common widths without a call with varargs for every rejected entity
		local check_first = predicator :: any
		local width = #(query :: any).ids
		if width == 1 then
			while true do
				local entity, a = iterator()
				if entity == nil then
					return nil :: any
				elseif check_first(entity, a) then
					return entity, a
				end
			end
		elseif width == 2 then
			while true do
				local entity, a, b = iterator()
				if entity == nil then
					return nil :: any
				elseif check_first(entity, a, b) then
					return entity, a, b
				end
			end
		elseif width == 3 then
			while true do
				local entity, a, b, c = iterator()
				if entity == nil then
					return nil :: any
				elseif check_first(entity, a, b, c) then
					return entity, a, b, c
				end
			end
		end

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
		return or_nil(iterator())
	end
end

return query_first
