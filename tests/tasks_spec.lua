-- Characterisation tests for the fragile string surgery in tasks.lua.
--
-- Every case here is a behaviour that was verified by hand and has regressed at
-- least once: the strike wrapping inside the priority, a cancelled line being
-- bulleted a second time, a reopened task keeping its stamp. They exist so the
-- next change to this file fails loudly instead of quietly rewriting notes
-- wrong. Stamped output (done:/cancelled:) is asserted by pattern, since the
-- date is today's.

local config = require("fzfkasten.config")
local tasks = require("fzfkasten.tasks")
local t = tasks._test

-- Defaults are enough for most cases; require_tag is set where the inbox split
-- matters. Reset before each so one test's setup can't leak into the next.
local function setup(opts)
    config.setup(vim.tbl_deep_extend("force", { home = "/tmp/fzfkasten-test" }, opts or {}))
end

describe("split_checkbox", function()
    before_each(function() setup() end)

    it("splits an open checkbox into checkbox, mark and text", function()
        local cb = t.split_checkbox("- [ ] foo")
        assert.are.same({ before = "- [", mark = " ", after = "]", rest = " foo" }, cb)
    end)

    it("reads the mark of a done and a cancelled box", function()
        assert.are.equal("x", t.split_checkbox("- [x] foo").mark)
        assert.are.equal("-", t.split_checkbox("- [-] foo").mark)
    end)

    it("keeps the indent in `before`", function()
        assert.are.equal("  - [", t.split_checkbox("  - [ ] foo").before)
    end)

    it("accepts a `*` bullet", function()
        assert.is_not_nil(t.split_checkbox("* [ ] foo"))
    end)

    it("is nil on prose and on a bare bullet", function()
        assert.is_nil(t.split_checkbox("just prose"))
        assert.is_nil(t.split_checkbox("- a bullet, no box"))
    end)
end)

describe("toggle_line", function()
    before_each(function() setup() end)

    it("opens to done and stamps when", function()
        local out = t.toggle_line("- [ ] foo")
        assert.is_truthy(out:match("^%- %[x%] foo done:%d%d%d%d%-%d%d%-%d%d %d%d:%d%d$"))
    end)

    it("reopens to open and drops the stamp with no residue", function()
        assert.are.equal("- [ ] foo", t.toggle_line("- [x] foo done:2026-07-17 10:00"))
    end)

    it("refuses a cancelled task rather than silently reopening it", function()
        local out, why = t.toggle_line("- [-] foo")
        assert.is_nil(out)
        assert.are.equal("cancelled", why)
    end)

    it("is nil when there is no checkbox", function()
        assert.is_nil(t.toggle_line("no checkbox here"))
    end)

    it("does not accumulate stamps across a reopen then complete", function()
        local done = t.toggle_line("- [ ] foo")
        local reopened = t.toggle_line(done)
        assert.are.equal("- [ ] foo", reopened)
    end)
end)

describe("toggle_lines", function()
    before_each(function() setup() end)

    local function is_done(line)
        return line ~= nil and line:match("^%s*%- %[x%] .* done:%d%d%d%d%-%d%d%-%d%d %d%d:%d%d$") ~= nil
    end

    local function keys(out)
        local ks = vim.tbl_keys(out)
        table.sort(ks)
        return ks
    end

    it("completes the open steps under a task completed", function()
        local out = t.toggle_lines({
            "- [ ] parent",
            "  - [ ] one",
            "    - [ ] deeper",
            "  - a note, no box",
            "",
            "  - [ ] two",
            "- [ ] sibling",
        }, 1, 1)
        assert.are.same({ 1, 2, 3, 6 }, keys(out))
        for _, lineno in ipairs({ 1, 2, 3, 6 }) do
            assert.is_true(is_done(out[lineno]))
        end
    end)

    it("leaves a step that is already done or cancelled as it is", function()
        local out = t.toggle_lines({
            "- [ ] parent",
            "  - [x] one done:2026-07-17 10:00",
            "  - [-] ~~two~~",
            "  - [ ] three",
        }, 1, 1)
        assert.are.same({ 1, 4 }, keys(out))
    end)

    it("reopens a task without reopening its steps", function()
        local out = t.toggle_lines({
            "- [x] parent done:2026-07-17 10:00",
            "  - [x] one done:2026-07-17 09:00",
        }, 1, 1)
        assert.are.same({ [1] = "- [ ] parent" }, out)
    end)

    it("stops at the first line that is not nested, checkbox or not", function()
        local out = t.toggle_lines({
            "  - [ ] parent",
            "    - [ ] one",
            "Some prose.",
            "    - [ ] not a step of it",
        }, 1, 1)
        assert.are.same({ 1, 2 }, keys(out))
    end)

    it("is not cut short by a fence written flush left under a step", function()
        local out = t.toggle_lines({
            "- [ ] parent",
            "  - [ ] one",
            "```",
            "- [ ] an example, not a task",
            "```",
            "  - [ ] two",
        }, 1, 1)
        assert.are.same({ 1, 2, 6 }, keys(out))
    end)

    it("completes what is open in a range and leaves the done ones alone", function()
        local lines = {
            "- [ ] alpha",
            "- [x] beta done:2026-07-17 10:00",
            "prose",
            "- [-] ~~gamma~~",
            "- [ ] delta",
            "- [ ] outside",
        }
        local out = t.toggle_lines(lines, 1, 5)
        assert.are.same({ 1, 5 }, keys(out))
        assert.is_true(is_done(out[1]))
        assert.is_true(is_done(out[5]))
    end)

    it("reopens a range only when nothing in it is open", function()
        local out = t.toggle_lines({
            "- [x] alpha done:2026-07-17 10:00",
            "- [-] ~~gamma~~",
            "- [x] beta done:2026-07-17 10:00",
        }, 1, 3)
        assert.are.same({ [1] = "- [ ] alpha", [3] = "- [ ] beta" }, out)
    end)

    it("reaches steps below the end of the range", function()
        local out = t.toggle_lines({
            "- [ ] alpha",
            "- [ ] parent",
            "  - [ ] step",
        }, 1, 2)
        assert.are.same({ 1, 2, 3 }, keys(out))
    end)

    it("skips a fenced checkbox inside a range", function()
        local out = t.toggle_lines({
            "- [ ] alpha",
            "```",
            "- [ ] an example",
            "```",
        }, 1, 4)
        assert.are.same({ 1 }, keys(out))
    end)

    it("refuses a line or a range with nothing to toggle", function()
        assert.is_nil(t.toggle_lines({ "prose", "more" }, 1, 2))
        local out, why = t.toggle_lines({ "- [-] ~~a~~", "- [-] ~~b~~" }, 1, 2)
        assert.is_nil(out)
        assert.are.equal("cancelled", why)
    end)
end)

