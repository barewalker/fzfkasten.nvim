-- The task list buffer: what it draws, and that its keys reach the notes.
--
-- The point of this buffer is that the actions are plain unmodified letters and
-- everything else is Vim's, so the cases below press the letters rather than
-- calling the functions -- a mapping that silently failed to attach would
-- otherwise pass.

local config = require("fzfkasten.config")
local tasklist = require("fzfkasten.tasklist")
local tasks = require("fzfkasten.tasks")

local home

local function setup(opts)
    home = vim.fn.tempname()
    vim.fn.mkdir(home, "p")
    config.setup(vim.tbl_deep_extend("force", {
        home = home,
        tasks = { require_tag = "todo" },
    }, opts or {}))
    tasklist._test.reset()
end

local function note(name, lines)
    vim.fn.writefile(lines, home .. "/" .. name)
end

local function read(name)
    return vim.fn.readfile(home .. "/" .. name)
end

local function lines()
    return vim.api.nvim_buf_get_lines(0, 0, -1, false)
end

local function press(key)
    vim.api.nvim_feedkeys(vim.keycode(key), "x", false)
end

-- Put the cursor on the row whose text contains `needle`.
--
-- `nvim_win_set_cursor` schedules CursorMoved rather than firing it, and a
-- headless run never reaches the loop iteration that would, so the preview
-- would never update here. Firing it explicitly still goes through the autocmd
-- the list registers, so what is under test is the real callback.
local function goto_row(needle)
    for i, line in ipairs(lines()) do
        if line:find(needle, 1, true) then
            vim.api.nvim_win_set_cursor(0, { i, 0 })
            local bufnr = tasklist._test.bufnr()
            if bufnr then
                vim.api.nvim_exec_autocmds("CursorMoved", { buffer = bufnr })
            end
            return i
        end
    end
    error("no row matching " .. needle)
end

-- Plenary's busted only takes `after_each` inside a `describe` (it appends to
-- `current_after_each[#current_description]`, which is nil at the top level),
-- so each block registers this itself.
local function cleanup()
    tasklist._test.reset()
    if home then vim.fn.delete(home, "rf") end
end

describe("tasklist: drawing", function()
    after_each(cleanup)

    it("heads the list with what it is showing and how many", function()
        setup()
        note("n.md", { "- [ ] alpha #todo", "- [ ] beta #todo" })
        tasklist.open()
        assert.are.equal("Tasks — 2   ·   priority", lines()[1])
        assert.are.equal("", lines()[2])
    end)

    -- Listed, so a bufferline shows it as a tab and you switch back to it like
    -- any open file. Having to reopen a view you keep glancing at is the
    -- friction this removes.
    it("sits in the buffer list, so a bufferline shows it", function()
        setup()
        note("n.md", { "- [ ] alpha #todo" })
        tasklist.open()
        assert.is_true(vim.bo.buflisted)
        local listed = vim.tbl_map(function(b) return b.bufnr end,
            vim.fn.getbufinfo({ buflisted = 1 }))
        assert.is_true(vim.tbl_contains(listed, tasklist._test.bufnr()))
    end)

    it("stays out of the buffer list when listed = false", function()
        setup({ tasks = { list = { listed = false } } })
        note("n.md", { "- [ ] alpha #todo" })
        tasklist.open()
        assert.is_false(vim.bo.buflisted)
    end)

    it("is a scratch buffer you cannot type into", function()
        setup()
        note("n.md", { "- [ ] alpha #todo" })
        tasklist.open()
        assert.are.equal("nofile", vim.bo.buftype)
        assert.is_false(vim.bo.modifiable)
        assert.are.equal("fzfkasten-tasks", vim.bo.filetype)
    end)

    it("draws subtasks under their parent, with its progress", function()
        setup({ tasks = { list = { fold = false } } })
        note("n.md", {
            "- [ ] parent #todo",
            "  - [x] step one",
            "  - [ ] step two",
        })
        tasklist.open()
        assert.are.equal("▾ parent  [1/2]", lines()[3])
        assert.are.equal("  ↳ step two", lines()[4])
    end)

    -- The columns are what make the list scannable: the text starts at the
    -- same place whether or not a row has a priority or a date.
    it("puts priority and due in columns, so the text lines up", function()
        setup()
        note("n.md", {
            "- [ ] (A) dated #todo due:2099-09-16",
            "- [ ] (B) undated #todo",
            "- [ ] bare #todo",
        })
        tasklist.open()
        assert.are.equal("A  2099-09-16    dated", lines()[3])
        assert.are.equal("B                undated", lines()[4])
        assert.are.equal("                 bare", lines()[5])
    end)

    it("draws no column that no row would use", function()
        setup()
        note("n.md", { "- [ ] alpha #todo", "- [ ] beta #todo" })
        tasklist.open()
        assert.are.equal("  alpha", lines()[3])
    end)

    it("names today and tomorrow, and drops this year from the rest", function()
        setup()
        local utils = require("fzfkasten.utils")
        local function day(offset) return os.date("%Y-%m-%d", utils.days_from(nil, offset)) end
        note("n.md", {
            "- [ ] one #todo due:" .. day(0),
            "- [ ] two #todo due:" .. day(1),
            "- [ ] three #todo due:" .. day(3),
        })
        tasklist.open()
        assert.is_truthy(lines()[3]:find("^today "))
        assert.is_truthy(lines()[4]:find("^tomorrow "))
        local at = utils.days_from(nil, 3)
        -- Three days on can be next year, where the full date is kept.
        local expected = os.date("%Y", at) == os.date("%Y")
            and os.date("%m/%d %a", at) or os.date("%Y-%m-%d", at)
        assert.are.equal(1, (lines()[5]:find(expected, 1, true)))
    end)

    it("says so rather than drawing an empty list", function()
        setup()
        note("n.md", { "- [x] all done #todo" })
        tasklist.open()
        assert.are.equal("  No open tasks.", lines()[3])
    end)

    -- Every action reads the task off the cursor's row, so a heading or a blank
    -- line has to map to nothing at all.
    it("maps only task rows, not the heading or the blank", function()
        setup()
        note("n.md", { "- [ ] alpha #todo" })
        tasklist.open()
        local rows = tasklist._test.rows()
        assert.is_nil(rows[1])
        assert.is_nil(rows[2])
        assert.are.equal("alpha #todo", rows[3].text)
    end)
end)

