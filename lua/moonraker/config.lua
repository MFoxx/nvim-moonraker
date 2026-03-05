local M = {}

M.defaults = {
	host = "localhost",
	port = 7125,
	poll_interval = 5, -- seconds between HTTP requests
	timeout = 5, -- curl timeout in seconds
	statusline = {
		enabled = true,
		prefix = "MK",
		show_filename = true,
		show_eta = true,
	},
}

function M.merge(user_config)
	return vim.tbl_deep_extend("force", M.defaults, user_config or {})
end

return M
