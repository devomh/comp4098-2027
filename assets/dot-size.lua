--[[
dot-size.lua -- a Graphviz figure at its own size (decision 0071).

Quarto draws a `{dot}` cell as an inline <svg> in a 7 x 5 inch box (672 x 480 px), whatever
the drawing's shape: a wide diagram is squeezed, a small one blown up, and blank space is left
above and below. This filter gives every Graphviz <svg> the size of its own drawing (its
viewBox, in points, at 96 px per inch) and lets it shrink to the column (max-width: 100%,
height: auto), so no page has to set fig-width and fig-height by hand.
A Graphviz drawing is told by its <g ... class="graph">; any other <svg> is left as it is.
]]

local function viewbox(svg)
  local w, h = svg:match('[vV]iew[bB]ox="%s*[%d.%-]+[%s,]+[%d.%-]+[%s,]+([%d.]+)[%s,]+([%d.]+)%s*"')
  return tonumber(w), tonumber(h)
end

local function resize(text)
  if not text:find('class="graph"', 1, true) then return nil end
  local changed = false
  local out = text:gsub('<svg%f[%s][^>]*>', function(tag)
    local w, h = viewbox(tag)
    if not w or w <= 0 or h <= 0 then return tag end
    local px_w, px_h = math.floor(w * 4 / 3 + 0.5), math.floor(h * 4 / 3 + 0.5)
    local new = tag:gsub('%swidth="[^"]*"', ''):gsub('%sheight="[^"]*"', ''):gsub('%sstyle="[^"]*"', '')
    changed = true
    local head = string.format('<svg width="%d" height="%d" style="max-width: 100%%; height: auto;"',
                               px_w, px_h)
    return (new:gsub('^<svg', function() return head end, 1))
  end)
  if changed then return out end
  return nil
end

function RawBlock(el)
  if el.format:match('html') then
    local out = resize(el.text)
    if out then return pandoc.RawBlock(el.format, out) end
  end
end

function RawInline(el)
  if el.format:match('html') then
    local out = resize(el.text)
    if out then return pandoc.RawInline(el.format, out) end
  end
end
