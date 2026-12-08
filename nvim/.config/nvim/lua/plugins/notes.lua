-- notes.nvim — lightweight replacement for obsidian.nvim
-- Drop into your lazy.nvim plugins/ directory or require from init.lua

local M = {}

local vault = vim.fn.expand(os.getenv("NOTES") or "")
local todo = vim.fn.expand(os.getenv("TODO") or "")

local templates_dir = "_meta/templates"

-- Template → default destination mapping
local template_destinations = {
    ["daily-note"]     = "journal/daily/{year}/{month}/",
    ["weekly-review"]  = "journal/weekly/{year}/",
    ["monthly-review"] = "journal/monthly/{year}/",
    ["people"]         = "entities/people/",
    ["organization"]   = "entities/organizations/",
    ["place"]          = "entities/places/",
    ["input"]          = "reference/inputs/",
}

-- Templates that should prompt for a subfolder
local prompt_subfolder = {
    ["people"] = true,
    ["organization"] = true,
    ["input"] = true,
}

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------

local function ensure_vault()
    if vault == "" or vim.fn.isdirectory(vault) == 0 then
        vim.notify("notes: $NOTES is not set or does not exist", vim.log.levels.ERROR)
        return false
    end
    return true
end

local function read_template(name)
    local path = vault .. templates_dir .. "/" .. name .. ".md"
    local f = io.open(path, "r")
    if not f then return nil end
    local content = f:read("*a")
    f:close()
    return content
end

local function fill_template(content, date)
    date = date or os.time()
    local replacements = {
        ["{date}"]      = os.date("%Y-%m-%d", date),
        ["{time}"]      = os.date("%H:%M", date),
        ["{year}"]      = os.date("%Y", date),
        ["{month}"]     = os.date("%m", date),
        ["{week}"]      = os.date("W%V", date),
        ["{month_name}"]= os.date("%B", date),
        ["{day_name}"]  = os.date("%A", date),
    }
    for token, value in pairs(replacements) do
        content = content:gsub(token, value)
    end
    return content
end

local function open_or_create(filepath, template_name, date)
    local dir = vim.fs.dirname(filepath)
    vim.fn.mkdir(dir, "p")

    local is_new = vim.fn.filereadable(filepath) == 0
    vim.cmd("edit " .. vim.fn.fnameescape(filepath))

    -- iCloud File Provider (vault lives in iCloud-synced ~/Documents)
    -- intermittently denies open() with E484 "Permission Denied" while
    -- stat calls still succeed: the buffer comes up empty and 'readonly'.
    -- A forced :edit! retry recovers once the provider settles — retry
    -- automatically before giving up.
    if vim.bo.readonly and vim.api.nvim_buf_line_count(0) <= 1 then
        for _ = 1, 3 do
            vim.cmd("edit! " .. vim.fn.fnameescape(filepath))
            if not vim.bo.readonly then break end
        end
        if vim.bo.readonly then
            vim.notify(
                "notes: " .. filepath .. " could not be read (permission denied). " ..
                "File NOT modified — retry with :edit!, or grant your terminal " ..
                "Documents/Full Disk access in System Settings.",
                vim.log.levels.ERROR
            )
        end
    end

    -- Only fill the template into a genuinely empty file. getfsize()
    -- returns -1 for non-existent files; <1 also covers a real 0-byte file.
    if template_name and not vim.bo.readonly and vim.fn.getfsize(filepath) < 1 then
        local tmpl = read_template(template_name)
        if tmpl then
            local lines = vim.split(fill_template(tmpl, date), "\n", { plain = true })
            vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
        end
    end
end

local function month_slug(date)
    return os.date("%m", date) .. "-" .. os.date("%b", date):lower()
end

-------------------------------------------------------------------------------
-- Wiki-link follow (gd)
-------------------------------------------------------------------------------

