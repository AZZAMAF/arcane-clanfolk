--!strict
-- Minimal signal. Handlers run synchronously in connection order.

export type Signal = {
	Connect: (self: Signal, handler: (...any) -> ()) -> () -> (),
	Fire: (self: Signal, ...any) -> (),
}

local Signal = {}

function Signal.new(): Signal
	local handlers: { [number]: (...any) -> () } = {}
	local nextId = 0
	local self = {}

	function self.Connect(_: Signal, handler: (...any) -> ()): () -> ()
		nextId += 1
		local id = nextId
		handlers[id] = handler
		return function()
			handlers[id] = nil
		end
	end

	function self.Fire(_: Signal, ...: any)
		for _, handler in handlers do
			handler(...)
		end
	end

	return (self :: any) :: Signal
end

return Signal