describe("tasklist: folding", function()
    after_each(cleanup)

    before_each(function()
        setup()
        note("n.md", {
            "- [ ] parent #todo",
            "  - [ ] step one",
            "  - [ ] step two",
            "- [ ] other #todo",
        })
        tasklist.open()
    end)

    it("keeps steps folded under their parent to begin with", function()
        assert.are.equal("▸ parent  [0/2]", lines()[3])
        assert.are.equal("  other", lines()[4])
        assert.are.equal("Tasks — 4   ·   priority", lines()[1])
    end)

    it("<Tab> shows a task's steps and hides them again", function()
        goto_row("parent")
        press("<Tab>")
        assert.are.equal("▾ parent  [0/2]", lines()[3])
        assert.are.equal("  ↳ step one", lines()[4])
        assert.are.equal(3, vim.api.nvim_win_get_cursor(0)[1])
        press("<Tab>")
        assert.are.equal("  other", lines()[4])
    end)

    it("<Tab> on a step folds its parent and lands on it", function()
        goto_row("parent")
        press("<Tab>")
        goto_row("step two")
        press("<Tab>")
        assert.are.equal("▸ parent  [0/2]", lines()[3])
        assert.are.equal(3, vim.api.nvim_win_get_cursor(0)[1])
    end)

    it("<S-Tab> shows every task's steps, then none", function()
        press("<S-Tab>")
        assert.are.equal(4, vim.tbl_count(tasklist._test.rows()))
        press("<S-Tab>")
        assert.are.equal(2, vim.tbl_count(tasklist._test.rows()))
    end)

    it("stays as it was through an action's redraw", function()
        goto_row("parent")
        press("<Tab>")
        goto_row("step one")
        press("x")
        assert.are.equal("▾ parent  [1/2]", lines()[3])
        assert.are.equal("  ↳ step two", lines()[4])
    end)

    it("draws no fold mark on a task whose steps are all settled", function()
        note("n.md", { "- [ ] parent #todo", "  - [x] step one" })
        press("r")
        assert.are.equal("  parent  [1/1]", lines()[3])
    end)
end)

describe("tasklist: keys reach the notes", function()
    after_each(cleanup)

    before_each(function()
        setup()
        note("n.md", { "- [ ] alpha #todo", "- [ ] beta #todo" })
        tasklist.open()
    end)

    it("x ticks the task off in its note", function()
        goto_row("alpha")
        press("x")
        assert.is_truthy(read("n.md")[1]:match("^%- %[x%] alpha #todo done:"))
    end)

    it("u puts back what x wrote", function()
        goto_row("alpha")
        press("x")
        press("u")
        assert.are.equal("- [ ] alpha #todo", read("n.md")[1])
    end)

    it("X drops the task but keeps the line", function()
        goto_row("beta")
        press("X")
        -- The tag is part of the task's text, so it goes inside the strike.
        assert.is_truthy(read("n.md")[2]:match("^%- %[%-%] ~~beta #todo~~ cancelled:"))
    end)

    it("s asks for a due date and writes it on the task", function()
        local asked = vim.ui.input
        vim.ui.input = function(_, on_confirm) on_confirm("2026-12-24") end
        goto_row("beta")
        press("s")
        vim.wait(1000, function() return read("n.md")[2]:find("2026-12-24", 1, true) ~= nil end)
        vim.ui.input = asked
        assert.is_truthy(read("n.md")[2]:find("2026-12-24", 1, true))
        assert.are.equal("- [ ] alpha #todo", read("n.md")[1])
    end)

    it("s leaves the task alone when the question is dismissed", function()
        local asked = vim.ui.input
        vim.ui.input = function(_, on_confirm) on_confirm(nil) end
        goto_row("beta")
        press("s")
        vim.wait(100)
        vim.ui.input = asked
        assert.are.equal("- [ ] beta #todo", read("n.md")[2])
    end)

    it("the list redraws itself after an action", function()
        goto_row("alpha")
        press("x")
        assert.are.equal("Tasks — 1   ·   priority", lines()[1])
    end)

    -- Complete one and the next moves up under the cursor, so a run of them is
    -- one keypress each. This is the picker's reload behaviour, kept.
    it("keeps the cursor on its row so the next task moves under it", function()
        local row = goto_row("alpha")
        press("x")
        assert.are.equal(row, vim.api.nvim_win_get_cursor(0)[1])
        assert.is_truthy(lines()[row]:find("beta", 1, true))
    end)

    it("does nothing on the heading row", function()
        vim.api.nvim_win_set_cursor(0, { 1, 0 })
        press("x")
        assert.are.equal("- [ ] alpha #todo", read("n.md")[1])
    end)
end)

