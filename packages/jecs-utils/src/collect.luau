--!nonstrict

type Signal<T...> = {
	Connect: (self: any, listener: (T...) -> ()) -> any,
}
type SignalLower<T...> = {
	connect: (self: any, listener: (T...) -> ()) -> any,
}

type SignalOn<T...> = {
	on: (self: any, listener: (T...) -> ()) -> any,
}

type Subscribe<T...> = {
	subscribe: (self: any, listener: (T...) -> ()) -> any,
}

type Callback<T...> = (listener: (T...) -> ()) -> any

type Cleanup = () -> ()

type Event<T...> = Signal<T...> | RBXScriptSignal<T...>

export type CollectIterator<T...> = typeof(setmetatable(
	{} :: {
		iter: () -> () -> (number, T...),
		disconnect: () -> (),
	},
	{} :: { __iter: () -> (number, T...) }
))

local function collect<T...>(
	event: Callback<T...> | Signal<T...> | SignalLower<T...> | SignalOn<T...> | Subscribe<T...> | RBXScriptSignal<T...>
)
	local storage = {}
	local first, last = 1, 0

	local function store(...)
		last += 1
		storage[last] = table.pack(...)
	end

	local iter = function()
		local n = last - first + 1
		return function()
			if n <= 0 then
				return nil
			end

			local arguments = storage[first]
			storage[first] = nil
			first += 1

			n -= 1
			return n + 1, table.unpack(arguments, 1, arguments.n)
		end
	end

	local disconnect

	if type(event) == "function" then
		disconnect = event(store)
	elseif type(event) == "table" then
		local event_any = event :: any

		if event_any.Connect then
			disconnect = event_any:Connect(store)
		elseif event_any.connect then
			disconnect = event_any:connect(store)
		elseif event_any.on then
			disconnect = event_any:on(store)
		elseif event_any.subscribe then
			disconnect = event_any:subscribe(store)
		end
	elseif typeof(event) == "RBXScriptSignal" then
		disconnect = event:Connect(store)
	end

	local function disconnect_fn()
		if not disconnect then
			return
		end
		if type(disconnect) == "function" then
			disconnect()
		elseif type(disconnect) == "table" then
			if disconnect.Disconnect then
				disconnect:Disconnect()
			elseif disconnect.disconnect then
				disconnect:disconnect()
			elseif disconnect.Destroy then
				disconnect:Destroy()
			elseif disconnect.destroy then
				disconnect:destroy()
			end
		elseif typeof(disconnect) == "RBXScriptConnection" then
			disconnect:Disconnect()
		end
	end

	local collect_iter = setmetatable({
		iter = iter,
		disconnect = disconnect_fn,
	}, { __iter = iter }) :: any

	return collect_iter :: CollectIterator<T...>
end

return collect
