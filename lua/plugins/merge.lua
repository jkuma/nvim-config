local ns = vim.api.nvim_create_namespace("conflicts")
-- open merge views, by tab
local views = {}
local center_hl = "DiffAdd:ConflictNone,DiffChange:ConflictNone,DiffText:ConflictNone"
-- where the incoming side of a conflict comes from: a merge, a rebase, a cherry-pick or a revert
local their_refs = { "MERGE_HEAD", "REBASE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD" }

-- a conflict marker is exactly 7 identical characters, then a space or the end of the line
local function marker(line)
  local char = line:sub(1, 1)
  if char:match("[<|=>]") and line:sub(1, 7) == char:rep(7) and line:sub(8, 8):match("^ ?$") then
    return char, vim.trim(line:sub(9))
  end
end

-- rows are 0-based; a block left unfinished is dropped, so that resolving it cannot eat the text around it
local function parse(lines)
  local blocks, block, part = {}, nil, nil
  for i, line in ipairs(lines) do
    local char, label = marker(line)
    if char == "<" then
      block = { start = i - 1, ours = {}, theirs = {}, ours_label = label }
      part = block.ours
    elseif block and char == "|" and part == block.ours then
      block.base_row, block.base = i - 1, {}
      part = block.base
    elseif block and char == "=" and part ~= block.theirs then
      block.sep, part = i - 1, block.theirs
    elseif block and char == ">" then
      if part == block.theirs then
        block.finish, block.theirs_label = i - 1, label
        table.insert(blocks, block)
      end
      block = nil
    elseif block then
      table.insert(part, line)
    end
  end
  return blocks
end

local function lines_of(buf)
  return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
end

local function text(lines)
  return #lines == 0 and "" or table.concat(lines, "\n") .. "\n"
end

-- words and single other characters, a character of several bytes kept whole
local function tokens(line)
  local out = {}
  for word, other in line:gmatch("([%w_\128-\255]*)([^%w_\128-\255]?)") do
    if word ~= "" then
      table.insert(out, word)
    end
    if other ~= "" then
      table.insert(out, other)
    end
  end
  return out
end

-- the byte columns of the part of a line that differs from another line, on whole words
local function changed_span(line, other)
  local a, b = tokens(line), tokens(other)
  local p, s = 0, 0
  while p < #a and p < #b and a[p + 1] == b[p + 1] do
    p = p + 1
  end
  while s < #a - p and s < #b - p and a[#a - s] == b[#b - s] do
    s = s + 1
  end
  local first = #table.concat(a, "", 1, p)
  return first, first + #table.concat(a, "", p + 1, #a - s)
end

local function set_colors()
  local function bg(name) return vim.api.nvim_get_hl(0, { name = name, link = false }).bg end
  vim.api.nvim_set_hl(0, "ConflictOurs", { bg = bg("DiffAdd") })
  vim.api.nvim_set_hl(0, "ConflictTheirs", { bg = bg("DiffText") })
  vim.api.nvim_set_hl(0, "ConflictBase", { bg = bg("DiffDelete") })
  vim.api.nvim_set_hl(0, "ConflictMarker", { bold = true })
  vim.api.nvim_set_hl(0, "ConflictWord", { bold = true, underline = true })
  vim.api.nvim_set_hl(0, "ConflictNone", {})
end

local function view_of(win)
  for _, view in pairs(views) do
    if vim.tbl_contains(view.wins, win) then
      return view
    end
  end
end

local function named(side, label)
  return label ~= "" and side .. " · " .. label or side
end

-- cut on the right when the pane is too narrow
local function set_title(win, caption)
  local bar = " " .. caption:gsub("%%", "%%%%") .. "%<"
  if vim.wo[win].winbar ~= bar then
    vim.wo[win].winbar = bar
  end
end

