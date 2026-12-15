--[[
sql-exercise.lua: SQL exercises that run and are checked in the page (decisions 0066 item 6, 0069).

Master copy: _design/assets/sql-exercise.lua, with sql-exercise.js and sql-exercise.css beside it (see
_design/quarto_style_default.md §1). Edit the master copies and re-copy them into every course with
`course_config.py scaffold`; never edit a course's copy alone.

Source (_tools/sql_check.py checks it, in Chrome):

  ::: {.sql-data name=shop}              <- the tables a box starts from: written once on the page,
  ```sql                                    before the first box that uses them, and never shown
  CREATE TABLE customers (...);
  INSERT INTO customers VALUES (...);
  ```
  :::

  #### Exercise 2 (Basic)

  ::: {.sql-box engine=duckdb data=shop}     <- engine: duckdb or postgres; ordered=yes when the order
  ```sql                                        of the rows counts; no data= for an empty database
  SELECT name FROM customers             <- the starting text
  ```
  ```{.sql .wrong}                       <- a common error, which the check must refuse. It stays in
  SELECT name FROM customers WHERE email = NULL                        the source, not on the page
  ```
  :::

  ::: {.solucion}
  **Answer:** ...
  ```sql                                 <- the solution: the first ```sql block of the solution box
  SELECT name FROM customers WHERE email IS NULL                       that follows
  ```
  :::

A table design has, after the starting text, the statements to try on the student's tables, in order;
`says` ends the sentence the student reads ("It refuses a repeated email."), in the page's language. An
INSERT names its columns, so a table with them in another order is right too:

  ```{.sql .accepts says="a valid row"}
  INSERT INTO students (id, name, email) VALUES (1, 'Ana', 'ana@mail.example')
  ```
  ```{.sql .refuses says="a repeated email"}
  INSERT INTO students (id, name, email) VALUES (2, 'Eva', 'ana@mail.example')
  ```

Order: before exercise-blocks.lua, which takes the `.solucion` blocks apart. A page without a box gets
no script and no style; a page with one downloads the database when a student first presses a button.
Without JavaScript the starting text and the solution still show.
]]

local lang = "es"
local TITLE = { es = "Tu SQL", en = "Your SQL" }
local ENGINE = { duckdb = "DuckDB", postgres = "PostgreSQL" }

local function title()
  return lang:sub(1, 2) == "en" and TITLE.en or TITLE.es
end

local function warn(msg)
  io.stderr:write("WARNING (sql-exercise.lua): " .. msg .. "\n")
end

local function escape(s)
  return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

local data, solutions, waiting, count = {}, {}, nil, 0

-- First pass, in document order: each data block by its name, and each box's solution.
local function collect(div)
  if div.classes:includes("sql-data") then
    for _, b in ipairs(div.content) do
      if b.t == "CodeBlock" then data[div.attributes["name"] or ""] = b.text end
    end
  elseif div.classes:includes("sql-box") then
    count = count + 1
    waiting = count
  elseif waiting and div.classes:includes("solucion") and not div.attributes["title"] then
    div:walk({ CodeBlock = function(b)
      if waiting and b.classes:includes("sql") then
        solutions[waiting] = b.text
        waiting = nil
      end
    end })
  end
end

local built = 0

local function box(div)
  built = built + 1
  local engine = div.attributes["engine"] or ""
  local name = div.attributes["data"]
  local spec, tests, first = { solution = solutions[built] }, pandoc.List(), nil
  for _, b in ipairs(div.content) do
    if b.t == "CodeBlock" then
      local accepts = b.classes:includes("accepts")
      if accepts or b.classes:includes("refuses") then
        tests:insert({ accept = accepts, says = b.attributes["says"] or "", sql = b.text })
      elseif not first and not b.classes:includes("wrong") then
        first = b.text
      end
    end
  end
  if name then spec.data = data[name] end
  if #tests > 0 then spec.tests = tests end
  if not (ENGINE[engine] and first and spec.solution and (not name or spec.data)) then
    warn("box " .. built .. " is not complete: run _tools/sql_check.py on the page")
  end
  first = first or ""
  local _, breaks = first:gsub("\n", "")
  return pandoc.RawBlock("html", '<div class="sql-box" data-engine="' .. escape(engine) .. '" data-ordered="'
    .. (div.attributes["ordered"] == "yes" and "yes" or "no") .. '">\n<p class="sql-title">' .. title()
    .. '<span>' .. (ENGINE[engine] or "") .. '</span></p>\n<textarea rows="' .. math.max(breaks + 2, 4)
    .. '" aria-label="' .. title() .. '" spellcheck="false" autocomplete="off" autocapitalize="off">\n' .. escape(first)
    .. '</textarea>\n<script type="application/json">' .. pandoc.json.encode(spec):gsub("<", "\\u003c")
    .. '</script>\n</div>')
end

local function build(div)
  if div.classes:includes("sql-data") then return {} end
  if div.classes:includes("sql-box") then return box(div) end
end

local function sibling(name)
  local path
  if quarto and quarto.utils and quarto.utils.resolve_path then
    path = quarto.utils.resolve_path(name)
  else
    path = (PANDOC_SCRIPT_FILE and PANDOC_SCRIPT_FILE:match("^(.*)[/\\]") or ".") .. "/" .. name
  end
  local f = io.open(path, "r")
  if not f then
    warn("cannot read " .. path)
    return ""
  end
  local text = f:read("a")
  f:close()
  return text
end

local function Meta(meta)
  if meta.lang then lang = pandoc.utils.stringify(meta.lang) end
end

local function finish()
  if built > 0 and quarto and quarto.doc and quarto.doc.include_text then
    quarto.doc.include_text("in-header", "<style>\n" .. sibling("sql-exercise.css") .. "</style>")
    quarto.doc.include_text("after-body", "<script>\n" .. sibling("sql-exercise.js") .. "</script>")
  end
end

return { { Meta = Meta }, { traverse = "topdown", Div = collect }, { traverse = "topdown", Div = build },
         { Pandoc = finish } }
