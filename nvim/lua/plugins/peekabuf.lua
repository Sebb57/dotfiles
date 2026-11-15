-- local checkout when it exists (dev), the published plugin everywhere else
local dev = vim.fn.expand("~/perso/peekabuf.nvim")
local spec = {
    opts = {
        vertical = true,
    },
}

if vim.uv.fs_stat(dev) then
    spec.dir = dev
else
    spec[1] = "Sebb57/peekabuf.nvim"
end

return spec
