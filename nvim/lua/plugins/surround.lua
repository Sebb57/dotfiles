return {
    "kylechui/nvim-surround",
    version = "^4.0.0", -- Use for stability; omit to use `main` branch for the latest features
    event = "VeryLazy",
    -- Optional: See `:h nvim-surround.configuration` and `:h nvim-surround.setup` for details
    config = function()
        require("nvim-surround").setup({
            -- Pas d'espace à l'intérieur avec les caractères ouvrants : 1+1 -> (1+1)
            surrounds = {
                ["("] = { add = { "(", ")" } },
                ["["] = { add = { "[", "]" } },
                ["{"] = { add = { "{", "}" } },
                ["<"] = { add = { "<", ">" } },
            },
        })
    end
}