-- The list is a view of the notes, and the notes are written from more places
-- than the list: `:FzfKastenTaskAdd` in the note you are writing, the picker,
-- the toggle key on a checkbox. A view that only redraws when you act on it
-- from inside is stale the moment you do any of those -- you capture a task and
-- the list open beside you still says it isn't there.
describe("tasklist: writes from elsewhere", function()
    after_each(cleanup)

    local note_win

    local function list_lines()
        return vim.api.nvim_buf_get_lines(tasklist._test.bufnr(), 0, -1, false)
    end

    local function row_matching(needle)
        for _, line in ipairs(list_lines()) do
            if line:find(needle, 1, true) then return line end
        end
        return nil
    end

    before_each(function()
        setup({
            tasks = { capture_note = "tasks/active.md", list = { open = "split" } },
        })
        note("n.md", { "- [ ] alpha #todo" })
        note_win = vim.api.nvim_get_current_win()
        tasklist.open()
        -- Back to the window the list was opened from: every case below writes
        -- from there, which is where a capture actually comes from.
        vim.api.nvim_set_current_win(note_win)
    end)

    it("shows a task captured from another window", function()
        assert.is_true(tasks.add("captured elsewhere"))
        assert.are.equal("Tasks — 2   ·   priority", list_lines()[1])
        assert.is_truthy(row_matching("captured elsewhere"))
    end)

    it("drops a task ticked off from another window", function()
        assert.is_true(tasks.toggle_at(home .. "/n.md", 1))
        assert.are.equal("Tasks — 0   ·   priority", list_lines()[1])
        assert.are.equal("  No open tasks.", list_lines()[3])
    end)

    -- Drawing the list must not take you out of the note you were writing in.
    it("leaves you in the window the write came from", function()
        local cursor = vim.api.nvim_win_get_cursor(note_win)
        assert.is_true(tasks.add("captured elsewhere"))
        assert.are.equal(note_win, vim.api.nvim_get_current_win())
        assert.are.same(cursor, vim.api.nvim_win_get_cursor(note_win))
    end)

    -- Off screen there is nothing to draw and nothing to break; the list
    -- re-scans when it comes back.
    it("keeps out of the way while the list is hidden", function()
        for _, win in ipairs(vim.fn.win_findbuf(tasklist._test.bufnr())) do
            pcall(vim.api.nvim_win_close, win, true)
        end
        assert.is_true(tasks.add("captured while hidden"))
        tasklist.open()
        assert.are.equal("Tasks — 2   ·   priority", lines()[1])
    end)
end)

describe("tasklist: changing the view", function()
    after_each(cleanup)

    before_each(function()
        setup()
        note("n.md", { "- [ ] (C) late #todo due:2026-08-01", "- [ ] (A) urgent #todo" })
        tasklist.open()
    end)

    it("o cycles the ordering", function()
        assert.is_truthy(lines()[1]:find("priority", 1, true))
        press("o")
        assert.is_truthy(lines()[1]:find("due", 1, true))
        press("o")
        assert.is_truthy(lines()[1]:find("added", 1, true))
    end)

    it("O reverses it, and the heading says so", function()
        press("O")
        assert.is_truthy(lines()[1]:find("reversed", 1, true))
        assert.is_truthy(lines()[3]:find("late", 1, true))
    end)

    it("i switches to the inbox and back", function()
        note("n.md", { "- [ ] (A) urgent #todo", "- [ ] untagged" })
        press("r")
        press("i")
        assert.is_truthy(lines()[1]:find("Inbox", 1, true))
        assert.is_truthy(lines()[3]:find("untagged", 1, true))
        press("i")
        assert.is_truthy(lines()[1]:find("Tasks", 1, true))
    end)

    it("r re-scans, picking up a note edited behind its back", function()
        note("n.md", { "- [ ] (A) urgent #todo", "- [ ] (B) new one #todo" })
        press("r")
        assert.are.equal("Tasks — 2   ·   priority", lines()[1])
    end)
end)