-- the file in the middle of a merge view, with the conflict under the cursor
local function center_title(view)
  local blocks, row = view.blocks or {}, vim.api.nvim_win_get_cursor(view.wins[2])[1] - 1
  local index = vim.iter(blocks):enumerate():find(function(_, b) return b.start <= row and row <= b.finish end)
  local count = index and ("conflict %d/%d"):format(index, #blocks) or ("%d conflicts"):format(#blocks)
  local name = vim.fs.basename(vim.api.nvim_buf_get_name(view.buf))
  set_title(view.wins[2], ("Result · %s · %s"):format(name, view.status or count))
end

local function refresh(buf)
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local lines = lines_of(buf)
  local blocks = parse(lines)
  local function paint(first, last, group)
    local opts = { end_row = last + 1, hl_group = group, hl_eol = true, strict = false }
    vim.api.nvim_buf_set_extmark(buf, ns, first, 0, opts)
  end
  local function label(row, caption)
    local opts = { end_row = row + 1, hl_group = "ConflictMarker", strict = false }
    opts.virt_text = { { "  " .. caption, "Comment" } }
    vim.api.nvim_buf_set_extmark(buf, ns, row, 0, opts)
  end
  local function word(row, line, other)
    local first, last = changed_span(line, other)
    if last > first then
      vim.api.nvim_buf_set_extmark(buf, ns, row, first, { end_col = last, hl_group = "ConflictWord", priority = 4200 })
    end
  end
  for _, block in ipairs(blocks) do
    paint(block.start, (block.base_row or block.sep) - 1, "ConflictOurs")
    label(block.start, named("ours", block.ours_label))
    if block.base_row then
      paint(block.base_row, block.sep - 1, "ConflictBase")
      label(block.base_row, "base")
    end
    paint(block.sep, block.finish, "ConflictTheirs")
    -- the keys to resolve the conflict, ahead of anything else shown at the end of its separator
    vim.api.nvim_buf_set_extmark(buf, ns, block.sep, #lines[block.sep + 1], {
      virt_text = { { "  Space m o ours · t theirs · b both · n none", "NonText" } },
      virt_text_pos = "inline",
    })
    label(block.finish, named("theirs", block.theirs_label))
    -- the words that differ in lines changed on both sides; large blocks are left as they are
    if #block.ours + #block.theirs <= 200 then
      local hunks = vim.text.diff(text(block.ours), text(block.theirs), { result_type = "indices" })
      for _, h in ipairs(hunks) do
        for i = 0, h[2] == h[4] and h[2] - 1 or -1 do
          word(block.start + h[1] + i, block.ours[h[1] + i], block.theirs[h[3] + i])
          word(block.sep + h[3] + i, block.theirs[h[3] + i], block.ours[h[1] + i])
        end
      end
    end
  end
  for _, view in pairs(views) do
    if view.buf == buf and vim.api.nvim_win_is_valid(view.wins[2]) then
      view.blocks = blocks
      center_title(view)
      vim.api.nvim_win_call(view.wins[2], vim.cmd.diffupdate)
    end
  end
end

local function watch(buf)
  vim.api.nvim_create_autocmd("TextChanged", {
    group = vim.api.nvim_create_augroup("conflicts" .. buf, {}),
    buffer = buf,
    callback = function() refresh(buf) end,
  })
  refresh(buf)
end

-- in a merge view, the actions work on the file, whichever pane the cursor is in
local function target()
  local view = view_of(vim.api.nvim_get_current_win())
  if view then
    return view.buf, view.wins[2]
  end
  return vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
end

local function keep(which)
  local buf, win = target()
  local row = vim.api.nvim_win_get_cursor(win)[1] - 1
  local block = vim.iter(parse(lines_of(buf))):find(function(b) return b.start <= row and row <= b.finish end)
  if not block then
    return vim.notify("No conflict under the cursor")
  end
  local lines = ({ ours = block.ours, theirs = block.theirs, none = {} })[which]
    or vim.list_extend(vim.list_extend({}, block.ours), block.theirs)
  vim.api.nvim_buf_set_lines(buf, block.start, block.finish + 1, false, lines)
  vim.api.nvim_win_set_cursor(win, { math.min(block.start + 1, vim.api.nvim_buf_line_count(buf)), 0 })
  watch(buf)
end

