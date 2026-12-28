-- Go to the review: get back to the diff being reviewed from anywhere in this Neovim, or open one.
--
-- A review is the diff between two commits of a repo, shown by CodeDiff. A provider, set with
-- setup(), finds the review to open when there is none to resume.
--
-- The Neovim that has a review listens on a socket named after the review's id. The nvim-review
-- command uses it to find that Neovim.
local M = {}
local api = vim.api

local PROTOCOL = 1
local OPEN_TIMEOUT_MS = 10000
local RESTORE_TIMEOUT_MS = 3000

---@class review.Spec
---@field repo string directory inside the repo
---@field base string
---@field head string
---@field id? string identifies the review across new commits; defaults to the repo and commits

---@class review.Review: review.Spec
---@field tab? integer
---@field opening? table marks the :CodeDiff call that has not opened its tab yet
---@field pos? { side: "original"|"modified", path: string, view: table }

---@type fun(ctx: { cwd: string }, done: fun(err?: string, spec?: review.Spec))?
local provider
---@type table<string, review.Review>
local reviews = {}
local last_id
local looking_up = false
local waiting

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "Review" })
end

local function get_session(tab)
  return tab and api.nvim_tabpage_is_valid(tab) and require("codediff.ui.lifecycle").get_session(tab) or nil
end

local function explorer_of(session)
  return session.panel and session.panel.view
end

local function shows(tab, review)
  local session = get_session(tab)
  local explorer = session and explorer_of(session)
  return explorer
    and explorer.base_revision == review.base
    and explorer.target_revision == review.head
    and vim.uv.fs_realpath(session.git_root) == review.repo
end

local function find_tab(review)
  if shows(review.tab, review) then
    return review.tab
  end
  return vim.iter(api.nvim_list_tabpages()):find(function(tab)
    return shows(tab, review)
  end)
end

local function win_shows(win, bufs)
  return api.nvim_win_is_valid(win) and vim.list_contains(bufs, api.nvim_win_get_buf(win))
end

local function explorer_intact(explorer)
  return explorer.is_hidden or win_shows(explorer.split.winid, { explorer.bufnr })
end

-- The panes share one window in the inline layout, and added or deleted files have only one pane.
local function panes_intact(session)
  local bufs = { session.original_bufnr, session.modified_bufnr }
  local wins = vim.tbl_values({ session.original_win, session.modified_win })
  return #wins > 0 and vim.iter(wins):all(function(win)
    return win_shows(win, bufs)
  end)
end

local function changed_file(explorer, path)
  for group, files in pairs(explorer.status_result or {}) do
    for _, file in ipairs(files) do
      if file.path == path then
        return vim.tbl_extend("force", { group = group, git_root = explorer.git_root }, file)
      end
    end
  end
end

local function remember_position()
  local tab, win = api.nvim_get_current_tabpage(), api.nvim_get_current_win()
  for _, review in pairs(reviews) do
    local session = review.tab == tab and get_session(tab)
    local selection = session and explorer_of(session) and explorer_of(session).current_selection
    if selection then
      for _, side in ipairs({ "modified", "original" }) do
        if win == session[side .. "_win"] and win_shows(win, { session[side .. "_bufnr"] }) then
          -- Closing one pane moves the cursor to the other, which is not where the review was left.
          if panes_intact(session) or (review.pos and review.pos.side == side) then
            review.pos = { side = side, path = selection.path, view = vim.fn.winsaveview() }
          end
          break
        end
      end
    end
  end
end

