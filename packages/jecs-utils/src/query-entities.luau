local jecs = require(script.Parent.Parent.jecs)

--- Fast way to gather all entities that match the query into an array.
--- @param query: the query to get entities from
--- @return entities: an array of entities
function query_entities(query: jecs.Query<...any>)
	local archetypes = query:archetypes()
	local entities

	if #archetypes > 1 then
		-- counting first is cheaper than growing the array over and over
		local total = 0
		for _, archetype in archetypes do
			total += #archetype.entities
		end
		entities = table.create(total)
	else
		entities = {}
	end

	local at = 1
	for _, archetype in archetypes do
		local list = archetype.entities
		table.move(list, 1, #list, at, entities)
		at += #list
	end

	return entities
end

return query_entities
