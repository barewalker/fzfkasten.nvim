# Pictures and files

A note links to a picture or a file; the file itself is kept somewhere else.
The places and the links are the ones [Notejo](https://github.com/barewalker/notejo),
the Android app over the same collection, uses, so what one adds the other opens.

| `attachments.home` | Where the file goes | What the note carries |
|---|---|---|
| `nil` (default) | nowhere — `:FzfKastenAttach` is off | links you paste yourself |
| `"drive"` | `drive_folder` in Google Drive, through `rclone_remote` | `https://drive.google.com/file/d/<id>/view` |
| `"webdav"` | the folder `webdav_remote` names | the file's address under `webdav_url` |
| `"repository"` | `repo_folder` in the collection | a path relative to the note |

Outside the repository is the better default: a binary committed to git stays in
the history for good, and does not compress when the repository is encrypted.

```lua
attachments = {
  home = "drive",
  rclone_remote = "gdrive:",     -- a Drive remote from `rclone config`
  drive_folder = "Notejo",       -- the same path Notejo is set to
  viewer = { "imv" },            -- nil: vim.ui.open
},
```

For WebDAV (Nextcloud, a NAS, `rclone serve webdav`) the folder is named twice —
as rclone reaches it, and as a link names it. The second is the URL Notejo is given.

```lua
attachments = {
  home = "webdav",
  webdav_remote = "nas:Notejo",
  webdav_url = "https://cloud.example/remote.php/dav/files/me/Notejo",
},
```

**Adding.** `:FzfKastenAttach {file}` sends the file and writes the link where the
cursor was when you asked — the upload takes seconds, and you may have moved on.
`:FzfKastenAttach` alone lists the files in `pick_from` (`~/Downloads` and
`~/Pictures`, one level deep) newest first, so the screenshot just taken or the
PDF just downloaded is the first line. A picture is linked as `![](…)`, anything
else as `[name](…)`. The file is named after the note and the moment
(`2026-11-15-20261115-114135.jpg`), as Notejo names it; in the repository it
never replaces a file already there.

**Linking what is already there.** `:FzfKastenAttachLink` lists the Drive folder
(the WebDAV one with `home = "webdav"`) newest first and writes the link to the
one you choose — for a photo the phone sent, or a file dropped into the folder by
hand. Nothing is sent.

```lua
{ "<leader>kp", "<cmd>FzfKastenAttach<CR>", ft = "markdown", desc = "attach a [p]icture or file" },
{ "<leader>kP", "<cmd>FzfKastenAttachLink<CR>", ft = "markdown", desc = "link one already in the folder" },
```

**Opening.** `:FzfKastenGotoLink` (`gf`) or `:FzfKastenOpenAttachment` on a
`[](…)`, a `![](…)` or a bare address opens what it points at. A Drive link is
fetched by its id through `rclone_remote`, a link under `webdav_url` through
`webdav_remote` — no browser, and no signing in: rclone holds the credentials.
That matters on WSL, where `vim.ui.open` hands everything to Windows; with
`viewer` set to a Linux program the picture opens in a WSLg window instead.

**Showing them in the note.** fzfkasten draws nothing itself, but it can hand a
Drive or WebDAV picture to [snacks.image](https://github.com/folke/snacks.nvim/blob/main/docs/image.md),
which draws `![](…)` in place on a terminal that speaks the kitty graphics
protocol. To snacks a Drive link is a web page; `resolve` gives it the fetched
file instead:

```lua
{
  "folke/snacks.nvim",
  opts = {
    image = {
      enabled = true,
      resolve = function(file, src)
        return require("fzfkasten.attach").resolve(file, src)
      end,
    },
  },
}
```

A picture already in `cache` is drawn at once. One that is not is fetched behind
the note, three at a time, and the note is drawn again as each arrives. Paths in
the repository and other addresses are left to snacks. Where the terminal cannot
draw pictures (Windows Terminal, mosh) nothing changes, and `gf` still opens the
viewer.

Fetched files are kept in `cache` and opened from there the next time. One not
opened for `keep_days` (30) is let go, and when the whole passes `keep_mb` (500)
the ones opened longest ago go first; `false` lifts either limit.

`:checkhealth fzfkasten` says whether rclone and the viewer are there.