--- Show the file the review was left on, and put the cursor back once it has loaded.
local function restore_position(review)
  local explorer = explorer_of(get_session(review.tab))
  local path = review.pos and review.pos.path or (explorer.current_selection or {}).path
  local file = path and changed_file(explorer, path)
  if not file then
    return false
  end
  explorer.on_file_select(file, { force = true, no_jump = true })

  local pos, tab, deadline = review.pos, review.tab, vim.uv.now() + RESTORE_TIMEOUT_MS
  local function place_cursor()
    local session = pos and tab == review.tab and get_session(tab)
    if not session then
      return
    end
    local win, buf, ref = session[pos.side .. "_win"], session[pos.side .. "_bufnr"], session[pos.side]
    local loaded = win
      and win_shows(win, { buf })
      and ref
      and vim.list_contains({ file.path, file.old_path }, ref.relative)
      and (api.nvim_buf_line_count(buf) > 1 or api.nvim_buf_get_lines(buf, 0, 1, false)[1] ~= "")
    if loaded then
      if api.nvim_get_current_tabpage() == tab then
        api.nvim_set_current_win(win)
      end
      api.nvim_win_call(win, function()
        vim.fn.winrestview(pos.view)
      end)
    elseif vim.uv.now() < deadline then
      vim.defer_fn(place_cursor, 30)
    end
  end
  vim.defer_fn(place_cursor, 30)
  return true
end

local function holds_unsaved_text(tab)
  return vim.iter(api.nvim_tabpage_list_wins(tab)):any(function(win)
    local buf = vim.bo[api.nvim_win_get_buf(win)]
    return buf.modified and (buf.buftype ~= "" or buf.bufhidden ~= "" or not vim.o.hidden)
  end)
end

-- Once CodeDiff has let go of a tab, files opened in it since make it an ordinary tab.
local function is_leftover(tab)
  return get_session(tab)
    or vim.iter(api.nvim_tabpage_list_wins(tab)):all(function(win)
      local buf = api.nvim_win_get_buf(win)
      local name = api.nvim_buf_get_name(buf)
      return vim.bo[buf].buftype ~= "" or name == "" or vim.startswith(name, "codediff://")
    end)
end

local function close_old_tab(tab)
  if not (tab and api.nvim_tabpage_is_valid(tab) and is_leftover(tab)) then
    return
  end
  local ok, err = false, "it has unsaved text"
  if not holds_unsaved_text(tab) then
    ok, err = pcall(vim.cmd.tabclose, api.nvim_tabpage_get_number(tab))
  end
  if not ok then
    notify("Kept the old review tab: " .. err, vim.log.levels.WARN)
  end
end

local function on_codediff_open(tab)
  for _, review in pairs(reviews) do
    if review.opening and shows(tab, review) then
      local old = review.tab
      review.tab, review.opening = tab, nil
      vim.schedule(function()
        close_old_tab(old)
        if get_session(tab) then
          api.nvim_set_current_tabpage(tab)
          restore_position(review)
        end
      end)
    end
  end
end

local function socket_dir()
  local uid = vim.uv.getuid()
  local run = vim.env.XDG_RUNTIME_DIR or ""
  run = run ~= "" and run or "/run/user/" .. uid
  local dir = vim.uv.fs_stat(run) and run .. "/nvim-review" or "/tmp/nvim-review-" .. uid
  vim.uv.fs_mkdir(dir, tonumber("700", 8))
  local stat = vim.uv.fs_lstat(dir)
  if not stat or stat.type ~= "directory" or stat.uid ~= uid or bit.band(stat.mode, tonumber("77", 8)) ~= 0 then
    error(dir .. " is not a private directory of yours", 0)
  end
  return dir
end

--- Connect to the Neovim that has the review, removing a socket left behind by one that died.
---@param id string
---@return integer? channel nil when no Neovim has the review
function M.connect(id)
  local path = M.socket(id)
  local ok, channel = pcall(vim.fn.sockconnect, "pipe", path, { rpc = true })
  if ok then
    return channel
  end
  if vim.uv.fs_stat(path) then
    if not channel:find("connection refused", 1, true) then
      error(("cannot connect to %s: %s"):format(path, channel), 0)
    end
    vim.uv.fs_unlink(path)
  end
end

---@param id string
---@return string path
function M.socket(id)
  return ("%s/%s.sock"):format(socket_dir(), vim.fn.sha256(id):sub(1, 32))
end

