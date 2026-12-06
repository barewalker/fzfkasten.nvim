-- #tags coloured in notes: where the tag pattern matches, and which buffers
-- count as notes.

local th = require("fzfkasten.tag_highlight")

local TAG = [[#([%w_-]+)]]

describe("tag_highlight.ranges", function()
    it("finds each tag, # included", function()
        assert.are.same({ { 6, 11 }, { 12, 19 } }, th.ranges("- [ ] #todo #budget", TAG))
    end)

    it("reads tags as the tag pattern does", function()
        -- No left boundary, ASCII only, and a heading's `# ` is no tag.
        assert.are.same({ { 1, 3 } }, th.ranges("a#b", TAG))
        assert.are.same({}, th.ranges("# Heading", TAG))
        assert.are.same({}, th.ranges("#会議", TAG))
        assert.are.same({ { 6, 9 } }, th.ranges("check #12", TAG))
    end)

    it("finds nothing in an empty line", function()
        assert.are.same({}, th.ranges("", TAG))
    end)
end)

describe("tag_highlight.is_note", function()
    it("takes files under home with the extension", function()
        assert.is_true(th.is_note("/n/a.md", "/n", "md"))
        assert.is_true(th.is_note("/n/sub/a.md", "/n/", "md"))
    end)

    it("leaves out other files", function()
        assert.is_false(th.is_note("/notes/a.md", "/n", "md"))
        assert.is_false(th.is_note("/n/a.txt", "/n", "md"))
        assert.is_false(th.is_note("/n/a.md", "", "md"))
        assert.is_false(th.is_note("", "/n", "md"))
    end)
end)

describe("tag_highlight.spans", function()
    local TODAY = "2026-12-06"
    -- { "text it covers", group } for each span, left to right.
    local function marks(line)
        local spans = th.spans(line, TODAY, [[#([%w_-]+)]])
        table.sort(spans, function(a, b) return a[1] < b[1] end)
        return vim.tbl_map(function(s) return { line:sub(s[1] + 1, s[2]), s[3] } end, spans)
    end

    it("colours a task's priority, tags, due by nearness, @context and id", function()
        assert.are.same({
            { "(A)", "FzfkastenPriorityA" },
            { "#todo", "FzfkastenNoteTag" },
            { "@work", "FzfkastenNoteContext" },
            { "due:2026-12-05", "FzfkastenOverdue" },
            { "^abc123", "FzfkastenNoteId" },
        }, marks("- [ ] (A) spec #todo @work due:2026-12-05 ^abc123"))
        assert.are.same("FzfkastenDueToday", marks("- [ ] x due:2026-12-06")[1][2])
        assert.are.same("FzfkastenDue", marks("- [ ] x due:2026-12-10")[1][2])
        assert.are.same("FzfkastenDueLater", marks("- [ ] x due:2027-01-10")[1][2])
    end)

    it("keeps a closed task's dates faint, with the stamp's time of day", function()
        assert.are.same({
            { "due:2026-12-01", "FzfkastenNoteStamp" },
            { "done:2026-12-05 17:52", "FzfkastenNoteStamp" },
        }, marks("- [x] x due:2026-12-01 done:2026-12-05 17:52"))
    end)

    it("leaves an address, a mail and a bracket in the text alone", function()
        assert.are.same({}, marks("mail a@b.org, see (B) later, ratio 3:2"))
    end)
end)