describe("tasklist: filtering and grouping", function()
    after_each(cleanup)

    local function day(offset)
        return os.date("%Y-%m-%d", require("fzfkasten.utils").days_from(nil, offset))
    end

    before_each(function()
        setup()
        note("a.md", {
            "- [ ] (A) late #todo #budget due:" .. day(-2),
            "- [ ] (B) later #todo due:" .. day(30),
            "- [x] finished #todo",
        })
        note("b.md", { "- [ ] (C) other #todo" })
        tasklist.open()
    end)

    it("D cycles the due filter, and the heading says which", function()
        press("D")
        assert.are.equal("Tasks — 1   ·   priority   ·   overdue", lines()[1])
        assert.is_truthy(lines()[3]:find("late", 1, true))
        press("D") press("D") press("D")
        assert.is_truthy(lines()[1]:find("no due date", 1, true))
        press("D")
        assert.are.equal("Tasks — 3   ·   priority", lines()[1])
    end)

    it("says so when a filter leaves nothing", function()
        note("b.md", { "- [ ] (C) other #todo due:" .. day(30) })
        press("r")
        press("D") press("D") press("D") press("D")
        assert.are.equal("  Nothing in this view.", lines()[3])
    end)

    it("z shows the closed tasks too, then only them, marked", function()
        press("z")
        assert.is_truthy(lines()[1]:find("closed too", 1, true))
        assert.are.equal(4, vim.tbl_count(tasklist._test.rows()))
        press("z")
        assert.are.equal("  ✓ finished", lines()[3])
        press("z")
        assert.are.equal(3, vim.tbl_count(tasklist._test.rows()))
    end)

    it("x on a closed row reopens it", function()
        press("z") press("z")
        goto_row("finished")
        press("x")
        assert.are.equal("- [ ] finished #todo", read("a.md")[3])
    end)

    it("= groups by note under headings that are not rows", function()
        press("=")
        assert.are.equal("a.md  (2)", lines()[3])
        assert.is_nil(tasklist._test.rows()[3])
        assert.is_truthy(lines()[4]:find("late", 1, true))
        assert.are.equal("", lines()[6])
        assert.are.equal("b.md  (1)", lines()[7])
        assert.is_truthy(lines()[1]:find("by note", 1, true))
    end)

    it("= again groups by tag, then by due, then not at all", function()
        press("=") press("=")
        assert.are.equal("#budget  (1)", lines()[3])
        press("=")
        assert.are.equal("Overdue  (1)", lines()[3])
        press("=")
        assert.are.equal("Tasks — 3   ·   priority", lines()[1])
    end)

    it("colours an overdue date apart from one still to come", function()
        local ns = vim.api.nvim_get_namespaces()["fzfkasten-tasklist"]
        local groups = {}
        for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })) do
            local d = m[4]
            if d.hl_group then groups[d.hl_group] = true end
        end
        assert.is_true(groups.FzfkastenOverdue)
        assert.is_true(groups.FzfkastenDueLater)
    end)
end)