--- Listen as the Neovim that has the review. Returns false if another one does.
local function claim(id)
  local path = M.socket(id)
  if vim.list_contains(vim.fn.serverlist(), path) then
    return true
  end
  local channel = M.connect(id)
  if channel then
    vim.fn.chanclose(channel)
    return false
  end
  vim.fn.serverstart(path)
  vim.uv.fs_chmod(path, tonumber("600", 8))
  return true
end

local function git(repo, ...)
  local res = vim.system({ "git", "-C", repo, ... }, { text = true }):wait(5000)
  return res.code, vim.trim(res.stdout or "")
end

--- Check spec and return it with a full path and full commit hashes.
---@param spec review.Spec
---@return review.Spec? found, string? code, string? err
function M.check(spec)
  for _, key in ipairs({ "repo", "base", "head" }) do
    if type(spec[key]) ~= "string" or spec[key] == "" then
      return nil, "bad_spec", "missing " .. key
    end
  end
  local path = vim.fs.normalize(spec.repo)
  if not vim.uv.fs_stat(path) then
    return nil, "no_repo", path .. " does not exist"
  end
  local code, root = git(path, "rev-parse", "--show-toplevel")
  if code ~= 0 then
    return nil, "no_repo", path .. " is not in a git repo"
  end
  local found = { repo = vim.uv.fs_realpath(root) }
  for _, key in ipairs({ "base", "head" }) do
    code, found[key] = git(root, "rev-parse", "--verify", "--quiet", "--end-of-options", spec[key] .. "^{commit}")
    if code ~= 0 then
      return nil, "bad_revision", ("%s has no commit %s"):format(root, spec[key])
    end
  end
  if git(root, "diff", "--quiet", "--no-ext-diff", found.base, found.head) == 0 then
    return nil, "empty", ("no changes between %s and %s"):format(spec.base, spec.head)
  end
  found.id = spec.id or table.concat({ found.repo, found.base, found.head }, "\n")
  return found
end

--- Open a review, or go back to it when this Neovim already has it.
---@param spec review.Spec
---@return { ok: boolean, action?: "opened"|"opening"|"resumed"|"repaired"|"reopened"|"updated", code?: string, error?: string }
function M.open(spec)
  local found, code, err = M.check(spec)
  if not found then
    return { ok = false, code = code, error = err }
  end
  local ok, mine = pcall(claim, found.id)
  if not ok then
    return { ok = false, code = "no_socket", error = mine }
  elseif not mine then
    return { ok = false, code = "elsewhere", error = "This review is open in another Vim" }
  end
  local known = reviews[found.id]
  local review = known or {}
  local updated = known and (known.base ~= found.base or known.head ~= found.head or known.repo ~= found.repo)
  if updated then
    review.opening = nil
  end
  for key, value in pairs(found) do
    review[key] = value
  end
  reviews[found.id], last_id = review, found.id
  vim.cmd.stopinsert()

  local tab = find_tab(review)
  local session = get_session(tab)
  if session and explorer_intact(explorer_of(session)) then
    review.tab, review.opening = tab, nil
    if api.nvim_get_current_tabpage() ~= tab then
      api.nvim_set_current_tabpage(tab)
    end
    if panes_intact(session) then
      return { ok = true, action = updated and "updated" or "resumed" }
    end
    if restore_position(review) then
      return { ok = true, action = "repaired" }
    end
  end

  if review.opening then
    return { ok = true, action = "opening" }
  end
  local opening = {}
  review.opening = opening
  vim.cmd(("CodeDiff --repo %s %s %s"):format(vim.fn.fnameescape(review.repo), review.base, review.head))
  vim.defer_fn(function()
    if review.opening == opening then
      review.opening = nil
      notify("CodeDiff did not open the review", vim.log.levels.ERROR)
    end
  end, OPEN_TIMEOUT_MS)
  return { ok = true, action = updated and "updated" or known and "reopened" or "opened" }
end

