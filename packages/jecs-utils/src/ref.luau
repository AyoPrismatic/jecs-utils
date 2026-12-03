--!optimize 2
local jecs = require(script.Parent.Parent.jecs)
local refs: { [any]: any } = {}

local set_world = (nil :: any) :: jecs.World

--- Gets an entity the given key references to.
--- If the key is nil, an entirely new entity is created and returned.
--- If the key doesn't reference an entity, a new entity is made for it to reference and returned.
--- @param key: key to reference
--- @param initer: function to initialize the entity, this only gets called if the key doesn't reference an entity
--- @return Entity: the entity referenced by the key or a new entity
local function ref(key: any, initer: ((entity: jecs.Entity) -> ())?): jecs.Entity
	-- the initializer can change the world
	local owner, keys = set_world, refs

	if key ~= nil then
		local found = keys[key]
		if found and owner:contains(found) then
			return found
		end
	end

	local entity = owner:entity()
	if key ~= nil then
		-- first, the initializer can ask for the key too
		keys[key] = entity
	end

	if initer then
		local ok, err = pcall(initer, entity)
		if not ok then
			if key ~= nil and keys[key] == entity then
				keys[key] = nil
			end
			if owner:contains(entity) then
				-- a hook that throws here must not hide the first error
				pcall(owner.delete, owner, entity)
			end
			error(err, 0)
		end
	end

	return entity
end

local function __call(_, key: any, initer: (entity: jecs.Entity) -> ())
	return ref(key, initer)
end

--- Search for an entity referenced by the given key.
--- This will not not create a new entity if the key doesn't exist.
--- @param key: the key to search for
--- @return entity: the entity referenced by the key
local function find(key: any): jecs.Entity?
	if key == nil then
		return nil
	end
	local entity = refs[key]

	if entity and set_world and not set_world:contains(entity) then
		refs[key] = nil
		return nil
	end

	return entity
end

--- Modifies the entity that a key references to.
--- @param key: the key to modify
--- @param entity: the entity to reference
function set(key: any, entity: jecs.Entity)
	refs[key] = entity
end

function delete(key: any)
	if key == nil then
		return
	end
	refs[key] = nil
end

function world(wrld: jecs.World)
	set_world = wrld
	refs = {}
end

local metatable = {
	__call = __call,
}

local lib = {
	get = ref,
	set = set,
	find = find,
	delete = delete,
	world = world,
}

local REF = (setmetatable :: any)(lib, metatable) :: typeof(ref) & typeof(setmetatable(lib, metatable))

return REF
