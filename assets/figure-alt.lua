-- The long description of a diagram figure, on the page (decision 0091).
--
-- A `{dot}` or `{mermaid}` cell's `fig-alt` never reaches the built page: Quarto drops it before
-- any filter runs (an image's does reach it, as the image's `alt`). This filter reads each cell's
-- label and `fig-alt` from the page's source and puts the description on the figure's drawing, as
-- `role="img"` with `aria-label`. A screen reader then announces the drawing as one image with
-- that description, as it does an `<img alt>`, and does not read its labels one by one. The
-- caption stays what it was, the drawing's `aria-describedby`.
--
-- It runs after Quarto has rendered its figures (`at: post-render` in `_quarto.yml`) and before
-- `text-version.lua`, which reads the description from the same place.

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

function Pandoc(doc)
  if not quarto.doc.is_format("html") then return nil end
  local cells = cell_descriptions(quarto.doc.input_file)
  if next(cells) == nil then return nil end
  return doc:walk({
    Div = function(el)
      local alt = cells[el.identifier]
      if not alt then return nil end
      local done = false
      local out = el:walk({
        Div = function(inner)                       -- the drawing's own box: the one the caption describes
          if not done and inner.attributes["aria-describedby"] then
            inner.attributes["role"], inner.attributes["aria-label"], done = "img", alt, true
            return inner
          end
        end,
      })
      if not done then out.attributes["role"], out.attributes["aria-label"] = "img", alt end
      return out
    end,
  })
end