--- Open a review like open(), and show the reason if that fails.
---@param spec review.Spec
function M.show(spec)
  local res = M.open(spec)
  if not res.ok then
    notify(res.error, res.code == "empty" and vim.log.levels.INFO or vim.log.levels.ERROR)
  end
  return res
end

--- Go back to the last review, or ask the provider for one to open.
---
--- Going back fires `User ReviewResumed` with the review's id in `data.id`.
function M.go()
  if last_id then
    local res = M.open(reviews[last_id])
    if res.ok then
      api.nvim_exec_autocmds("User", { pattern = "ReviewResumed", modeline = false, data = { id = last_id } })
      return
    end
    -- The provider may know how to get a deleted repo back.
    if res.code ~= "no_repo" or not provider then
      notify(res.error, vim.log.levels.ERROR)
      return
    end
  end
  if not provider then
    notify("No review to resume, and no provider to find one")
    return
  end
  if looking_up then
    notify("Still opening the review")
    return
  end

  looking_up = true
  local ok, provider_err = pcall(provider, { cwd = vim.fn.getcwd() }, function(err, spec)
    looking_up = false
    if err then
      notify(err, vim.log.levels.WARN)
    elseif spec then
      M.show(spec)
    end
  end)
  if not ok then
    looking_up = false
    notify(tostring(provider_err), vim.log.levels.ERROR)
  end
end

local function at_prompt()
  return vim.fn.getcmdwintype() ~= "" or api.nvim_get_mode().mode:find("^[cr!]") ~= nil
end

--- Answer nvim-review: open spec, or go back to the review when spec has only an id.
---@param spec { id: string, repo?: string, base?: string, head?: string }
---@return { ok: boolean, action?: string, code?: string, error?: string } result, where the action
--- "waiting" means that it happens once the user has left a prompt or command line
function M.serve(spec)
  if not spec.repo and not reviews[spec.id] then
    return { ok = false, code = "not_open", error = "This Vim does not have the review" }
  end
  local function run()
    if spec.repo then
      return M.show(spec)
    end
    last_id = spec.id
    M.go()
    return { ok = true, action = "resumed" }
  end
  if not at_prompt() then
    return run()
  end
  waiting = run
  local function retry()
    if waiting ~= run then
      return
    elseif at_prompt() then
      vim.defer_fn(retry, 50)
    else
      waiting = nil
      run()
    end
  end
  vim.defer_fn(retry, 50)
  return { ok = true, action = "waiting" }
end

--- Describe this Neovim and its reviews as plain data.
function M.status()
  local list = {}
  for id, review in pairs(reviews) do
    list[#list + 1] = {
      id = id,
      repo = review.repo,
      base = review.base,
      head = review.head,
      open = find_tab(review) ~= nil,
    }
  end
  return {
    protocol = PROTOCOL,
    pid = vim.fn.getpid(),
    cwd = vim.fn.getcwd(),
    pane = vim.env.TMUX_PANE,
    tmux = vim.env.TMUX,
    mode = api.nvim_get_mode(),
    reviews = list,
  }
end

--- Set up `<leader>rr` and `:Review`. A later call can add the provider, which calls `done(err)`,
--- `done(nil, spec)`, or `done()` when there is nothing left to open.
---@param opts? { provider?: fun(ctx: { cwd: string }, done: fun(err?: string, spec?: review.Spec)) }
function M.setup(opts)
  provider = opts and opts.provider or provider
  vim.keymap.set("n", "<leader>rr", M.go, { desc = "Go to review" })
  api.nvim_create_user_command("Review", M.go, { desc = "Go to review" })

  local group = api.nvim_create_augroup("review", { clear = true })
  api.nvim_create_autocmd({ "WinEnter", "BufLeave", "WinLeave" }, { group = group, callback = remember_position })
  api.nvim_create_autocmd("User", {
    group = group,
    pattern = "CodeDiffOpen",
    callback = function(ev)
      on_codediff_open(ev.data.tabpage)
    end,
  })
end

return M