describe("move_block", function()
    before_each(function() setup({ tasks = { require_tag = "todo" } }) end)

    local function move(src, lineno, dst, opts)
        return t.move_block(src, lineno, dst or {}, vim.tbl_extend("force",
            { tag = "todo", leave = "link", name = "active" }, opts or {}))
    end

    it("takes the task and what is nested under it, out to the margin", function()
        local out = move({
            "# Monday",
            "- meeting",
            "  - [ ] send the quote ^abc123",
            "    - [ ] ask for the numbers",
            "",
            "    a note about it",
            "  - something else",
        }, 3, { "- [ ] old #todo" })
        assert.are.same({
            "- [ ] old #todo",
            "- [ ] send the quote #todo ^abc123",
            "  - [ ] ask for the numbers",
            "",
            "  a note about it",
        }, out.dst)
        assert.are.same({
            "# Monday",
            "- meeting",
            "  - [[active#^abc123|send the quote]]",
            "  - something else",
        }, out.src)
        assert.are.equal(2, out.dst_lineno)
        assert.are.equal(4, #out.removed)
    end)

    it("mints an id for the link to point at, and labels the link without tags", function()
        local out = move({ "- [ ] (A) call [[tanaka]] #todo #work due:2026-12-10" }, 1)
        local id = out.dst[1]:match(" %^(%w+)$")
        assert.is_truthy(id)
        assert.are.equal("- [ ] (A) call [[tanaka]] #todo #work due:2026-12-10 ^" .. id, out.dst[1])
        assert.are.equal("- [[active#^" .. id .. "|call tanaka due:2026-12-10]]", out.src[1])
    end)

    it("leaves an embed, or nothing, when asked", function()
        local out = move({ "* [ ] alpha ^abc123", "tail" }, 1, {}, { leave = "embed" })
        assert.are.same({ "* ![[active#^abc123]]", "tail" }, out.src)

        out = move({ "- [ ] alpha", "tail" }, 1, {}, { leave = false })
        assert.are.same({ "tail" }, out.src)
        -- No link to point at it, so no id is minted for one.
        assert.are.same({ "- [ ] alpha #todo" }, out.dst)
        assert.is_nil(out.left)
    end)

    it("gives the task a new id when its own is taken where it lands", function()
        local out = move({ "- [ ] alpha ^abc123" }, 1, { "- [ ] other #todo ^abc123" })
        local id = out.dst[2]:match(" %^(%w+)$")
        assert.are_not.equal("abc123", id)
        assert.are.equal("- [[active#^" .. id .. "|alpha]]", out.src[1])
    end)

    it("takes a fence under the task whole, however it is indented", function()
        local src = {
            "- [ ] alpha",
            "  ```sh",
            "make test",
            "  ```",
            "  - [ ] after the fence",
            "- [ ] beta",
        }
        assert.are.equal(5, t.block_last(src, 1))
    end)

    it("stops short of a fence that never closes", function()
        local src = { "- [ ] alpha", "  - [ ] one", "  ```", "- [ ] beta", "the rest" }
        assert.are.equal(2, t.block_last(src, 1))
    end)

    it("refuses what is not an open task", function()
        local out, why = move({ "prose" }, 1)
        assert.is_nil(out)
        assert.are.equal("no checkbox", why)
        out, why = move({ "- [x] done" }, 1)
        assert.is_nil(out)
        assert.are.equal("not open", why)
    end)
end)

describe("cancel_line", function()
    before_each(function() setup() end)

    it("cancels an open task: mark, strike and stamp", function()
        local out = t.cancel_line("- [ ] foo")
        assert.is_truthy(out:match("^%- %[%-%] ~~foo~~ cancelled:%d%d%d%d%-%d%d%-%d%d$"))
    end)

    it("wraps the strike inside the priority, so cancelling isn't itself hidden", function()
        local out = t.cancel_line("- [ ] (A) foo")
        assert.is_truthy(out:match("^%- %[%-%] %(A%) ~~foo~~ cancelled:%d%d%d%d%-%d%d%-%d%d$"))
    end)

    it("reopens a cancelled task, removing strike and stamp", function()
        assert.are.equal("- [ ] foo", t.cancel_line("- [-] ~~foo~~ cancelled:2026-07-17"))
    end)

    it("reopening keeps the priority in front", function()
        assert.are.equal("- [ ] (A) foo",
            t.cancel_line("- [-] (A) ~~foo~~ cancelled:2026-07-17"))
    end)

    it("refuses a done task -- dropping what you finished is a contradiction", function()
        local out, why = t.cancel_line("- [x] foo")
        assert.is_nil(out)
        assert.are.equal("done", why)
    end)

    it("refuses an uppercase [X] too, which the scan reads as done", function()
        local out, why = t.cancel_line("- [X] foo")
        assert.is_nil(out)
        assert.are.equal("done", why)
    end)

    it("is nil on a line with no checkbox", function()
        local out, why = t.cancel_line("just prose")
        assert.is_nil(out)
        assert.are.equal("no checkbox", why)
    end)

    it("treats an empty checkbox as nothing to cancel", function()
        local out, why = t.cancel_line("- [ ]   ")
        assert.is_nil(out)
        assert.are.equal("no checkbox", why)
    end)
end)

describe("tag_line", function()
    before_each(function() setup({ tasks = { require_tag = "todo" } }) end)

    it("promotes prose to a tagged checkbox", function()
        assert.are.equal("- [ ] buy milk #todo", t.tag_line("buy milk", "todo"))
    end)

    it("promotes a bare bullet without doubling it", function()
        assert.are.equal("- [ ] buy milk #todo", t.tag_line("- buy milk", "todo"))
    end)

    it("tags an existing open checkbox in place", function()
        assert.are.equal("- [ ] foo #todo", t.tag_line("- [ ] foo", "todo"))
    end)

    it("tags a cancelled task without bulleting it a second time", function()
        assert.are.equal("- [-] ~~foo~~ cancelled:2026-07-17 #todo",
            t.tag_line("- [-] ~~foo~~ cancelled:2026-07-17", "todo"))
    end)

    it("keeps the indent of an indented bullet", function()
        assert.are.equal("  - [ ] foo #todo", t.tag_line("  - foo", "todo"))
    end)

    it("is nil when already tagged", function()
        assert.is_nil(t.tag_line("- [ ] foo #todo", "todo"))
    end)

    it("is nil on a blank or whitespace-only line", function()
        assert.is_nil(t.tag_line("", "todo"))
        assert.is_nil(t.tag_line("   ", "todo"))
    end)
end)

describe("new_task_line", function()
    it("builds a bare checkbox when no tag is required", function()
        setup()
        assert.are.equal("- [ ] buy milk", t.new_task_line("buy milk", nil))
    end)

    it("appends the require_tag so the capture lands in the task list", function()
        setup({ tasks = { require_tag = "todo" } })
        assert.are.equal("- [ ] buy milk #todo", t.new_task_line("buy milk", "todo"))
    end)

    it("does not double a tag the text already carries", function()
        setup({ tasks = { require_tag = "todo" } })
        assert.are.equal("- [ ] buy milk #todo", t.new_task_line("buy milk #todo", "todo"))
    end)

    it("trims surrounding whitespace off the text", function()
        setup()
        assert.are.equal("- [ ] buy milk", t.new_task_line("  buy milk  ", nil))
    end)

    it("is nil on blank or whitespace-only text", function()
        setup()
        assert.is_nil(t.new_task_line("", nil))
        assert.is_nil(t.new_task_line("   ", "todo"))
        assert.is_nil(t.new_task_line(nil, nil))
    end)

    it("honours a custom new_checkbox literal", function()
        setup({ tasks = { new_checkbox = "* [ ] " } })
        assert.are.equal("* [ ] buy milk", t.new_task_line("buy milk", nil))
    end)

    it("appends a due date last, past the text and tag", function()
        setup({ tasks = { require_tag = "todo" } })
        assert.are.equal("- [ ] buy milk #todo due:2026-07-25",
            t.new_task_line("buy milk", "todo", "2026-07-25"))
    end)

    it("omits the due when it is nil or empty", function()
        setup()
        assert.are.equal("- [ ] buy milk", t.new_task_line("buy milk", nil, nil))
        assert.are.equal("- [ ] buy milk", t.new_task_line("buy milk", nil, ""))
    end)
end)

describe("resolve_due", function()
    -- A fixed Wednesday, so the relative forms resolve to known days.
    local now = os.time({ year = 2026, month = 7, day = 22, hour = 12, min = 0, sec = 0 })

    it("passes an absolute ISO day and day+time through untouched", function()
        assert.are.equal("2026-07-25", t.resolve_due("2026-07-25", now))
        assert.are.equal("2026-07-25T15:00", t.resolve_due("2026-07-25T15:00", now))
    end)

    it("resolves today and tomorrow, in English and Japanese", function()
        assert.are.equal("2026-07-22", t.resolve_due("today", now))
        assert.are.equal("2026-07-23", t.resolve_due("tomorrow", now))
        assert.are.equal("2026-07-23", t.resolve_due("明日", now))
        assert.are.equal("2026-07-24", t.resolve_due("明後日", now))
    end)

    it("resolves +Nd and Nw offsets", function()
        assert.are.equal("2026-07-25", t.resolve_due("+3d", now))
        assert.are.equal("2026-07-25", t.resolve_due("3d", now))
        assert.are.equal("2026-08-05", t.resolve_due("2w", now))
    end)

    it("resolves a weekday to the nearest day at or after now", function()
        -- now is a Wednesday.
        assert.are.equal("2026-07-22", t.resolve_due("wed", now)) -- today
        assert.are.equal("2026-07-24", t.resolve_due("fri", now)) -- this week
        assert.are.equal("2026-07-27", t.resolve_due("mon", now)) -- next week
        assert.are.equal("2026-07-24", t.resolve_due("金", now))
    end)

    it("is nil on a blank spec and on one it doesn't recognise", function()
        assert.is_nil(t.resolve_due("", now))
        assert.is_nil(t.resolve_due(nil, now))
        assert.is_nil(t.resolve_due("someday", now))
        assert.is_nil(t.resolve_due("2026-13-40nonsense", now))
    end)
end)

describe("valid_due", function()
    it("accepts an ISO day and an ISO day+time", function()
        assert.is_true(t.valid_due("2026-07-25"))
        assert.is_true(t.valid_due("2026-07-25T15:00"))
    end)

    it("rejects relative forms, seconds, a timezone and a space separator", function()
        assert.is_false(t.valid_due("+7d"))
        assert.is_false(t.valid_due("fri"))
        assert.is_false(t.valid_due("2026-07-25 15:00"))
        assert.is_false(t.valid_due("2026-07-25T15:00:00"))
        assert.is_false(t.valid_due("2026-07-25T15:00Z"))
    end)
end)

describe("due_line", function()
    before_each(function() setup({ tasks = { require_tag = "todo" } }) end)

    it("appends a due to an open task, after the text", function()
        assert.are.equal("- [ ] foo #todo due:2026-07-25",
            t.due_line("- [ ] foo #todo", "2026-07-25"))
    end)

    it("keeps a day+time due verbatim", function()
        assert.are.equal("- [ ] foo due:2026-07-25T15:00",
            t.due_line("- [ ] foo", "2026-07-25T15:00"))
    end)

    it("replaces an existing due rather than writing a second one", function()
        assert.are.equal("- [ ] foo #todo due:2026-07-25",
            t.due_line("- [ ] foo #todo due:2026-07-20", "2026-07-25"))
    end)

    it("clears the due when given no date, leaving no dangling space", function()
        assert.are.equal("- [ ] foo #todo",
            t.due_line("- [ ] foo #todo due:2026-07-20", ""))
    end)

    it("leaves the priority in front of the due", function()
        assert.are.equal("- [ ] (A) foo due:2026-07-25",
            t.due_line("- [ ] (A) foo", "2026-07-25"))
    end)

    it("refuses a done or a cancelled task", function()
        local d, dw = t.due_line("- [x] foo", "2026-07-25")
        assert.is_nil(d)
        assert.are.equal("not open", dw)
        local c, cw = t.due_line("- [-] ~~foo~~ cancelled:2026-07-17", "2026-07-25")
        assert.is_nil(c)
        assert.are.equal("not open", cw)
    end)

    it("refuses a malformed date", function()
        local out, why = t.due_line("- [ ] foo", "next friday")
        assert.is_nil(out)
        assert.are.equal("bad date", why)
    end)

    it("is nil on a line with no checkbox", function()
        local out, why = t.due_line("just prose", "2026-07-25")
        assert.is_nil(out)
        assert.are.equal("no checkbox", why)
    end)
end)

describe("has_tag", function()
    it("matches a whole tag but not a longer one", function()
        assert.is_true(t.has_tag("do the thing #todo", "todo"))
        assert.is_false(t.has_tag("do the thing #todos", "todo"))
        assert.is_false(t.has_tag("no tag at all", "todo"))
    end)

    -- `patterns.tag` reads `-` and `_` as part of a tag, so these are other
    -- tags, and counting them as #todo put them in the task list.
    it("does not take a tag that goes on with - or _", function()
        assert.is_false(t.has_tag("x #todo-later", "todo"))
        assert.is_false(t.has_tag("x #todo_list", "todo"))
        assert.is_true(t.has_tag("x #todo, then", "todo"))
        assert.is_true(t.has_tag("x #todo ^t3k9aa", "todo"))
    end)
end)

describe("unstrike", function()
    it("removes a full wrap only", function()
        assert.are.equal("foo", t.unstrike("~~foo~~", "~~"))
        assert.are.equal("~~foo", t.unstrike("~~foo", "~~"))
        assert.are.equal("foo", t.unstrike("foo", "~~"))
    end)

    it("returns the text untouched when the wrap is empty or false", function()
        assert.are.equal("~~foo~~", t.unstrike("~~foo~~", ""))
        assert.are.equal("~~foo~~", t.unstrike("~~foo~~", false))
    end)
end)

describe("parse_task_text", function()
    before_each(function() setup() end)

    it("pulls out priority and due (due stays in text, stripped only at display)", function()
        local text, priority, due = t.parse_task_text("(A) foo due:2026-07-25", config.options.tasks)
        assert.are.equal("A", priority)
        assert.are.equal("2026-07-25", due)
        assert.is_truthy(text:match("foo"))
    end)

    it("captures a due date with a time", function()
        local _, _, due = t.parse_task_text("foo due:2026-07-25T15:00", config.options.tasks)
        assert.are.equal("2026-07-25T15:00", due)
    end)

    it("strips a cancelled strike and stamp, returning the bare text and date", function()
        local text, _, _, _, cancelled_at =
            t.parse_task_text("~~foo~~ cancelled:2026-07-17", config.options.tasks)
        assert.are.equal("foo", text)
        assert.are.equal("2026-07-17", cancelled_at)
    end)

    it("strips a done stamp and reports done_at", function()
        local text, _, _, done_at =
            t.parse_task_text("foo done:2026-07-17 10:00", config.options.tasks)
        assert.are.equal("foo", text)
        assert.are.equal("2026-07-17 10:00", done_at)
    end)
end)

describe("parse_frontmatter", function()
    it("reads flat key: value pairs and reports the closing line", function()
        local fm, fm_end = t.parse_frontmatter({ "---", "title: X", "date: 2026-01-01", "---", "body" })
        assert.are.equal("X", fm.title)
        assert.are.equal("2026-01-01", fm.date)
        assert.are.equal(4, fm_end)
    end)

    it("reports no block when the note doesn't open with one", function()
        local fm, fm_end = t.parse_frontmatter({ "body", "more" })
        assert.are.same({}, fm)
        assert.are.equal(0, fm_end)
    end)

    it("treats an unterminated block as no frontmatter", function()
        local fm, fm_end = t.parse_frontmatter({ "---", "title: X", "no close" })
        assert.are.same({}, fm)
        assert.are.equal(0, fm_end)
    end)
end)

describe("scannable_lines", function()
    it("scope=all: skips frontmatter and fenced blocks", function()
        setup()
        local lines = { "---", "t: x", "---", "- [ ] a", "```", "- [ ] b", "```", "- [ ] c" }
        local s = t.scannable_lines(lines, 3)
        assert.is_true(s[4])
        assert.is_nil(s[6]) -- inside the fence
        assert.is_true(s[8])
    end)

    it("scope=headings: only under a heading that starts a task list", function()
        setup({ tasks = { scope = "headings" } })
        local lines = { "# Notes", "- [ ] loose", "## Tasks", "- [ ] real" }
        local s = t.scannable_lines(lines, 0)
        assert.is_nil(s[2]) -- under a non-task heading
        assert.is_true(s[4]) -- under "Tasks"
    end)
end)

describe("sort_tasks", function()
    before_each(function() setup() end)

    it("orders by priority, then due, then path, then line", function()
        local a = { priority = nil, due = "2026-07-25", path = "b", lineno = 1 }
        local b = { priority = "A", due = nil, path = "z", lineno = 9 }
        local c = { priority = nil, due = nil, path = "a", lineno = 1 }
        local d = { priority = nil, due = "2026-07-20", path = "a", lineno = 2 }
        local sorted = t.sort_tasks({ a, b, c, d })
        assert.are.same({ b, d, a, c }, sorted)
    end)
end)

describe("note_date", function()
    before_each(function() setup() end)

    it("reads the date from the filename first", function()
        assert.are.equal("2026-01-15", t.note_date("/x/2026-01-15-standup.md", {}, {}))
    end)

    it("falls back to a frontmatter date key", function()
        assert.are.equal("2026-02-01", t.note_date("/x/standup.md", {}, { date = "2026-02-01" }))
    end)

    it("is nil when the note records no date", function()
        assert.is_nil(t.note_date("/x/standup.md", {}, {}))
    end)
end)

describe("indent_width", function()
    it("counts spaces, and a tab as four columns", function()
        assert.are.equal(0, t.indent_width("- [ ] a"))
        assert.are.equal(2, t.indent_width("  - [ ] a"))
        assert.are.equal(4, t.indent_width("\t- [ ] a"))
        assert.are.equal(6, t.indent_width("\t  - [ ] a"))
    end)
end)

describe("bullet_text", function()
    it("reads a plain list item, ordered or not", function()
        assert.are.equal("context", t.bullet_text("- context"))
        assert.are.equal("context", t.bullet_text("  * context"))
        assert.are.equal("step one", t.bullet_text("    1. step one"))
    end)

    it("is nil for prose and headings", function()
        assert.is_nil(t.bullet_text("just a line"))
        assert.is_nil(t.bullet_text("# heading"))
    end)

    -- Checkboxes match the bullet shape too, so collect() tests for a checkbox
    -- first; this pins that the overlap is real and not an accident.
    it("also matches a checkbox, which callers rule out first", function()
        assert.are.equal("[ ] a", t.bullet_text("- [ ] a"))
    end)
end)

describe("truncate", function()
    it("leaves text that fits", function()
        assert.are.equal("short", t.truncate("short", 40))
    end)

    it("cuts by display column, not character, and marks the cut", function()
        -- Each of these is two columns wide, so eight of them fill 16 columns.
        local out = t.truncate("あいうえおかきくけこ", 10)
        assert.is_true(vim.fn.strdisplaywidth(out) <= 10)
        assert.are.equal("…", out:sub(-3))
    end)
end)

-- Nesting is the one behaviour here that needs files on disk: the ancestor
-- stack is built while scanning a note, so there is no pure helper to poke at.
describe("collect: nested tasks", function()
    local home

    local function note(name, lines)
        vim.fn.writefile(lines, home .. "/" .. name)
    end

    before_each(function()
        home = vim.fn.tempname()
        vim.fn.mkdir(home, "p")
        setup({ home = home, tasks = { require_tag = "todo" } })
    end)

    after_each(function()
        vim.fn.delete(home, "rf")
    end)

    it("gives a subtask its parent's tag", function()
        note("n.md", {
            "- [ ] parent #todo",
            "  - [ ] child",
        })
        local out = tasks.collect()
        assert.are.equal(2, #out)
        assert.are.equal("parent #todo", out[1].text)
        assert.are.equal("child", out[2].text)
        assert.are.equal(0, out[1].depth)
        assert.are.equal(1, out[2].depth)
        assert.are.equal(out[1], out[2].parent)
    end)

    it("carries the tag down through a plain bullet", function()
        note("n.md", {
            "- [ ] parent #todo",
            "  - a note about it",
            "    - [ ] child",
        })
        local out = tasks.collect()
        assert.are.equal(2, #out)
        assert.are.equal("child", out[2].text)
        -- The bullet is context, not a level: the child is still the parent's.
        assert.are.equal(out[1], out[2].parent)
        assert.are.equal("a note about it", out[2].context)
    end)

    -- The whole point of require_tag: a meeting note's action items for other
    -- people are nested checkboxes too, and must stay out of the task list.
    it("does not invent a tag the parent never had", function()
        note("n.md", {
            "- [ ] someone else's item",
            "  - [ ] their step",
        })
        assert.are.equal(0, #tasks.collect())
        assert.are.equal(2, #tasks.collect({ inbox = true }))
    end)

    it("ends the list at a heading or a paragraph at the margin", function()
        note("n.md", {
            "- [ ] parent #todo",
            "",
            "  - [ ] still the parent's, past a blank line",
            "## Someone else's section",
            "  - [ ] not a subtask of the item above",
            "- [ ] parent #todo",
            "Prose at the margin.",
            "  - [ ] nor this",
        })
        local out = tasks.collect()
        assert.are.equal(3, #out)
        assert.are.equal("still the parent's, past a blank line", out[2].text)
        assert.are.equal(out[1], out[2].parent)
        assert.are.equal(2, #tasks.collect({ inbox = true }))
    end)

    it("keeps an inherited subtask out of the inbox", function()
        note("n.md", {
            "- [ ] parent #todo",
            "  - [ ] child",
        })
        assert.are.equal(0, #tasks.collect({ inbox = true }))
    end)

    it("counts a parent's subtasks and how many are settled", function()
        note("n.md", {
            "- [ ] parent #todo",
            "  - [x] done step",
            "  - [-] ~~dropped step~~",
            "  - [ ] open step",
        })
        local out = tasks.collect()
        assert.are.equal(3, out[1].children)
        assert.are.equal(2, out[1].children_closed)
    end)

    it("records the bullet above a task that tagged itself", function()
        note("n.md", {
            "- what happens when an upload times out",
            "  - [ ] write the test #todo",
        })
        local out = tasks.collect()
        assert.are.equal(1, #out)
        assert.are.equal("what happens when an upload times out", out[1].context)
        assert.is_nil(out[1].parent)
    end)

    it("marks a subtask whose parent the filters dropped", function()
        note("n.md", {
            "- [x] parent #todo",
            "  - [ ] child",
        })
        local out = tasks.collect()
        assert.are.equal(1, #out)
        assert.are.equal("child", out[1].text)
        assert.is_true(out[1].orphaned)
    end)

    it("outdenting closes the parent", function()
        note("n.md", {
            "- [ ] parent #todo",
            "  - [ ] child",
            "- [ ] sibling #todo",
        })
        local out = tasks.collect()
        assert.are.equal(3, #out)
        local sibling = vim.tbl_filter(function(x) return x.text == "sibling #todo" end, out)[1]
        assert.are.equal(0, sibling.depth)
        assert.is_nil(sibling.parent)
    end)

    -- Sorting a subtask on its own priority would scatter the steps of one job
    -- across the list; they belong under the item they are steps of.
    it("keeps subtasks under their parent whatever their own priority", function()
        note("n.md", {
            "- [ ] (C) late job #todo",
            "  - [ ] (A) urgent step",
            "- [ ] (B) other job #todo",
        })
        local out = tasks.collect()
        -- The priority is parsed out of the text into its own field, so it is
        -- gone from what is compared here; `sorted` below asserts it was read.
        local texts = vim.tbl_map(function(x) return x.text end, out)
        assert.are.same({ "other job #todo", "late job #todo", "urgent step" }, texts)
        local sorted = vim.tbl_map(function(x) return x.priority end, out)
        assert.are.same({ "B", "C", "A" }, sorted)
    end)
end)

describe("to_entry", function()
    before_each(function() setup({ tasks = { require_tag = "todo" } }) end)

    it("indents a subtask under its parent", function()
        local parent = { rel = "n.md", lineno = 1, text = "parent #todo", depth = 0 }
        local child = { rel = "n.md", lineno = 2, text = "child", depth = 1, parent = parent }
        assert.are.equal("n.md:2:   ↳ child", t.to_entry(child))
    end)

    it("shows how many subtasks are settled", function()
        local task = { rel = "n.md", lineno = 1, text = "job #todo",
            children = 2, children_closed = 1 }
        assert.are.equal("n.md:1: job  [1/2]", t.to_entry(task))
    end)

    it("spells out the context when there is no parent row above", function()
        local task = { rel = "n.md", lineno = 2, text = "write the test #todo",
            depth = 1, context = "what happens when it times out" }
        assert.are.equal("n.md:2: write the test  ← what happens when it times out",
            t.to_entry(task))
    end)

    it("spells out the parent of an orphaned subtask instead of indenting it", function()
        local parent = { rel = "n.md", lineno = 1, text = "parent #todo" }
        local task = { rel = "n.md", lineno = 2, text = "child", depth = 1,
            parent = parent, context = "parent #todo", orphaned = true }
        assert.are.equal("n.md:2: child  ← parent", t.to_entry(task))
    end)
end)

describe("next_sort", function()
    it("cycles through the modes and wraps back to the default", function()
        assert.are.equal("due", t.next_sort("priority"))
        assert.are.equal("added", t.next_sort("due"))
        assert.are.equal("priority", t.next_sort("added"))
    end)

    it("moves off the default when the mode is unset or unknown", function()
        assert.are.equal("due", t.next_sort(nil))
        assert.are.equal("due", t.next_sort("nonsense"))
    end)
end)

describe("sort_tasks: modes", function()
    before_each(function() setup() end)

    -- Named for what each one is: `urgent` has the nearer due date but no
    -- priority, `flagged` the priority but no due, `oldest` neither but the
    -- earliest note.
    local function fixture()
        return {
            urgent = { due = "2026-07-20", path = "b.md", lineno = 2, date = "2026-07-10" },
            flagged = { priority = "A", path = "c.md", lineno = 3, date = "2026-07-11" },
            oldest = { path = "a.md", lineno = 1, date = "2026-07-01" },
        }
    end

    it("priority: what you flagged first, then what runs out first", function()
        local f = fixture()
        assert.are.same({ f.flagged, f.urgent, f.oldest },
            t.sort_tasks({ f.oldest, f.urgent, f.flagged }, "priority"))
    end)

    it("due: what runs out first, whatever you flagged", function()
        local f = fixture()
        assert.are.same({ f.urgent, f.flagged, f.oldest },
            t.sort_tasks({ f.oldest, f.urgent, f.flagged }, "due"))
    end)

    it("added: the order they were written down", function()
        local f = fixture()
        assert.are.same({ f.oldest, f.urgent, f.flagged },
            t.sort_tasks({ f.flagged, f.urgent, f.oldest }, "added"))
    end)

    it("reverse flips whichever mode is in force", function()
        local f = fixture()
        assert.are.same({ f.oldest, f.urgent, f.flagged },
            t.sort_tasks({ f.oldest, f.urgent, f.flagged }, "priority", true))
        assert.are.same({ f.flagged, f.urgent, f.oldest },
            t.sort_tasks({ f.flagged, f.urgent, f.oldest }, "added", true))
    end)

    -- A missing due date means "not urgent", not "top of the list" -- the
    -- sentinel has to sort last, or every undated task would drown the ones
    -- that actually run out.
    it("sorts a task with no due date last", function()
        local dated = { due = "2026-07-20", path = "a.md", lineno = 1 }
        local undated = { path = "a.md", lineno = 2 }
        assert.are.same({ dated, undated }, t.sort_tasks({ undated, dated }, "due"))
    end)

    it("defaults to priority when the mode is unknown", function()
        local f = fixture()
        assert.are.same(t.sort_tasks({ f.oldest, f.urgent, f.flagged }, "priority"),
            t.sort_tasks({ f.oldest, f.urgent, f.flagged }, "nonsense"))
    end)
end)

describe("collect: sorting a nested list", function()
    local home

    before_each(function()
        home = vim.fn.tempname()
        vim.fn.mkdir(home, "p")
        setup({ home = home, tasks = { require_tag = "todo" } })
        vim.fn.writefile({
            "---", "date: 2026-07-01", "---",
            "- [ ] (C) late job #todo",
            "  - [ ] first step",
            "  - [ ] second step",
            "- [ ] (A) urgent job #todo",
        }, home .. "/n.md")
    end)

    after_each(function() vim.fn.delete(home, "rf") end)

    local function texts(opts)
        return vim.tbl_map(function(x) return x.text end, tasks.collect(opts))
    end

    it("keeps steps under their job in every mode", function()
        assert.are.same({ "urgent job #todo", "late job #todo", "first step", "second step" },
            texts({ sort = "priority" }))
        assert.are.same({ "late job #todo", "first step", "second step", "urgent job #todo" },
            texts({ sort = "added" }))
    end)

    -- Reversing points the list the other way; it does not scramble the steps
    -- of a job, which are written in the order they are meant to be done.
    it("reverses the jobs but not the steps within one", function()
        assert.are.same({ "late job #todo", "first step", "second step", "urgent job #todo" },
            texts({ sort = "priority", reverse = true }))
    end)
end)

describe("ids minted with the tag", function()
    local home

    local function open_note(name, lines)
        local full = home .. "/" .. name
        vim.fn.mkdir(vim.fn.fnamemodify(full, ":h"), "p")
        vim.fn.writefile(lines, full)
        vim.cmd("edit " .. vim.fn.fnameescape(full))
        return full
    end

    -- The file-level `setup` pins `home` to a fixed path; these cases write
    -- real files, so each gets a fresh one.
    local function setup(opts)
        config.setup(vim.tbl_deep_extend("force", { home = home }, opts or {}))
    end

    before_each(function()
        home = vim.fn.tempname()
        vim.fn.mkdir(home, "p")
        setup({ tasks = { require_tag = "todo", always = { "tasks/active.md" } } })
    end)

    after_each(function()
        vim.cmd("silent! %bwipeout!")
        vim.fn.delete(home, "rf")
    end)

    local function line(n) return vim.api.nvim_buf_get_lines(0, n - 1, n, false)[1] end
    local utils = require("fzfkasten.utils")

    it("tags without an id by default", function()
        open_note("a.md", { "do the thing" })
        tasks.tag({ line1 = 1, line2 = 1 })
        assert.are.equal("- [ ] do the thing #todo", line(1))
    end)

    it("mints an id as it tags when block_id.on_tag is set, one per line", function()
        setup({ tasks = { require_tag = "todo" }, block_id = { on_tag = true } })
        open_note("a.md", { "one", "two", "three ^kept01" })
        tasks.tag({ line1 = 1, line2 = 3 })
        local a, b, c = utils.block_id(line(1)), utils.block_id(line(2)), utils.block_id(line(3))
        assert.is_string(a)
        assert.is_string(b)
        assert.are_not.equal(a, b)
        assert.are.equal("kept01", c) -- an id already there is kept
        assert.is_truthy(line(1):match("^%- %[ %] one #todo %^%w+$"))
        -- One rewrite: one undo puts the whole line back.
        vim.cmd("normal! u")
        assert.are.equal("one", line(1))
    end)

    it("mints an id on a captured task when block_id.on_capture is set", function()
        setup({ tasks = { require_tag = "todo", always = { "tasks/active.md" } }, block_id = { on_capture = true } })
        assert.is_true(tasks.add("call back"))
        local written = vim.fn.readfile(home .. "/tasks/active.md")
        assert.is_truthy(written[#written]:match("^%- %[ %] call back #todo %^%w+$"))
    end)

    it("mint_ids gives every tagged task without one an id, and leaves the rest", function()
        open_note("tasks/active.md", {
            "---", "title: active", "---",
            "# Active",
            "- [ ] tagged #todo",
            "- [x] done #todo done:2026-09-01 10:00",
            "- [ ] has one #todo ^abc123",
            "- [ ] not mine",
            "prose with a box - [ ] no",
            "```", "- [ ] in a fence #todo", "```",
        })
        local n = tasks.mint_ids()
        assert.are.equal(2, n)
        assert.is_truthy(line(5):match("^%- %[ %] tagged #todo %^%w+$"))
        assert.is_truthy(line(6):match("^%- %[x%] done #todo done:2026%-09%-01 10:00 %^%w+$"))
        assert.are.equal("- [ ] has one #todo ^abc123", line(7))
        assert.are.equal("- [ ] not mine", line(8))
        assert.are.equal("- [ ] in a fence #todo", line(11))
        -- Every id in the buffer is distinct.
        local seen, count = {}, 0
        for _, l in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
            local id = utils.block_id(l)
            if id then
                assert.is_nil(seen[id]); seen[id] = true; count = count + 1
            end
        end
        assert.are.equal(3, count)
        assert.are.equal(0, tasks.mint_ids()) -- nothing left to mint
    end)

    it("mint_ids takes a range, and every checkbox when there is no require_tag", function()
        setup({ tasks = { require_tag = nil } })
        open_note("b.md", { "- [ ] a", "- [ ] b", "- [ ] c" })
        assert.are.equal(1, tasks.mint_ids({ line1 = 2, line2 = 2 }))
        assert.are.equal("- [ ] a", line(1))
        assert.is_truthy(line(2):match("^%- %[ %] b %^%w+$"))
        assert.are.equal("- [ ] c", line(3))
    end)
end)

-- The view filters and the grouping. Due dates are written relative to today,
-- since "overdue" is a statement about today.
describe("collect: view filters and grouping", function()
    local home
    local utils = require("fzfkasten.utils")

    local function day(offset)
        return os.date("%Y-%m-%d", utils.days_from(nil, offset))
    end

    local function note(name, lines)
        vim.fn.writefile(lines, home .. "/" .. name)
    end

    local function texts(list)
        return vim.tbl_map(function(task) return task.text:gsub(" ?due:%S+", "") end, list)
    end

    before_each(function()
        home = vim.fn.tempname()
        vim.fn.mkdir(home, "p")
        setup({ home = home, tasks = { require_tag = "todo" } })
        note("a.md", {
            "- [ ] late #todo #budget due:" .. day(-2),
            "- [ ] now #todo due:" .. day(0),
            "- [ ] soon #todo due:" .. day(3),
            "- [ ] far #todo due:" .. day(30),
            "- [ ] whenever #todo",
            "- [x] finished #todo #budget",
            "- [-] dropped #todo",
        })
        note("b.md", {
            "- [ ] job #todo #vendor due:" .. day(-1),
            "  - [ ] step",
        })
    end)

    after_each(function()
        vim.fn.delete(home, "rf")
    end)

    it("leaves closed tasks out unless asked, and shows only them on request", function()
        assert.are.equal(7, #tasks.collect())
        assert.are.equal(9, #tasks.collect({ state = "all" }))
        assert.are.same({ "dropped #todo", "finished #todo #budget" },
            (function()
                local out = texts(tasks.collect({ state = "closed" }))
                table.sort(out)
                return out
            end)())
    end)

    it("keeps a tag's tasks, the steps of a tagged job included", function()
        assert.are.same({ "job #todo #vendor", "step" },
            texts(tasks.collect({ tag = "vendor" })))
        assert.are.same({ "late #todo #budget" }, texts(tasks.collect({ tag = "#budget" })))
    end)

    it("keeps everything when the tag is require_tag", function()
        assert.are.equal(7, #tasks.collect({ tag = "todo" }))
    end)

    it("widens the due filter from overdue to a week, with steps taking the job's date", function()
        local function due(f)
            local out = texts(tasks.collect({ due = f }))
            table.sort(out)
            return out
        end
        assert.are.same({ "job #todo #vendor", "late #todo #budget", "step" }, due("overdue"))
        assert.are.same({ "job #todo #vendor", "late #todo #budget", "now #todo", "step" }, due("today"))
        assert.are.same({ "job #todo #vendor", "late #todo #budget", "now #todo", "soon #todo", "step" },
            due("week"))
        assert.are.same({ "whenever #todo" }, due("none"))
    end)

    it("cycles each toggle and wraps back to off", function()
        assert.are.equal("overdue", tasks.next_due_filter(nil))
        assert.is_nil(tasks.next_due_filter("none"))
        assert.are.equal("all", tasks.next_state(nil))
        assert.are.equal("open", tasks.next_state("closed"))
        assert.are.equal("note", tasks.next_group(nil))
        assert.is_nil(tasks.next_group("due"))
    end)

    it("groups by due in calendar order, whatever the sort", function()
        local groups = tasks.group(tasks.collect({ sort = "added" }), "due")
        assert.are.same({ "Overdue", "Today", "Within a week", "Later", "No due date" },
            vim.tbl_map(function(g) return g.label end, groups))
        assert.are.same({ "late #todo #budget", "job #todo #vendor", "step" }, texts(groups[1].tasks))
    end)

    it("groups by tag with a task in each of its tags, and the untagged last", function()
        note("c.md", { "- [ ] both #todo #budget #vendor" })
        local groups = tasks.group(tasks.collect({ sort = "added" }), "tag")
        local labels = vim.tbl_map(function(g) return g.label end, groups)
        assert.are.equal("(no tag)", labels[#labels])
        local count = 0
        for _, g in ipairs(groups) do
            for _, task in ipairs(g.tasks) do
                if task.text:find("both") then count = count + 1 end
            end
        end
        assert.are.equal(2, count)
    end)

    it("groups by note, and nests a step only under a parent in the same group", function()
        local groups = tasks.group(tasks.collect(), "note")
        local b
        for _, g in ipairs(groups) do
            if g.label == "b.md" then b = g end
        end
        assert.are.equal(2, #b.tasks)
        assert.is_false(b.orphaned[b.tasks[2]])
        -- Divided by due date, the step stays with the job it takes its date from.
        local due = tasks.group(tasks.collect(), "due")
        assert.is_false(due[1].orphaned[b.tasks[2]] or false)
    end)

    it("lists the tags in view, without require_tag", function()
        local tags = tasks.tags_in(tasks.collect())
        table.sort(tags)
        assert.are.same({ "budget", "vendor" }, tags)
    end)

    it("says what narrows the view, and nothing for the default", function()
        assert.are.same({}, tasks.view_flags({}))
        assert.are.same({ "#budget", "due this week", "closed too", "by note" },
            tasks.view_flags({ tag = "budget", due = "week", state = "all", group = "note" }))
    end)
end)

describe("to_entry: closed tasks and groups", function()
    before_each(function() setup({ tasks = { require_tag = "todo" } }) end)

    it("marks a done and a cancelled task, and leaves an open one bare", function()
        assert.are.equal("n.md:1: ✓ a", t.to_entry({ rel = "n.md", lineno = 1, text = "a", done = true }))
        assert.are.equal("n.md:1: ✗ a", t.to_entry({ rel = "n.md", lineno = 1, text = "a", cancelled = true }))
        assert.are.equal("n.md:1: a", t.to_entry({ rel = "n.md", lineno = 1, text = "a" }))
    end)

    it("leads with the group's label, padded so the tasks line up", function()
        local task = { rel = "n.md", lineno = 1, text = "a" }
        local group = { label = "#ab", orphaned = {} }
        assert.are.equal("n.md:1: #ab   │ a", t.to_entry(task, group, 5))
    end)

    it("spells out a step whose parent is in another group", function()
        local parent = { rel = "n.md", lineno = 1, text = "job #todo" }
        local child = { rel = "n.md", lineno = 2, text = "step", depth = 1,
            parent = parent, context = "job #todo" }
        local group = { label = "x", orphaned = { [child] = true } }
        assert.are.equal("n.md:2: x │ step  ← job", t.to_entry(child, group, 1))
    end)
end)