describe("tasklist: colouring", function()
    after_each(cleanup)

    -- What is highlighted as what on a row, as { text = group } pairs.
    local function marks_on(lineno)
        local ns = vim.api.nvim_get_namespaces()["fzfkasten-tasklist"]
        local bufnr = vim.api.nvim_get_current_buf()
        local line = vim.api.nvim_buf_get_lines(bufnr, lineno - 1, lineno, false)[1]
        local out = {}
        for _, m in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, { lineno - 1, 0 }, { lineno - 1, -1 }, { details = true })) do
            local d = m[4]
            if d.hl_group and d.end_col then
                out[#out + 1] = { line:sub(m[3] + 1, d.end_col), d.hl_group }
            end
        end
        return out
    end

    it("colours every tag on a task, by the scanner's own tag pattern", function()
        setup({ tasks = { require_tag = "todo" } })
        note("n.md", { "- [ ] (A) file the report #todo #budget due:2099-09-16" })
        tasklist.open()
        local groups = {}
        for _, m in ipairs(marks_on(3)) do groups[m[1]] = m[2] end
        -- `require_tag` itself is not shown on a row (every task carries it),
        -- so the tags to colour are the others.
        assert.is_falsy(lines()[3]:find("#todo", 1, true))
        assert.are.equal("FzfkastenTag", groups["#budget"])
        assert.are.equal("FzfkastenPriorityA", groups["A"])
        assert.are.equal("FzfkastenDueLater", groups["2099-09-16"])
    end)

    it("colours several tags on one task, and none inside the context", function()
        setup({ tasks = { require_tag = "todo" } })
        note("n.md", { "- meeting #budget", "  - [ ] follow up #todo #vendor #urgent" })
        tasklist.open()
        local tags = {}
        for _, m in ipairs(marks_on(3)) do
            if m[2] == "FzfkastenTag" then tags[#tags + 1] = m[1] end
        end
        assert.are.same({ "#vendor", "#urgent" }, tags)
    end)

    -- Everything on one line of one of the list's namespaces, as the
    -- extmarks' detail tables.
    local function details(namespace, lineno)
        local ns = vim.api.nvim_get_namespaces()[namespace]
        local out = {}
        for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, ns, { lineno - 1, 0 }, { lineno - 1, -1 }, { details = true })) do
            out[#out + 1] = m[4]
        end
        return out
    end

    local function day(offset)
        return os.date("%Y-%m-%d", require("fzfkasten.utils").days_from(nil, offset))
    end

    it("tints a row that is overdue or due today, and no other", function()
        setup()
        note("n.md", {
            "- [ ] (A) first #todo",
            "- [ ] (B) late #todo due:" .. day(-2),
            "- [ ] (B) now #todo due:" .. day(0),
            "- [ ] (B) soon #todo due:" .. day(3),
        })
        tasklist.open()
        local function tint(needle)
            for i, line in ipairs(lines()) do
                if line:find(needle, 1, true) then
                    local d = details("fzfkasten-tasklist-tint", i)[1]
                    return d and d.line_hl_group
                end
            end
        end
        assert.are.equal("FzfkastenOverdueLine", tint("late"))
        assert.are.equal("FzfkastenTodayLine", tint("now"))
        assert.is_nil(tint("soon"))
        assert.is_nil(tint("first"))
    end)

    -- A line highlight hides CursorLine, so the row the cursor is on gives
    -- its tint up and gets it back when the cursor leaves.
    it("lifts the tint from the row the cursor is on", function()
        setup()
        note("n.md", { "- [ ] other #todo", "- [ ] late #todo due:" .. day(-2) })
        tasklist.open()
        local row = goto_row("late")
        assert.are.equal(0, #details("fzfkasten-tasklist-tint", row))
        goto_row("other")
        assert.are.equal("FzfkastenOverdueLine", details("fzfkasten-tasklist-tint", row)[1].line_hl_group)
    end)

    it("counts what is running out on the heading, without changing its text", function()
        setup()
        note("n.md", {
            "- [ ] late #todo due:" .. day(-2),
            "- [ ] later #todo due:" .. day(-1),
            "- [ ] now #todo due:" .. day(0),
            "- [ ] far #todo due:2099-01-01",
        })
        tasklist.open()
        assert.are.equal("Tasks — 4   ·   priority", lines()[1])
        local said = {}
        for _, d in ipairs(details("fzfkasten-tasklist", 1)) do
            for _, chunk in ipairs(d.virt_text or {}) do
                said[vim.trim(chunk[1])] = chunk[2]
            end
        end
        assert.are.equal("FzfkastenOverdueChip", said["overdue 2"])
        assert.are.equal("FzfkastenTodayChip", said["today 1"])
    end)

    it("says nothing on the heading when nothing is running out", function()
        setup()
        note("n.md", { "- [ ] far #todo due:2099-01-01" })
        tasklist.open()
        for _, d in ipairs(details("fzfkasten-tasklist", 1)) do
            assert.is_nil(d.virt_text)
        end
    end)

    it("draws a block of the priority's colour at the row's edge, off the text", function()
        setup()
        note("n.md", { "- [ ] (B) alpha #todo" })
        tasklist.open()
        assert.are.equal("B    alpha", lines()[3])
        local block
        for _, d in ipairs(details("fzfkasten-tasklist", 3)) do
            if d.virt_text_pos == "inline" then block = d.virt_text[1][2] end
        end
        assert.are.equal("FzfkastenPriorityBBar", block)
    end)

    it("links its groups to standard ones unless the user set them first", function()
        assert.are.equal("Special", vim.api.nvim_get_hl(0, { name = "FzfkastenTag" }).link)
        assert.are.equal("Comment", vim.api.nvim_get_hl(0, { name = "FzfkastenMeta" }).link)
    end)
end)

describe("tasklist: configuration", function()
    after_each(cleanup)

    it("leaves a key to Vim when it is set to false", function()
        setup({ tasks = { list = { keys = { done = false } } } })
        note("n.md", { "- [ ] alpha #todo" })
        tasklist.open()
        local mapped = {}
        for _, m in ipairs(vim.api.nvim_buf_get_keymap(0, "n")) do
            mapped[m.lhs] = true
        end
        assert.is_nil(mapped["x"])
        assert.is_true(mapped["c"])
    end)

    -- Two keys can both feel right; binding both beats making you pick.
    it("binds every key in a list to the same action", function()
        setup({ tasks = { list = { keys = { done = { "x", "<C-x>" } } } } })
        note("n.md", { "- [ ] alpha #todo", "- [ ] beta #todo" })
        tasklist.open()
        goto_row("alpha")
        press("x")
        assert.is_truthy(read("n.md")[1]:match("^%- %[x%]"))
        goto_row("beta")
        press("<C-x>")
        assert.is_truthy(read("n.md")[2]:match("^%- %[x%]"))
    end)

    -- which-key shows this string, so it has to answer "what does this key do",
    -- not repeat the field name it happens to be stored under.
    it("describes each key in words, not by its internal name", function()
        setup({ tasks = { require_tag = "todo" } })
        note("n.md", { "- [ ] alpha #todo" })
        tasklist.open()
        local desc = {}
        for _, m in ipairs(vim.api.nvim_buf_get_keymap(0, "n")) do
            desc[m.lhs] = m.desc
        end
        assert.are.equal("Close the task list", desc["q"])
        assert.are.equal("Tick this task off", desc["x"])
        assert.are.equal("Preview: half page down", desc["<C-D>"])
        -- Reads the configured tag, so it says what it will actually write.
        assert.are.equal("Make this mine (#todo)", desc["m"])
        for lhs, d in pairs(desc) do
            assert.is_truthy(d and d ~= "", lhs .. " has no description")
            assert.is_nil(d:find("_"), lhs .. " shows an internal name: " .. tostring(d))
        end
    end)

    -- `:FzfKastenTaskTag` mints an id under `block_id.on_tag`; the row's key
    -- is the same action and has to leave the same line behind.
    it("m mints an id along with the tag when block_id.on_tag is set", function()
        setup({ tasks = { require_tag = "todo" }, block_id = { on_tag = true } })
        note("n.md", { "- [ ] loose" })
        tasklist.open({ inbox = true })
        goto_row("loose")
        press("m")
        assert.is_truthy(read("n.md")[1]:match("^%- %[ %] loose #todo %^[a-z0-9]+$"))
    end)

    it("m adds only the tag when block_id.on_tag is off", function()
        setup({ tasks = { require_tag = "todo" } })
        note("n.md", { "- [ ] loose" })
        tasklist.open({ inbox = true })
        goto_row("loose")
        press("m")
        assert.are.equal("- [ ] loose #todo", read("n.md")[1])
    end)

    it("takes a different key for an action", function()
        setup({ tasks = { list = { keys = { done = "d" } } } })
        note("n.md", { "- [ ] alpha #todo" })
        tasklist.open()
        goto_row("alpha")
        press("d")
        assert.is_truthy(read("n.md")[1]:match("^%- %[x%]"))
    end)

    -- A split has to leave the window you were reading in, so <enter> has
    -- somewhere to put the note that isn't the list.
    -- Counted with the preview off, so the number is about `open` alone.
    it("open = vsplit leaves the window you came from", function()
        setup({ tasks = { list = { open = "vsplit", preview = { enabled = false } } } })
        note("n.md", { "- [ ] alpha #todo" })
        local before = #vim.api.nvim_tabpage_list_wins(0)
        tasklist.open()
        assert.are.equal(before + 1, #vim.api.nvim_tabpage_list_wins(0))
        vim.cmd("only")
    end)

    -- Reopening is how you come back to the list. Coming back to something you
    -- are already looking at must not split the screen onto the same buffer.
    it("focuses the list instead of opening a second window onto it", function()
        setup({ tasks = { list = { open = "vsplit", preview = { enabled = false } } } })
        note("n.md", { "- [ ] alpha #todo" })
        tasklist.open()
        local wins = #vim.api.nvim_tabpage_list_wins(0)
        vim.cmd("wincmd p")
        tasklist.open()
        assert.are.equal(wins, #vim.api.nvim_tabpage_list_wins(0))
        assert.are.equal(tasklist._test.bufnr(), vim.api.nvim_get_current_buf())
        vim.cmd("only")
    end)

    -- ...and pressing it from the list itself must not make the list its own
    -- origin, or the next <enter> would open the note over the list.
    it("keeps <enter> off the list when reopened from the list", function()
        setup({ tasks = { list = { open = "vsplit", preview = { enabled = false } } } })
        note("n.md", { "- [ ] alpha #todo" })
        tasklist.open()
        local list_win = vim.api.nvim_get_current_win()
        tasklist.open()
        goto_row("alpha")
        press("<CR>")
        assert.are.equal(home .. "/n.md", vim.api.nvim_buf_get_name(0))
        assert.are_not.equal(list_win, vim.api.nvim_get_current_win())
        assert.are.equal(tasklist._test.bufnr(), vim.api.nvim_win_get_buf(list_win))
        vim.cmd("only")
    end)

    it("open = full takes the current window", function()
        setup({ tasks = { list = { open = "full", preview = { enabled = false } } } })
        note("n.md", { "- [ ] alpha #todo" })
        local before = #vim.api.nvim_tabpage_list_wins(0)
        tasklist.open()
        assert.are.equal(before, #vim.api.nvim_tabpage_list_wins(0))
    end)
end)

describe("tasklist: preview", function()
    after_each(function()
        cleanup()
        vim.cmd("only")
    end)

    local function preview_lines()
        local p = tasklist._test.preview()
        return vim.api.nvim_buf_get_lines(p.buf, 0, -1, false)
    end

    before_each(function()
        setup({ tasks = { list = { open = "full" } } })
        note("n.md", {
            "# Heading",
            "",
            "- context above",
            "  - [ ] alpha #todo",
            "- [ ] beta #todo",
        })
        tasklist.open()
    end)

    it("opens a split under the list", function()
        local p = tasklist._test.preview()
        assert.is_true(vim.api.nvim_win_is_valid(p.win))
        assert.are_not.equal(p.win, vim.api.nvim_get_current_win())
    end)

    it("shows the note the task under the cursor came from", function()
        goto_row("alpha")
        assert.are.same({
            "# Heading", "", "- context above",
            "  - [ ] alpha #todo", "- [ ] beta #todo",
        }, preview_lines())
    end)

    it("puts the cursor on the task's own line", function()
        goto_row("alpha")
        local p = tasklist._test.preview()
        assert.are.equal(4, vim.api.nvim_win_get_cursor(p.win)[1])
        goto_row("beta")
        assert.are.equal(5, vim.api.nvim_win_get_cursor(p.win)[1])
    end)

    -- Editing a note without saving leaves the file behind; a preview reading
    -- disk would then describe the line you are about to act on wrongly.
    it("reads a loaded buffer rather than the stale file", function()
        -- Loaded and edited but never written -- exactly the state the file on
        -- disk is behind in. Loaded without displaying it, so the list keeps
        -- its window.
        local bufnr = vim.fn.bufadd(home .. "/n.md")
        vim.fn.bufload(bufnr)
        vim.api.nvim_buf_set_lines(bufnr, 4, 5, false, { "- [ ] beta edited #todo" })
        goto_row("beta")
        assert.are.equal("- [ ] beta edited #todo", preview_lines()[5])
        vim.cmd("bwipeout! " .. bufnr)
    end)

    it("P closes the preview and opens it again", function()
        press("P")
        assert.is_nil(tasklist._test.preview().win)
        press("P")
        assert.is_true(vim.api.nvim_win_is_valid(tasklist._test.preview().win))
    end)

    -- Both configured keys come back, and `q` deliberately does not: it closes
    -- the list, and one key meaning "leave this window" in one place and "close
    -- the whole thing" in another is a coin toss you make every time.
    it("p steps into the preview, and either back key returns", function()
        for _, key in ipairs({ "<Esc>", "<C-q>" }) do
            press("p")
            assert.are.equal(tasklist._test.preview().win, vim.api.nvim_get_current_win())
            press(key)
            assert.are.equal(tasklist._test.bufnr(), vim.api.nvim_get_current_buf(),
                key .. " did not come back to the list")
        end
    end)

    -- The scroll keys act on the preview without the list losing focus, which
    -- is the whole reason they exist rather than just stepping in with `p`.
    it("<c-e> scrolls the preview and leaves the cursor in the list", function()
        note("long.md", vim.fn["repeat"]({ "- [ ] filler" }, 200))
        goto_row("alpha")
        local p = tasklist._test.preview()
        local before = vim.api.nvim_win_call(p.win, function() return vim.fn.line("w0") end)
        press("<C-e>")
        local after = vim.api.nvim_win_call(p.win, function() return vim.fn.line("w0") end)
        assert.is_true(after > before)
        assert.are.equal(tasklist._test.bufnr(), vim.api.nvim_get_current_buf())
    end)

    -- All three of Vim's scroll pairs point at the preview, so the rule is one
    -- line rather than "some keys scroll the list, some the preview".
    it("every scroll pair moves the preview, not the list", function()
        note("long.md", vim.fn["repeat"]({ "- [ ] filler #todo" }, 400))
        press("r")
        -- A row from the long note: previewing a two-line one leaves nothing to
        -- scroll, and every assertion below would pass for the wrong reason.
        goto_row("filler")
        local p = tasklist._test.preview()
        local function top()
            return vim.api.nvim_win_call(p.win, function() return vim.fn.line("w0") end)
        end
        local list_top = vim.fn.line("w0")
        for _, key in ipairs({ "<C-d>", "<C-f>", "<C-e>" }) do
            local before = top()
            press(key)
            assert.is_true(top() > before, key .. " did not scroll the preview down")
        end
        for _, key in ipairs({ "<C-u>", "<C-b>", "<C-y>" }) do
            local before = top()
            press(key)
            assert.is_true(top() < before, key .. " did not scroll the preview up")
        end
        -- ...and the list stayed where it was throughout.
        assert.are.equal(list_top, vim.fn.line("w0"))
        assert.are.equal(tasklist._test.bufnr(), vim.api.nvim_get_current_buf())
    end)

    -- With no preview up, swallowing the key to report the obvious would take
    -- the scrolling away and give nothing back.
    it("falls through to Vim when there is no preview", function()
        note("long.md", vim.fn["repeat"]({ "- [ ] filler #todo" }, 400))
        press("r")
        press("P")
        assert.is_nil(tasklist._test.preview().win)
        local before = vim.fn.line("w0")
        press("<C-d>")
        assert.is_true(vim.fn.line("w0") > before)
    end)

    it("takes a different key for stepping back out", function()
        setup({ tasks = { list = { open = "full", keys = { preview_back = "<C-n>" } } } })
        note("n.md", { "- [ ] alpha #todo" })
        tasklist.open()
        press("p")
        assert.are.equal(tasklist._test.preview().win, vim.api.nvim_get_current_win())
        press("<C-n>")
        assert.are.equal(tasklist._test.bufnr(), vim.api.nvim_get_current_buf())
    end)

    it("closes with the list", function()
        press("q")
        assert.is_nil(tasklist._test.preview().win)
    end)

    -- The split belongs to the list, not to the window it sits under. Switch
    -- that window to anything else and a preview of a note nobody is pointing
    -- at any more would be left behind.
    local function preview_gone()
        return vim.wait(200, function() return tasklist._test.preview().win == nil end)
    end

    it("goes away when the window shows another buffer", function()
        vim.cmd("enew")
        assert.is_true(preview_gone())
    end)

    it("goes away when <enter> opens the note over the list", function()
        goto_row("alpha")
        press("<CR>")
        assert.are.equal(home .. "/n.md", vim.api.nvim_buf_get_name(0))
        assert.is_true(preview_gone())
    end)

    it("stays while you step into it", function()
        press("p")
        assert.is_false(preview_gone())
        assert.is_true(vim.api.nvim_win_is_valid(tasklist._test.preview().win))
    end)

    -- Switching back from the bufferline never goes through M.open, so the
    -- preview has to be restored by the buffer being shown again -- otherwise
    -- the ordinary way back gives you a list with no preview.
    it("comes back when the buffer is switched to, not just reopened", function()
        local list_buf = tasklist._test.bufnr()
        vim.cmd("enew")
        assert.is_true(preview_gone())
        vim.cmd("buffer " .. list_buf)
        vim.wait(200, function() return tasklist._test.preview().win ~= nil end)
        assert.is_true(vim.api.nvim_win_is_valid(tasklist._test.preview().win))
        assert.are.equal(list_buf, vim.api.nvim_get_current_buf())
    end)

    it("re-scans the notes when switched back to", function()
        local list_buf = tasklist._test.bufnr()
        vim.cmd("enew")
        note("n.md", { "- [ ] alpha #todo", "- [ ] beta #todo", "- [ ] gamma #todo" })
        vim.cmd("buffer " .. list_buf)
        assert.are.equal("Tasks — 3   ·   priority", lines()[1])
    end)

    it("comes back when the list is reopened", function()
        vim.cmd("enew")
        assert.is_true(preview_gone())
        tasklist.open()
        assert.is_true(vim.api.nvim_win_is_valid(tasklist._test.preview().win))
    end)
end)

-- `:FzfKastenTaskDue` is the one editor that is reached from the list without
-- being one of its keys: the date is an argument, so it is typed on the command
-- line wherever you happen to be. On a row that has to mean "the task this row
-- came from", not "this line of the buffer" -- the list is a view, and writing
-- into it would edit nothing.
describe("tasklist: due dates from a row", function()
    after_each(cleanup)

    local function task_due(date)
        require("fzfkasten").task_due(date)
    end

    before_each(function()
        setup()
        note("n.md", { "- [ ] alpha #todo", "- [ ] beta #todo due:2026-08-01" })
        tasklist.open()
    end)

    it("writes the due into the note the row came from", function()
        goto_row("alpha")
        task_due("2026-08-10")
        assert.are.equal("- [ ] alpha #todo due:2026-08-10", read("n.md")[1])
    end)

    it("replaces a due that is already there", function()
        goto_row("beta")
        task_due("2026-09-30")
        assert.are.equal("- [ ] beta #todo due:2026-09-30", read("n.md")[2])
    end)

    it("clears it with no argument", function()
        goto_row("beta")
        task_due("")
        assert.are.equal("- [ ] beta #todo", read("n.md")[2])
    end)

    it("resolves a relative date to a concrete day", function()
        goto_row("alpha")
        task_due("tomorrow")
        assert.are.equal("- [ ] alpha #todo due:" .. os.date("%Y-%m-%d", os.time() + 86400),
            read("n.md")[1])
    end)

    it("leaves the note alone when the date is nonsense", function()
        goto_row("alpha")
        task_due("someday")
        assert.are.equal("- [ ] alpha #todo", read("n.md")[1])
    end)

    it("redraws the list, so the row shows the new due", function()
        goto_row("alpha")
        task_due("2099-08-10")
        assert.is_truthy(lines()[goto_row("alpha")]:find("2099-08-10", 1, true))
    end)

    it("u puts it back, like the other actions", function()
        goto_row("alpha")
        task_due("2026-08-10")
        press("u")
        assert.are.equal("- [ ] alpha #todo", read("n.md")[1])
    end)

    it("does nothing on the heading row", function()
        vim.api.nvim_win_set_cursor(0, { 1, 0 })
        task_due("2026-08-10")
        assert.are.equal("- [ ] alpha #todo", read("n.md")[1])
        assert.are.equal("- [ ] beta #todo due:2026-08-01", read("n.md")[2])
    end)

    -- Reached from inside the preview, the row under the list's cursor is still
    -- what is meant: the preview is showing that task's note, and `p` is for
    -- reading it with Vim's keys rather than for leaving the list.
    it("edits the row's task from inside the preview", function()
        goto_row("alpha")
        press("p")
        task_due("2026-08-10")
        assert.are.equal("- [ ] alpha #todo due:2026-08-10", read("n.md")[1])
    end)

    -- And with the list shut, the same key goes back to editing the note you
    -- are writing in, undone by Vim's `u`.
    it("edits the buffer again once the list is closed", function()
        press("q")
        vim.cmd("edit " .. home .. "/n.md")
        vim.api.nvim_win_set_cursor(0, { 1, 0 })
        task_due("2026-08-10")
        assert.are.equal("- [ ] alpha #todo due:2026-08-10",
            vim.api.nvim_buf_get_lines(0, 0, 1, false)[1])
        assert.is_true(vim.bo.modified)
    end)
end)