local function jump(dir)
  local buf, win = target()
  local blocks = parse(lines_of(buf))
  if #blocks == 0 then
    return vim.notify("No conflict")
  end
  local row, it = vim.api.nvim_win_get_cursor(win)[1] - 1, vim.iter(blocks):enumerate()
  local index = dir > 0 and it:find(function(_, b) return b.start > row end)
    or dir < 0 and it:rfind(function(_, b) return b.start < row end)
    or (dir > 0 and 1 or #blocks)
  vim.api.nvim_win_call(win, function() vim.cmd("normal! m'") end)
  vim.api.nvim_win_set_cursor(win, { blocks[index].start + 1, 0 })
  vim.notify(("Conflict %d/%d"):format(index, #blocks))
end

local function git(dir, args, separator)
  local result = vim.system(vim.list_extend({ "git", "--literal-pathspecs", "-C", dir }, args), { text = true }):wait()
  local lines = vim.split(result.stdout or "", separator or "\n", { plain = true })
  if lines[#lines] == "" then
    table.remove(lines)
  end
  return result.code, lines
end

-- the versions of a conflicted file: [1] common ancestor (none when both sides added the file), [2] ours, [3] theirs;
-- then the file mode of a side
local function stages(file)
  local shas, mode = {}, nil
  if file == "" then
    return shas
  end
  local code, lines = git(vim.fs.dirname(file), { "ls-files", "-u", "--", vim.fs.basename(file) })
  for _, line in ipairs(code == 0 and lines or {}) do
    local file_mode, sha, stage = line:match("^(%d+) (%x+) (%d)\t")
    if sha then
      shas[tonumber(stage)] = sha
      mode = file_mode
    end
  end
  return shas, mode
end

-- a conflict left without markers (binary file, link, or merging turned off): a side is taken whole
local function unmergeable(file, shas, mode)
  if mode == "120000" then
    return true
  end
  local dir = vim.fs.dirname(file)
  local _, attr = git(dir, { "check-attr", "merge", "--", vim.fs.basename(file) })
  if attr[1] and (attr[1]:match(": unset$") or attr[1]:match(": binary$")) then
    return true
  end
  return vim.iter({ shas[2], shas[3] }):any(function(sha)
    local blob = vim.system({ "git", "-C", dir, "cat-file", "blob", sha }):wait().stdout or ""
    return blob:sub(1, 8000):find("\0", 1, true) ~= nil
  end)
end

-- the conflicts again, with their common ancestor and the lines since the previous one
local function ancestor_blocks(file, shas)
  local args = { "merge-file", "-p", "--diff3", "--diff-algorithm=histogram", "--object-id", shas[2], shas[1], shas[3] }
  local code, lines = git(vim.fs.dirname(file), args)
  if code >= 128 then
    return {}
  end
  local blocks = parse(lines)
  for i, block in ipairs(blocks) do
    block.gap = i > 1 and vim.list_slice(lines, blocks[i - 1].finish + 2, block.start) or {}
  end
  return blocks
end

-- a list without its first k and last s items, and those items
local function split(list, k, s)
  return vim.list_slice(list, k + 1, #list - s), { vim.list_slice(list, 1, k), vim.list_slice(list, #list - s + 1) }
end

-- a block of the file may drop the lines both sides share at its ends, and join conflicts closer than 4 lines
local function context(ancestors, block, used)
  for i = 1, #ancestors do
    local run = { ours = {}, base = {}, theirs = {} }
    for j = i, #ancestors do
      if j > i and #ancestors[j].gap > 3 then
        break
      end
      for _, side in ipairs({ "ours", "base", "theirs" }) do
        vim.list_extend(run[side], j > i and ancestors[j].gap or {})
        vim.list_extend(run[side], ancestors[j][side] or {})
      end
      for k = 0, #run.ours - #block.ours do
        local s = #run.ours - #block.ours - k
        local ours, ours_ends = split(run.ours, k, s)
        local theirs, theirs_ends = split(run.theirs, k, s)
        local match = vim.deep_equal({ ours, theirs, ours_ends }, { block.ours, block.theirs, theirs_ends })
        if match and not used[i .. ":" .. j] then
          used[i .. ":" .. j] = true
          return run, k, s, j - i + 1
        end
      end
    end
  end
end

-- the changes from base to side, a change of n lines into n lines counting as n one-line changes
local function changes(base, side)
  local out = {}
  for _, h in ipairs(vim.text.diff(text(base), text(side), { result_type = "indices", algorithm = "histogram" })) do
    local a0 = h[2] == 0 and h[1] or h[1] - 1
    local b0 = h[4] == 0 and h[3] or h[3] - 1
    if h[2] == h[4] then
      for i = 0, h[2] - 1 do
        table.insert(out, { a0 = a0 + i, a1 = a0 + i + 1, lines = { side[b0 + i + 1] } })
      end
    else
      table.insert(out, { a0 = a0, a1 = a0 + h[2], lines = vim.list_slice(side, b0 + 1, b0 + h[4]) })
    end
  end
  return out
end

-- touching changes clash unless both replace lines and add none in common: an insertion next to the other
-- side's change is a real conflict
local function touching_clash(prev, h)
  local shared = vim.iter(h.lines):any(function(line) return vim.tbl_contains(prev.lines, line) end)
  return prev.a0 == prev.a1 or h.a0 == h.a1 or shared
end

-- base[a0 .. a1) with the changes applied
local function apply(base, a0, a1, hunks)
  local out, pos = {}, a0
  for _, h in ipairs(hunks) do
    vim.list_extend(out, base, pos + 1, h.a0)
    vim.list_extend(out, h.lines)
    pos = h.a1
  end
  return vim.list_extend(out, base, pos + 1, a1)
end

local function marker_line(char, label)
  return char:rep(7) .. (label ~= "" and " " .. label or "")
end

-- the base with the changes of both sides; only the changes that clash stay in conflict, as smaller blocks
local function merge_lines(base, ours, theirs, block)
  local hunks = {}
  for side, list in pairs({ ours = changes(base, ours), theirs = changes(base, theirs) }) do
    for _, h in ipairs(list) do
      h.side = side
      table.insert(hunks, h)
    end
  end
  table.sort(hunks, function(x, y) return x.a0 < y.a0 or x.a0 == y.a0 and x.a1 < y.a1 end)
  local groups = {}
  for _, h in ipairs(hunks) do
    local group = groups[#groups]
    local prev = group and group.hunks[#group.hunks]
    local function touches(p) return p.a1 == h.a0 and touching_clash(p, h) end
    if prev and prev.a0 == h.a0 and prev.a1 == h.a1 and vim.deep_equal(prev.lines, h.lines) then
      prev.side = "both"
    elseif group and (h.a0 < group.a1 or vim.iter(group.hunks):any(touches)) then
      table.insert(group.hunks, h)
      group.a1 = math.max(group.a1, h.a1)
    else
      table.insert(groups, { a0 = h.a0, a1 = h.a1, hunks = { h } })
    end
  end
  local out, pos = {}, 0
  for _, group in ipairs(groups) do
    local function version(side)
      local kept = vim.tbl_filter(function(h) return h.side == side or h.side == "both" end, group.hunks)
      return apply(base, group.a0, group.a1, kept)
    end
    local original, mine, other = vim.list_slice(base, group.a0 + 1, group.a1), version("ours"), version("theirs")
    vim.list_extend(out, base, pos + 1, group.a0)
    if vim.deep_equal(mine, other) or vim.deep_equal(other, original) then
      vim.list_extend(out, mine)
    elseif vim.deep_equal(mine, original) then
      vim.list_extend(out, other)
    else
      table.insert(out, marker_line("<", block.ours_label))
      vim.list_extend(out, mine)
      table.insert(out, "=======")
      vim.list_extend(out, other)
      table.insert(out, marker_line(">", block.theirs_label))
    end
    pos = group.a1
  end
  return vim.list_extend(out, base, pos + 1, #base)
end

-- the whole file merged along the syntax of its language (imports, fields, functions...), if no conflict is left
local function syntax_merge(file, shas)
  if vim.fn.executable("mergiraf") == 0 then
    return nil
  end
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  local versions = vim.tbl_map(function(stage)
    local path = vim.fs.joinpath(dir, tostring(stage))
    vim.fn.writefile(select(2, git(vim.fs.dirname(file), { "cat-file", "blob", shas[stage] })), path)
    return path
  end, { 1, 2, 3 })
  local out = vim.fs.joinpath(dir, "merged")
  local result = vim.system({ "mergiraf", "merge", versions[1], versions[2], versions[3], "-p", file, "-o", out }):wait()
  local merged = result.code == 0 and vim.fn.readfile(out) or nil
  vim.fn.delete(dir, "rf")
  return merged
end

-- whether the lines differ only inside the blocks
local function only_in(blocks, old, new)
  return vim.iter(vim.text.diff(text(old), text(new), { result_type = "indices" })):all(function(h)
    -- an insertion goes between lines h[1] and h[1] + 1
    local last = h[2] == 0 and h[1] + 1 or h[1] + h[2] - 1
    return vim.iter(blocks):any(function(b) return b.start < h[1] and last <= b.finish + 1 end)
  end)
end

local function auto_merge()
  local buf, win = target()
  local blocks = parse(lines_of(buf))
  if #blocks == 0 then
    return vim.notify("No conflict")
  end
  local file = vim.api.nvim_buf_get_name(buf)
  local shas = file ~= "" and stages(file) or {}
  local ancestors = shas[1] and shas[2] and shas[3] and ancestor_blocks(file, shas) or {}
  local used, edits, resolved, orphans, found = {}, {}, 0, 0, 0
  for _, block in ipairs(blocks) do
    local run, k, s, span = context(ancestors, block, used)
    found = found + (span or 0)
    if not run then
      run, k, s = { ours = block.ours, base = block.base, theirs = block.theirs }, 0, 0
    end
    local merged = vim.deep_equal(run.ours, run.theirs) and run.ours
      or run.base and merge_lines(run.base, run.ours, run.theirs, block)
    local middle, ends = split(merged or {}, k, s)
    local rest = parse(middle)
    local unchanged = #rest == 1 and #middle == #block.ours + #block.theirs + 3
      and vim.deep_equal({ rest[1].ours, rest[1].theirs }, { block.ours, block.theirs })
    -- the lines left out are already around the block in the file
    if merged and not unchanged and vim.deep_equal(ends, select(2, split(run.ours, k, s))) then
      table.insert(edits, 1, { block = block, lines = middle })
      resolved = resolved + (#rest == 0 and 1 or 0)
    elseif not run.base then
      orphans = orphans + 1
    end
  end
  -- only while every conflict is still in the file and nothing else changes, so that no edit made by hand is lost
  local merged = found > 0 and found == #ancestors and syntax_merge(file, shas)
  local elsewhere = merged and not only_in(blocks, lines_of(buf), merged)
  if merged and not elsewhere then
    local cursor = vim.api.nvim_win_get_cursor(win)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, merged)
    pcall(vim.api.nvim_win_set_cursor, win, cursor)
    watch(buf)
    return vim.notify(("All %d conflicts resolved by mergiraf: compare with both sides before staging"):format(#blocks))
  end
  for _, edit in ipairs(edits) do
    vim.api.nvim_buf_set_lines(buf, edit.block.start, edit.block.finish + 1, false, edit.lines)
  end
  local left = parse(lines_of(buf))
  if left[1] then
    vim.api.nvim_win_set_cursor(win, { left[1].start + 1, 0 })
  end
  watch(buf)
  local summary = "%d of %d conflicts resolved, %d reduced; %d left (%d without common version)"
  local skipped = elsewhere and "; mergiraf skipped, it changes other lines too" or ""
  vim.notify(summary:format(resolved, #blocks, #edits - resolved, #left, orphans) .. skipped)
end

-- how a conflicted file came to exist on one side only, if it does
local function one_sided(shas)
  if shas[2] and shas[3] then
    return nil
  elseif not shas[1] then
    return "added in " .. (shas[2] and "ours" or "theirs")
  end
  return "deleted " .. (shas[2] and "in theirs" or shas[3] and "in ours" or "on both sides")
end

local pick_side = "pick a side: Space m O / m T"
-- taking a side of a submodule would not change its checkout
local submodule = "submodule: resolve it with git"

-- the files still unmerged, with their conflicts (unsaved changes included)
local function conflicted_files()
  local root = vim.fs.root(0, ".git") or vim.fn.getcwd()
  local _, entries = git(root, { "ls-files", "-u", "-z" }, "\0")
  local files = {}
  -- one entry per version, the versions of a file in a row
  for _, entry in ipairs(entries) do
    local mode, sha, stage, path = entry:match("^(%d+) (%x+) (%d)\t(.+)$")
    if not (files[1] and files[#files].path == path) then
      local file = vim.fs.joinpath(root, path)
      local buf = vim.fn.bufnr(file)
      local ok, lines = pcall(vim.fn.readfile, file)
      local blocks = parse(buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) and lines_of(buf) or ok and lines or {})
      local lnum = blocks[1] and blocks[1].start + 1 or 1
      table.insert(files, { path = path, file = file, shas = {}, count = #blocks, lnum = lnum })
    end
    files[#files].shas[tonumber(stage)] = sha
    files[#files].mode = mode
  end
  for _, f in ipairs(files) do
    f.status = one_sided(f.shas)
      or f.mode == "160000" and submodule
      or f.count == 0 and unmergeable(f.file, f.shas, f.mode) and pick_side
      or nil
  end
  return files
end

-- in a window showing a file rather than a tool (tree, list, help...), next to the tools if there is none
local function show(buf)
  local wins = vim.list_extend({ vim.api.nvim_get_current_win() }, vim.api.nvim_tabpage_list_wins(0))
  local win = vim.iter(wins):find(function(w) return vim.bo[vim.api.nvim_win_get_buf(w)].buftype == "" end)
  if not win then
    return vim.cmd("botright vertical sbuffer " .. buf)
  end
  vim.api.nvim_set_current_win(win)
  vim.api.nvim_win_set_buf(win, buf)
end

local pick_file

-- the conflicted files left, once one is done
local function next_file()
  local files = conflicted_files()
  if #files > 0 then
    vim.schedule(function() pick_file(files) end)
  else
    vim.notify("Every conflicted file is resolved and staged: build and test before committing")
  end
end

-- a file left without conflict is done: saved, then marked as resolved, unless a marker is left in it
local function stage_resolved(buf)
  if not vim.api.nvim_buf_is_loaded(buf) then
    return false
  end
  local name = vim.fs.basename(vim.api.nvim_buf_get_name(buf))
  local markers = {}
  for _, line in ipairs(lines_of(buf)) do
    markers[marker(line) or ""] = true
  end
  local function refuse(reason)
    vim.notify(("%s is not staged: %s"):format(name, reason))
    return false
  end
  if markers["<"] or markers[">"] then
    return refuse("conflict markers are left in it")
  end
  -- such a line can also be the file's own text, a heading underline for example
  if markers["="] or markers["|"] then
    local question = ("%s still has a ======= or ||||||| line: stage it anyway?"):format(name)
    if vim.fn.confirm(question, "&Yes\n&No", 2) ~= 1 then
      return false
    end
  end
  vim.api.nvim_buf_call(buf, function() vim.cmd("silent! update") end)
  if vim.bo[buf].modified then
    return refuse("it could not be saved")
  end
  local code = git(vim.fs.dirname(vim.api.nvim_buf_get_name(buf)), { "add", "--", name })
  return code == 0 or refuse("it could not be added to the index")
end

-- carry on: once a file has no conflict left, closing its view lists the remaining ones
local function close_view(view, carry_on)
  if views[view.tab] ~= view then
    return
  end
  views[view.tab] = nil
  if not vim.api.nvim_tabpage_is_valid(view.tab) then
    return
  end
  local loaded = vim.api.nvim_buf_is_loaded(view.buf)
  -- the file stays open once the merge tab is gone
  if #vim.api.nvim_list_tabpages() == 1 then
    vim.cmd(loaded and "tab sbuffer " .. view.buf .. " | diffoff | setlocal winbar= winhighlight=" or "tabnew")
  end
  local current = vim.api.nvim_get_current_tabpage() == view.tab
  vim.cmd.tabclose(vim.api.nvim_tabpage_get_number(view.tab))
  if current and vim.api.nvim_tabpage_is_valid(view.origin) then
    vim.api.nvim_set_current_tabpage(view.origin)
  end
  if carry_on and loaded and not view.status and #parse(lines_of(view.buf)) == 0 and stage_resolved(view.buf) then
    next_file()
  end
end

-- the last commit that changed the file on a side, when that side is a commit
local function last_commit(file, refs)
  for _, ref in ipairs(refs) do
    local code, out = git(vim.fs.dirname(file), { "log", "-1", "--format=%h %s", ref, "--", vim.fs.basename(file) })
    if code == 0 and out[1] then
      return out[1]
    end
  end
end

local function open_view(buf)
  local view = view_of(vim.api.nvim_get_current_win())
  if view then
    return close_view(view, true)
  end
  buf = buf or vim.api.nvim_get_current_buf()
  local file = vim.api.nvim_buf_get_name(buf)
  local shas, mode = stages(file)
  if not next(shas) then
    return pick_file()
  end
  local sided = one_sided(shas)
  local origin = vim.api.nvim_get_current_tabpage()
  vim.cmd("tab sbuffer " .. buf)
  local center = vim.api.nvim_get_current_win()
  local blocks = parse(lines_of(buf))
  local status = sided or #blocks == 0 and unmergeable(file, shas, mode) and pick_side or nil
  local first = blocks[1] or { ours_label = "", theirs_label = "" }
  local function pane(stage, name, label, split_side, key, refs)
    local side = vim.api.nvim_create_buf(false, true)
    local lines = shas[stage] and select(2, git(vim.fs.dirname(file), { "cat-file", "blob", shas[stage] })) or {}
    vim.api.nvim_buf_set_lines(side, 0, -1, false, lines)
    vim.bo[side].bufhidden, vim.bo[side].modifiable, vim.bo[side].filetype = "wipe", false, vim.bo[buf].filetype
    vim.b[side].merge_pane = true
    pcall(vim.api.nvim_buf_set_name, side, ("merge://%s/%s"):format(name:lower(), vim.fn.fnamemodify(file, ":.")))
    local win = vim.api.nvim_open_win(side, false, { split = split_side, win = center })
    local parts = { named(name, shas[stage] and label or shas[1] and "deleted" or "absent") }
    -- a file only one side has is kept or deleted as a whole
    if sided then
      table.insert(parts, ("Space m %s %s the file"):format(key, shas[stage] and "keeps" or "deletes"))
    end
    local commit = last_commit(file, refs)
    -- some conflict labels already name the commit
    if commit and not label:find(commit:match("^%x+"), 1, true) then
      table.insert(parts, commit)
    end
    return win, table.concat(parts, " · ")
  end
  local ours, ours_title = pane(2, "Ours", first.ours_label, "left", "o", { "HEAD" })
  local theirs, theirs_title = pane(3, "Theirs", first.theirs_label, "right", "t", their_refs)
  vim.cmd("wincmd =")
  for _, win in ipairs({ ours, center, theirs }) do
    vim.api.nvim_win_call(win, function() vim.cmd("diffthis") end)
  end
  -- the sides show the changes, the file in the middle shows the conflict colours
  vim.wo[center].winhighlight = center_hl
  local tab = vim.api.nvim_get_current_tabpage()
  views[tab] = { tab = tab, origin = origin, buf = buf, wins = { ours, center, theirs }, status = status }
  set_title(ours, ours_title)
  set_title(theirs, theirs_title)
  center_title(views[tab])
  if not sided then
    watch(buf)
  end
  if blocks[1] then
    vim.api.nvim_win_set_cursor(center, { blocks[1].start + 1, 0 })
  end
end

-- a file only one side has: kept or deleted like the chosen side, and staged
local function keep_file(which)
  local buf = target()
  local file = vim.api.nvim_buf_get_name(buf)
  local shas = file ~= "" and #parse(lines_of(buf)) == 0 and stages(file) or {}
  if not (next(shas) and one_sided(shas)) then
    return false
  end
  local view = view_of(vim.api.nvim_get_current_win())
  if view then
    close_view(view)
  end
  if not shas[which == "ours" and 2 or 3] then
    if git(vim.fs.dirname(file), { "rm", "--quiet", "--", vim.fs.basename(file) }) ~= 0 then
      vim.notify(vim.fs.basename(file) .. " could not be deleted")
      return true
    end
    require("mini.bufremove").wipeout(buf, true)
  elseif not stage_resolved(buf) then
    return true
  end
  next_file()
  return true
end

-- the whole file as one side has it, without the other side's changes
local function take_file(which)
  if keep_file(which) then
    return
  end
  local buf, win = target()
  local file = vim.api.nvim_buf_get_name(buf)
  local shas, mode = stages(file)
  local sha = shas[which == "ours" and 2 or 3]
  if not sha then
    return vim.notify("Not a conflicted file")
  end
  -- copied as is and staged: there is nothing to edit
  if #parse(lines_of(buf)) == 0 and unmergeable(file, shas, mode) then
    local view = view_of(vim.api.nvim_get_current_win())
    if view then
      close_view(view)
    end
    if git(vim.fs.dirname(file), { "checkout", "--" .. which, "--", vim.fs.basename(file) }) ~= 0 then
      return vim.notify(vim.fs.basename(file) .. " could not be restored from " .. which)
    end
    vim.api.nvim_buf_call(buf, function() vim.cmd("edit!") end)
    if stage_resolved(buf) then
      next_file()
    end
    return
  end
  local cursor = vim.api.nvim_win_get_cursor(win)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, select(2, git(vim.fs.dirname(file), { "cat-file", "blob", sha })))
  pcall(vim.api.nvim_win_set_cursor, win, cursor)
  watch(buf)
end

pick_file = function(files)
  files = files or conflicted_files()
  if #files == 0 then
    return vim.notify("No conflicted file")
  end
  local actions, state = require("telescope.actions"), require("telescope.actions.state")
  local config = require("telescope.config")
  require("telescope.pickers")
    .new({}, {
      prompt_title = "Conflicted files",
      finder = require("telescope.finders").new_table({
        results = files,
        entry_maker = function(f)
          local status = f.status or f.count > 0 and ("%d conflicts"):format(f.count) or "resolved, to stage"
          return { value = f, ordinal = f.path, display = f.path .. "  " .. status, filename = f.file, lnum = f.lnum }
        end,
      }),
      sorter = config.values.generic_sorter({}),
      previewer = config.values.grep_previewer({}),
      attach_mappings = function(prompt_bufnr)
        actions.select_default:replace(function()
          local entry = state.get_selected_entry()
          actions.close(prompt_bufnr)
          if entry and entry.value.mode == "160000" then
            vim.notify(entry.value.path .. ": " .. submodule)
          elseif entry then
            local buf = vim.fn.bufadd(entry.filename)
            vim.bo[buf].buflisted = true
            open_view(buf)
          end
        end)
        return true
      end,
    })
    :find()
end

return {
  "nvim-telescope/telescope.nvim",
  init = function()
    set_colors()
    local group = vim.api.nvim_create_augroup("conflicts", {})
    vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = set_colors })
    vim.api.nvim_create_autocmd("BufReadPost", {
      group = group,
      callback = function(ev)
        local found = vim.api.nvim_buf_call(ev.buf, function() return vim.fn.search([[^<<<<<<<\( \|$\)]], "nw") end)
        if vim.bo[ev.buf].buftype == "" and found > 0 then
          watch(ev.buf)
        end
      end,
    })
    -- closing any pane closes the whole merge view
    vim.api.nvim_create_autocmd("WinClosed", {
      group = group,
      callback = function(ev)
        local view = view_of(tonumber(ev.match))
        if view then
          vim.schedule(function() close_view(view, true) end)
        end
      end,
    })
    vim.api.nvim_create_autocmd("CursorMoved", {
      group = group,
      callback = function()
        local view = view_of(vim.api.nvim_get_current_win())
        if view and vim.api.nvim_win_is_valid(view.wins[2]) and vim.api.nvim_buf_is_valid(view.buf) then
          center_title(view)
        end
      end,
    })
    -- another buffer opened in a pane leaves the merge view and shows up in the original tab
    vim.api.nvim_create_autocmd("BufWinEnter", {
      group = group,
      callback = function(ev)
        local win = vim.api.nvim_get_current_win()
        local view = view_of(win)
        if view and ev.buf ~= view.buf and not vim.b[ev.buf].merge_pane then
          vim.schedule(function()
            -- read once the jump that opened the buffer has placed the cursor
            local cursor = vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_cursor(win) or { 1, 0 }
            close_view(view)
            show(ev.buf)
            pcall(vim.api.nvim_win_set_cursor, 0, cursor)
          end)
        elseif not view and vim.wo[win].winhighlight == center_hl then
          -- a window showing the file again would take over the options it had in a closed view
          vim.wo[win].winbar, vim.wo[win].winhighlight = "", ""
        end
      end,
    })
  end,
  keys = {
    { "<leader>mm", open_view, desc = "Merge view" },
    { "<leader>mo", function() return keep_file("ours") or keep("ours") end, desc = "Keep ours" },
    { "<leader>mt", function() return keep_file("theirs") or keep("theirs") end, desc = "Keep theirs" },
    { "<leader>mO", function() take_file("ours") end, desc = "Take your whole file" },
    { "<leader>mT", function() take_file("theirs") end, desc = "Take their whole file" },
    { "<leader>mb", function() keep("both") end, desc = "Keep both" },
    { "<leader>mn", function() keep("none") end, desc = "Keep none" },
    { "<leader>mj", function() jump(1) end, desc = "Next conflict" },
    { "<leader>mk", function() jump(-1) end, desc = "Previous conflict" },
    { "<leader>ma", auto_merge, desc = "Resolve simple conflicts" },
  },
}