local function follow_link()
    if not ensure_vault() then return end

    local line = vim.api.nvim_get_current_line()
    local col = vim.api.nvim_win_get_cursor(0)[2] + 1 -- 1-indexed

    -- Find [[...]] surrounding cursor
    local link
    local s = 1
    while true do
        local open_start, open_end = line:find("%[%[", s)
        if not open_start then break end
        local close_start, close_end = line:find("%]%]", open_end + 1)
        if not close_start then break end

        if col >= open_start and col <= close_end then
            link = line:sub(open_end + 1, close_start - 1)
            break
        end
        s = close_end + 1
    end

    if not link then
        -- No wiki-link: maybe a BulletMark project marker (+Name) under the
        -- cursor — route to its project note in $TODO/projects/
        local marker = nil
        local from = 0
        while true do
            local m_s, m_e, name = line:find("%+([A-Za-z][A-Za-z0-9%-]*)", from + 1)
            if not m_s then break end
            -- marker boundary: '+' must not sit inside a word
            local prev = m_s > 1 and line:sub(m_s - 1, m_s - 1) or ""
            if col >= m_s and col <= m_e and (prev == "" or prev:match("%s")) then
                marker = name
                break
            end
            from = m_e
        end

        if marker then
            if todo == "" then
                vim.notify("notes: $TODO is not set", vim.log.levels.ERROR)
                return
            end
            local kebab = marker:lower()
            local filepath = todo .. "projects/project-" .. kebab .. ".md"
            if vim.fn.filereadable(filepath) == 1 then
                vim.cmd("edit " .. vim.fn.fnameescape(filepath))
            else
                local answer = vim.fn.input(string.format(
                    "'+%s' has no project note. Create projects/project-%s.md? (y/n) ",
                    marker, kebab))
                if answer == "y" then
                    vim.fn.mkdir(vim.fs.dirname(filepath), "p")
                    vim.cmd("edit " .. vim.fn.fnameescape(filepath))
                end
            end
            return
        end

        vim.notify("notes: no [[wiki-link]] under cursor", vim.log.levels.WARN)
        return
    end

    -- Strip heading/alias: [[file#heading|alias]] → file
    link = link:gsub("#.*$", ""):gsub("|.*$", "")

    -- Search vault for a matching .md file
    local target = link .. ".md"
    local found = vim.fn.globpath(vault, "**/" .. target, false, true)

    if #found > 0 then
        vim.cmd("edit " .. vim.fn.fnameescape(found[1]))
    else
        -- Offer to create in _inbox/
        local answer = vim.fn.input(string.format("'%s' not found. Create in _inbox/? (y/n) ", link))
        if answer == "y" then
            local path = vault .. "_inbox/" .. target
            vim.fn.mkdir(vim.fs.dirname(path), "p")
            vim.cmd("edit " .. vim.fn.fnameescape(path))
        end
    end
end

-------------------------------------------------------------------------------
-- Wiki-link completion now lives in lua/notes/wiki_links.lua
-- (a native blink.cmp source, wired in lua/plugins/blink.lua)
-------------------------------------------------------------------------------

-------------------------------------------------------------------------------
-- Periodic notes
-------------------------------------------------------------------------------

local function open_daily(offset)
    if not ensure_vault() then return end
    local date = os.time() + (offset or 0) * 86400
    local path = string.format(
        "%sjournal/daily/%s/%s/%s.md",
        vault,
        os.date("%Y", date),
        month_slug(date),
        os.date("%Y-%m-%d", date)
    )
    open_or_create(path, "daily-note", date)
end

local function open_weekly()
    if not ensure_vault() then return end
    local date = os.time()
    local path = string.format(
        "%sjournal/weekly/%s/%s-w%s.md",
        vault,
        os.date("%Y", date),
        os.date("%Y", date),
        os.date("%V", date)
    )
    open_or_create(path, "weekly-review", date)
end

local function open_monthly()
    if not ensure_vault() then return end
    local date = os.time()
    local path = string.format(
        "%sjournal/monthly/%s/%s-%s.md",
        vault,
        os.date("%Y", date),
        os.date("%Y", date),
        os.date("%m", date)
    )
    open_or_create(path, "monthly-review", date)
end

-------------------------------------------------------------------------------
-- Template-based note creation via Telescope
-------------------------------------------------------------------------------

local function new_note()
    if not ensure_vault() then return end

    local tmpl_path = vault .. templates_dir
    if vim.fn.isdirectory(tmpl_path) == 0 then
        vim.notify("notes: templates directory not found: " .. tmpl_path, vim.log.levels.ERROR)
        return
    end

    local ok, pickers = pcall(require, "telescope.pickers")
    if not ok then
        vim.notify("notes: telescope.nvim is required for :NewNote", vim.log.levels.ERROR)
        return
    end
    local finders = require("telescope.finders")
    local conf = require("telescope.config").values
    local actions = require("telescope.actions")
    local action_state = require("telescope.actions.state")

    -- Collect template files
    local templates = {}
    local handle = vim.loop.fs_scandir(tmpl_path)
    if handle then
        while true do
            local name, typ = vim.loop.fs_scandir_next(handle)
            if not name then break end
            if typ == "file" and name:match("%.md$") then
                table.insert(templates, (name:gsub("%.md$", "")))
            end
        end
    end
    table.sort(templates)

    pickers.new({}, {
        prompt_title = "New Note — pick template",
        finder = finders.new_table({ results = templates }),
        sorter = conf.generic_sorter({}),
        attach_mappings = function(prompt_bufnr)
            actions.select_default:replace(function()
                local selection = action_state.get_selected_entry()
                actions.close(prompt_bufnr)
                if not selection then return end

                local tmpl_name = selection[1]
                local dest = template_destinations[tmpl_name]
                local date = os.time()

                -- Resolve destination folder
                if dest then
                    dest = dest:gsub("{year}", os.date("%Y", date))
                               :gsub("{month}", month_slug(date))
                else
                    dest = "_inbox/"
                end

                -- Prompt for subfolder if needed
                if prompt_subfolder[tmpl_name] then
                    local sub = vim.fn.input("Subfolder (blank for none): ")
                    if sub and sub ~= "" then
                        dest = dest .. sub .. "/"
                    end
                end

                -- Prompt for filename
                local name = vim.fn.input("Filename (kebab-case, no extension): ")
                if not name or name == "" then
                    vim.notify("notes: cancelled", vim.log.levels.INFO)
                    return
                end

                local filepath = vault .. dest .. name .. ".md"
                open_or_create(filepath, tmpl_name, date)
            end)
            return true
        end,
    }):find()
end

-------------------------------------------------------------------------------
-- Quick navigation
-------------------------------------------------------------------------------

local function open_todo_file(name)
    if todo == "" then
        vim.notify("notes: $TODO is not set", vim.log.levels.ERROR)
        return
    end
    local path = todo .. name .. ".md"
    vim.cmd("edit " .. vim.fn.fnameescape(path))
end

local function new_project()
    if not ensure_vault() then return end
    if todo == "" then
        vim.notify("notes: $TODO is not set", vim.log.levels.ERROR)
        return
    end

    local name = vim.fn.input("Project name: ")
    if not name or name == "" then
        vim.notify("notes: cancelled", vim.log.levels.INFO)
        return
    end

    local slug = name:lower():gsub("%s+", "-"):gsub("[^a-z0-9%-]", "")
    local filepath = todo .. "projects/project-" .. slug .. ".md"

    if vim.fn.filereadable(filepath) == 1 then
        vim.notify("notes: project already exists, opening", vim.log.levels.WARN)
        vim.cmd("edit " .. vim.fn.fnameescape(filepath))
        return
    end

    local tmpl = read_template("project")
    if not tmpl then
        vim.notify("notes: project template not found", vim.log.levels.ERROR)
        return
    end

    local content = fill_template(tmpl):gsub("{Project Name}", name)
    vim.fn.mkdir(vim.fs.dirname(filepath), "p")
    vim.cmd("edit " .. vim.fn.fnameescape(filepath))
    vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.split(content, "\n", { plain = true }))
end

-------------------------------------------------------------------------------
-- Setup
-------------------------------------------------------------------------------

function M.setup()
    -- Dependency: telescope (for :NewNote); completion is blink.cmp (wiki_links source)
    if not pcall(require, "telescope.pickers") then
        vim.notify("notes: optional dependency telescope.nvim not found, :NewNote disabled", vim.log.levels.WARN)
    end

    -- Commands
    vim.api.nvim_create_user_command("Today",     function() open_daily(0) end,  {})
    vim.api.nvim_create_user_command("Yesterday",  function() open_daily(-1) end, {})
    vim.api.nvim_create_user_command("Tomorrow",  function() open_daily(1) end, {})
    vim.api.nvim_create_user_command("Weekly",     open_weekly,  {})
    vim.api.nvim_create_user_command("Monthly",    open_monthly, {})
    vim.api.nvim_create_user_command("NewNote",    new_note,     {})

    vim.api.nvim_create_user_command("Inbox",      function() open_todo_file("inbox") end,   {})
    vim.api.nvim_create_user_command("Waiting",    function() open_todo_file("waiting") end, {})
    vim.api.nvim_create_user_command("NewProject", new_project, {})

    -- Keymaps (leader-o namespace, matching your old setup)
    vim.keymap.set("n", "<leader>ot", function() open_daily(0) end,  { desc = "Today's note" })
    vim.keymap.set("n", "<leader>oy", function() open_daily(-1) end, { desc = "Yesterday's note" })
    vim.keymap.set("n", "<leader>ow", open_weekly,  { desc = "Weekly note" })
    vim.keymap.set("n", "<leader>om", open_monthly, { desc = "Monthly note" })
    vim.keymap.set("n", "<leader>on", new_note,     { desc = "New note from template" })

    vim.keymap.set("n", "<leader>oi", function() open_todo_file("inbox") end,   { desc = "Inbox" })
    vim.keymap.set("n", "<leader>oa", function() open_todo_file("waiting") end, { desc = "Waiting" })
    vim.keymap.set("n", "<leader>op", new_project, { desc = "New project" })

    -- Disable swap/backup inside the vault
    if vault ~= "" and vim.fn.isdirectory(vault) == 1 then
        vim.api.nvim_create_autocmd("BufEnter", {
            pattern = vault .. "*",
            callback = function()
                vim.opt_local.swapfile = false
                vim.opt_local.backup = false
                vim.opt_local.writebackup = false

                -- Buffer-local gd to follow wiki-links
                vim.keymap.set("n", "gd", follow_link, {
                    buffer = true,
                    desc = "Follow [[wiki-link]]",
                })
            end,
        })
    end

end

-------------------------------------------------------------------------------
-- Bootstrap: run setup on VeryLazy, return empty spec for lazy.nvim
--
-- Dependencies (declare these in your plugin specs):
--   nvim-telescope/telescope.nvim  — :NewNote template picker
--   saghen/blink.cmp               — [[wiki-link]] completion (notes.wiki_links)
-------------------------------------------------------------------------------

vim.api.nvim_create_autocmd("User", {
    pattern = "VeryLazy",
    once = true,
    callback = M.setup,
})

return {}
