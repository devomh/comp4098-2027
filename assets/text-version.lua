-- A text version of each page, beside its HTML: `<page>.md` in the site (decision 0090).
--
-- It runs in the HTML render, after Quarto has numbered the cross-references and rendered its own
-- blocks (`at: post-render` in `_quarto.yml`), and changes nothing of the page: it writes a second
-- file. A second output format was tried first and dropped: it needs Chrome for every `{dot}`
-- figure, loses a Mermaid figure's caption and number, and drops a `layout-ncol` block.
--
-- Kept: prose, headings, lists, tables, code blocks with their language, LaTeX, link targets (a
-- link to another page goes to that page's text version), a figure's caption and its long
-- description (`fig-alt`), a callout's title (in bold), a solution's summary line.
-- Dropped: raw HTML (the SQL boxes' wiring, the brain explorer's stage), images, a diagram's
-- source, the wrappers and attributes of divs, spans, headings and tables, and what the page
-- hides: Quarto's own hidden blocks hold the sidebar's and the navigation's words.
-- Quotes are written straight, and a no-break space ("Figure 1") as a space.

local WRITER = "commonmark+footnotes+pipe_tables+strikeout+tex_math_dollars"
local DESCRIPTION = { es = "Descripción de la figura", en = "Description of the figure" }

local function straight(s)
  return (s:gsub("‘", "'"):gsub("’", "'"):gsub("“", '"'):gsub("”", '"'):gsub("\u{00A0}", " "))
end

-- The long descriptions of the page's diagram cells (`{dot}`, `{mermaid}`), by label. Quarto
-- drops a cell's `fig-alt` before any filter sees it, so they are read from the source.
local function cell_descriptions(path)
  local found = {}
  local f = path and io.open(path, "r")
  if not f then return found end
  local inside, label, alt = false, nil, nil
  for line in f:lines() do
    if not inside then
      if line:match("^```+%s*{%a+") then inside, label, alt = true, nil, nil end
    elseif line:match("^```+%s*$") then
      inside = false
    else
      local key, value = line:match("^%S+|%s*([%w%-]+):%s*(.-)%s*$")
      if key == "label" then label = value end
      if key == "fig-alt" then alt = value:gsub('^"(.*)"$', "%1"):gsub('\\"', '"') end
      if label and alt then found[label], label, alt = alt, nil, nil end
    end
  end
  f:close()
  return found
end

local function described(label, alt)
  return pandoc.Para({ pandoc.Emph({ pandoc.Str(label .. ":") }), pandoc.Space(), pandoc.Str(straight(alt)) })
end

local function summary(html)
  local words = html:match("<summary[^>]*>(.-)</summary>")
  words = words and words:gsub("<[^>]+>", ""):gsub("^%s+", ""):gsub("%s+$", "")
  return (words and words ~= "") and words or nil
end

local function strip(label, cells)
  return {
    RawBlock = function(el)
      local words = el.format == "html" and summary(el.text)
      return words and pandoc.Para({ pandoc.Strong({ pandoc.Str(straight(words)) }) }) or {}
    end,
    RawInline = function(el)
      local words = el.format == "html" and summary(el.text)
      return words and pandoc.Strong({ pandoc.Str(straight(words)) }) or {}
    end,
    Str = function(el) return pandoc.Str(straight(el.text)) end,
    Quoted = function(el)
      local mark = pandoc.Str(el.quotetype == "DoubleQuote" and '"' or "'")
      local out = pandoc.Inlines({ mark })
      out:extend(el.content)
      out:insert(mark)
      return out
    end,
    Image = function(el)
      local out = pandoc.Inlines(el.caption)
      local alt = el.attributes["alt"] or el.attributes["fig-alt"]
      if alt and alt ~= "" and alt ~= pandoc.utils.stringify(el.caption) then
        if #out > 0 then out:insert(pandoc.Space()) end
        out:insert(pandoc.Emph({ pandoc.Str(label .. ":") }))
        out:insert(pandoc.Space())
        out:insert(pandoc.Str(straight(alt)))
      end
      return out
    end,
    Link = function(el)
      local target = el.target:gsub("^([^:#?]*)%.qmd", "%1.md")      -- another page: its text version
      if #el.content == 0 then return pandoc.Link({ pandoc.Str(target) }, target) end   -- a linked image: the address
      return pandoc.Link(el.content, target)
    end,
    CodeBlock = function(el) return pandoc.CodeBlock(el.text, pandoc.Attr("", { el.classes[1] })) end,
    Code = function(el) return pandoc.Code(el.text) end,
    Header = function(el) return pandoc.Header(el.level, el.content) end,
    Table = function(el)
      el.attr = pandoc.Attr()
      return el
    end,
    Span = function(el)
      if el.classes:includes("screen-reader-only") then return {} end      -- a callout's kind, said by its icon
      return el.content
    end,
    Div = function(el)
      if el.classes:includes("hidden") or el.identifier:match("^quarto%-navigation%-envelope")
          or el.identifier:match("^quarto%-meta%-markdown") then
        return {}                                                     -- not on the page: the site's navigation
      end
      if el.classes:includes("callout-title-container") then               -- a callout's title, as the page shows it
        return el.content:map(function(b)
          return (b.t == "Plain" or b.t == "Para") and pandoc.Para({ pandoc.Strong(b.content) }) or b
        end)
      end
      if cells[el.identifier] then table.insert(el.content, 1, described(label, cells[el.identifier])) end
      return el.content
    end,
  }
end

function Pandoc(doc)
  if not quarto.doc.is_format("html") then return nil end
  local site, page = quarto.project.output_directory, quarto.doc.project_output_file()
  if not site or not page or not page:match("%.html$") then return nil end       -- no site, no text version
  local lang = pandoc.utils.stringify(doc.meta.lang or "en"):sub(1, 2)
  local label = DESCRIPTION[lang] or DESCRIPTION.en
  local body = doc:walk(strip(label, cell_descriptions(quarto.doc.input_file)))
  if doc.meta.title then
    table.insert(body.blocks, 1, pandoc.Header(1, pandoc.Str(straight(pandoc.utils.stringify(doc.meta.title)))))
  end
  local text = pandoc.write(body, WRITER, pandoc.WriterOptions({ wrap_text = "wrap-none" }))
  local path = pandoc.path.join({ site, (page:gsub("%.html$", ".md")) })
  pandoc.system.make_directory(pandoc.path.directory(path), true)
  local out = assert(io.open(path, "w"))
  out:write(text, "\n")
  out:close()
  return nil
end
