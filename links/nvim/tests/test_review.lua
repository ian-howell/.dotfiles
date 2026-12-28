-- Tests for lua/review against the real CodeDiff plugin and this config's CodeDiff settings.
--
-- Run: nvim --headless -u NONE -l ~/.dotfiles/links/nvim/tests/test_review.lua

local api = vim.api
local config_dir = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.runtimepath:prepend(config_dir)
vim.cmd.packadd("codediff")
vim.g.mapleader = " "
vim.o.columns, vim.o.lines, vim.o.swapfile = 200, 50, false
require("plugins.config.codediff")
local lifecycle = require("codediff.ui.lifecycle")

local messages = {}
vim.notify = function(msg)
  messages[#messages + 1] = msg
end

local tmp = vim.uv.fs_realpath(vim.fn.tempname():match("^(.*)/")) .. "/review-test"
local repo = tmp .. "/repo"

local function git(...)
  local cmd = { "git", "-C", repo, "-c", "user.name=t", "-c", "user.email=t@t", ... }
  local res = vim.system(cmd, { text = true }):wait()
  assert(res.code == 0, res.stderr)
  return vim.trim(res.stdout)
end

local function write(name, lines)
  vim.fn.writefile(lines, repo .. "/" .. name)
end

local function commit(msg)
  git("add", "-A")
  git("commit", "-qm", msg)
  return git("rev-parse", "HEAD")
end

vim.fn.mkdir(repo, "p")
vim.env.XDG_RUNTIME_DIR = tmp
git("init", "-q", "-b", "main")
local text = {}
for i = 1, 200 do
  text[i] = "line " .. i
end
write("file.txt", text)
write("gone.txt", { "gone" })
write("other.txt", { "other" })
local base = commit("base")
text[150] = "changed"
write("file.txt", text)
write("new.txt", { "one", "two", "three" })
vim.fn.delete(repo .. "/gone.txt")
local head = commit("head")
text[10] = "changed again"
write("file.txt", text)
local newer = commit("newer")

local function wait(what, fn)
  assert(vim.wait(5000, fn, 10), "timed out waiting for " .. what)
end

local function session()
  return lifecycle.get_session(api.nvim_get_current_tabpage())
end

local function shown(path)
  local s = session()
  local side = s and (s.modified_win and "modified" or "original")
  if not side or not api.nvim_win_is_valid(s[side .. "_win"]) then
    return false
  end
  local buf = s[side .. "_bufnr"]
  return s[side].relative == path
    and api.nvim_win_get_buf(s[side .. "_win"]) == buf
    and (api.nvim_buf_line_count(buf) > 1 or api.nvim_buf_get_lines(buf, 0, 1, false)[1] ~= "")
end

local function select_file(path)
  local explorer = lifecycle.get_panel_view(api.nvim_get_current_tabpage())
  for group, files in pairs(explorer.status_result) do
    for _, file in ipairs(files) do
      if file.path == path then
        explorer.on_file_select(vim.tbl_extend("force", { group = group, git_root = explorer.git_root }, file))
      end
    end
  end
  wait(path, function()
    return shown(path)
  end)
end

local function feed(keys)
  api.nvim_feedkeys(vim.keycode(keys), "mx", false)
end

local review
local function open(overrides)
  return review.open(vim.tbl_extend("force", { id = "r", repo = repo, base = base, head = head }, overrides or {}))
end

--- Open the review with the cursor on line 150 of file.txt's right pane.
local function open_at_line_150()
  assert(open().action == "opened")
  wait("the review", session)
  select_file("file.txt")
  api.nvim_set_current_win(session().modified_win)
  api.nvim_win_set_cursor(0, { 150, 3 })
  vim.cmd("normal! zt")
  return api.nvim_get_current_tabpage(), vim.fn.winsaveview()
end

local function assert_at_line_150(view)
  wait("line 150", function()
    return shown("file.txt")
      and api.nvim_get_current_win() == session().modified_win
      and api.nvim_win_get_cursor(0)[1] == 150
  end)
  assert(vim.fn.winsaveview().topline == view.topline, "scroll position changed")
end

local function review_tabs()
  return #vim.tbl_filter(lifecycle.get_session, api.nvim_list_tabpages())
end

local function heard(part)
  return vim.iter(messages):any(function(msg)
    return msg:find(part, 1, true)
  end)
end

local failed = 0
local function test(name, fn)
  vim.cmd.stopinsert()
  vim.cmd("tabnew | silent! tabonly! | silent! %bwipeout!")
  wait("a clean start", function()
    return review_tabs() == 0
  end)
  messages, package.loaded.review = {}, nil
  review = require("review")
  review.setup()
  vim.cmd.edit(repo .. "/other.txt")
  local ok, err = xpcall(fn, debug.traceback)
  io.stdout:write((ok and "PASS  " or "FAIL  ") .. name .. "\n" .. (ok and "" or err .. "\n"))
  failed = failed + (ok and 0 or 1)
end

test("says there is nothing to resume without a provider", function()
  feed("<Space>rr")
  assert(heard("No review to resume"))
  assert(#api.nvim_list_tabpages() == 1)
end)

test("rejects bad input without opening or remembering anything", function()
  assert(open({ head = "" }).code == "bad_spec")
  assert(open({ repo = tmp .. "/missing" }).code == "no_repo")
  assert(open({ repo = tmp }).code == "no_repo")
  assert(open({ head = ("0"):rep(40) }).code == "bad_revision")
  assert(open({ head = "--all" }).code == "bad_revision")
  assert(open({ head = base }).code == "empty")
  assert(#review.status().reviews == 0 and #api.nvim_list_tabpages() == 1)
end)

test("leaves an intact review as it is", function()
  local tab, view = open_at_line_150()
  local layout = vim.fn.winlayout()
  vim.cmd("tabprevious")
  assert(open().action == "resumed")
  assert(api.nvim_get_current_tabpage() == tab)
  assert(vim.deep_equal({ layout, view }, { vim.fn.winlayout(), vim.fn.winsaveview() }))
end)

test("does nothing when the review is freshly opened or in front", function()
  open()
  assert(open().action == "opening")
  wait("the review", session)
  vim.wait(200)
  local wins = api.nvim_tabpage_list_wins(0)
  assert(open().action == "resumed")
  assert(vim.deep_equal(wins, api.nvim_tabpage_list_wins(0)) and review_tabs() == 1)
end)

test("goes back after gf", function()
  local tab, view = open_at_line_150()
  feed("gf")
  assert(api.nvim_get_current_tabpage() ~= tab and api.nvim_buf_get_name(0) == repo .. "/file.txt")
  feed("<Space>rr")
  assert(api.nvim_get_current_tabpage() == tab)
  assert_at_line_150(view)
end)

test("repairs a pane after :e, keeping the file's unsaved edits", function()
  local tab, view = open_at_line_150()
  vim.cmd.edit(repo .. "/other.txt")
  api.nvim_buf_set_lines(0, 0, 1, false, { "unsaved" })
  local buf = api.nvim_get_current_buf()
  assert(open().action == "repaired")
  assert_at_line_150(view)
  assert(api.nvim_get_current_tabpage() == tab and review_tabs() == 1)
  assert(vim.bo[buf].modified and api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "unsaved")
end)

test("reopens at the same place after :q in a pane", function()
  local _, view = open_at_line_150()
  vim.cmd.quit()
  vim.wait(200)
  assert(open().action == "reopened")
  assert_at_line_150(view)
  assert(#api.nvim_list_tabpages() == 2)
end)

test("reopens at the same place after q", function()
  local _, view = open_at_line_150()
  feed("q")
  vim.wait(200)
  assert(review_tabs() == 0)
  vim.cmd.Review()
  assert_at_line_150(view)
end)

test("reopens when another file replaced the explorer", function()
  local _, view = open_at_line_150()
  api.nvim_set_current_win(lifecycle.get_panel_view(api.nvim_get_current_tabpage()).split.winid)
  vim.cmd.edit(repo .. "/other.txt")
  assert(open().action == "reopened")
  assert_at_line_150(view)
  assert(review_tabs() == 1)
end)

test("keeps a tab the user took over after closing the review", function()
  local tab = open_at_line_150()
  vim.cmd.quit()
  vim.wait(200)
  vim.cmd.edit(repo .. "/other.txt")
  open()
  wait("the review", session)
  vim.wait(200)
  assert(api.nvim_tabpage_is_valid(tab))
end)

test("comes back to an added and a deleted file", function()
  open()
  wait("the review", session)
  for _, path in ipairs({ "new.txt", "gone.txt" }) do
    select_file(path)
    vim.wait(200)
    vim.cmd("tabprevious")
    assert(open().action == "resumed", path .. " did not count as intact")
    assert(shown(path))
  end
  select_file("new.txt")
  api.nvim_set_current_win(session().modified_win)
  api.nvim_win_set_cursor(0, { 3, 0 })
  feed("q")
  vim.wait(200)
  open()
  wait("new.txt line 3", function()
    return shown("new.txt") and api.nvim_win_get_cursor(0)[1] == 3
  end)
end)

test("comes back to the inline layout", function()
  open_at_line_150()
  feed("<Space>gt")
  wait("the inline layout", function()
    return session().layout == "inline"
  end)
  vim.cmd("tabprevious")
  assert(open().action == "resumed")
end)

test("updates to new commits at the same place and closes the old tab", function()
  local tab, view = open_at_line_150()
  assert(open({ head = newer }).action == "updated")
  wait("the new tab", function()
    return not api.nvim_tabpage_is_valid(tab)
  end)
  assert_at_line_150(view)
  assert(review_tabs() == 1 and lifecycle.get_panel_view(api.nvim_get_current_tabpage()).target_revision == newer)
end)

test("keeps the old tab while it holds an unsaved comment", function()
  local tab = open_at_line_150()
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].buftype, vim.bo[buf].bufhidden = "acwrite", "wipe"
  api.nvim_open_win(buf, true, { relative = "editor", row = 5, col = 5, width = 40, height = 5 })
  api.nvim_buf_set_lines(buf, 0, -1, false, { "half a comment" })
  local wins = #api.nvim_tabpage_list_wins(tab)
  open({ head = newer })
  wait("the warning", function()
    return heard("Kept the old review tab")
  end)
  assert(#api.nvim_tabpage_list_wins(tab) == wins)
  assert(api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "half a comment")
end)

test("adopts a diff opened with :CodeDiff and ignores other diffs", function()
  vim.cmd(("CodeDiff --repo %s %s %s"):format(repo, base, newer))
  wait("the other diff", session)
  local other = api.nvim_get_current_tabpage()
  vim.cmd(("CodeDiff --repo %s %s %s"):format(repo, base, head))
  wait("the diff", function()
    return review_tabs() == 2 and api.nvim_get_current_tabpage() ~= other
  end)
  local tab = api.nvim_get_current_tabpage()
  api.nvim_set_current_tabpage(other)
  assert(open().action == "resumed")
  assert(api.nvim_get_current_tabpage() == tab)
end)

test("reports failure when CodeDiff never opens, then can try again", function()
  local defer = vim.defer_fn
  vim.defer_fn = function(fn, ms)
    return defer(fn, ms == 10000 and 50 or ms)
  end
  api.nvim_create_user_command("CodeDiff", function() end, { nargs = "*", force = true })
  open()
  vim.wait(200)
  vim.defer_fn = defer
  vim.g.loaded_codediff = nil
  vim.cmd.runtime("plugin/codediff.lua")
  assert(heard("did not open"))
  open()
  wait("the review", session)
end)

test("asks the provider once, then resumes without it", function()
  local calls, resumed, done, ctx = 0, nil, nil, nil
  review.setup({
    provider = function(c, cb)
      calls, ctx, done = calls + 1, c, cb
    end,
  })
  api.nvim_create_autocmd("User", {
    pattern = "ReviewResumed",
    callback = function(ev)
      resumed = ev.data.id
    end,
  })
  feed("<Space>rr")
  feed("<Space>rr")
  assert(calls == 1 and heard("Still opening") and ctx.cwd == vim.fn.getcwd())
  done("no luck")
  assert(heard("no luck"))
  feed("<Space>rr")
  done()
  assert(calls == 2 and #review.status().reviews == 0)
  feed("<Space>rr")
  done(nil, { id = "r", repo = repo, base = base, head = head })
  wait("the review", session)
  assert(not resumed)
  feed("<Space>rr")
  assert(calls == 3 and resumed == "r")
end)

test("recovers when the provider throws", function()
  review.setup({
    provider = function()
      error("broken")
    end,
  })
  review.go()
  review.go()
  assert(heard("broken") and not heard("Still opening"))
end)

test("leaves a review that another Neovim has alone", function()
  local path = review.socket("theirs")
  local other = vim.system({ vim.v.progpath, "--headless", "-u", "NONE", "--listen", path })
  wait("the other Neovim", function()
    return vim.uv.fs_stat(path)
  end)
  assert(open({ id = "theirs" }).code == "elsewhere")
  assert(#review.status().reviews == 0 and #api.nvim_list_tabpages() == 1)
  other:kill("sigkill")
  other:wait()
  assert(open({ id = "theirs" }).action == "opened", "a dead Neovim's socket was in the way")
  assert(vim.uv.fs_stat(path).mode % 512 == tonumber("600", 8))
end)

test("refuses a socket directory that others can use", function()
  local dir = vim.fs.dirname(review.socket("x"))
  vim.uv.fs_chmod(dir, tonumber("755", 8))
  local res = open({ id = "exposed" })
  vim.uv.fs_chmod(dir, tonumber("700", 8))
  assert(res.code == "no_socket" and res.error:find("not a private directory"))
end)

test("serves nvim-review, going back only to a review it has", function()
  local tab = open_at_line_150()
  vim.cmd("tabprevious")
  assert(review.serve({ id = "unknown" }).code == "not_open")
  assert(api.nvim_get_current_tabpage() ~= tab)
  assert(review.serve({ id = "r" }).action == "resumed")
  assert(api.nvim_get_current_tabpage() == tab)
end)

vim.fn.delete(tmp, "rf")
io.stdout:write(failed == 0 and "All passed\n" or failed .. " failed\n")
os.exit(failed == 0 and 0 or 1)
