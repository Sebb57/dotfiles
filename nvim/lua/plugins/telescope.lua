return {
    -- 0.1.8 relies on the old nvim-treesitter API and errors when previewing markdown
    'nvim-telescope/telescope.nvim', version = '^0.2.0',
    dependencies = { 'nvim-lua/plenary.nvim' },
    config = function()
            require("telescope").setup()
    end
}
