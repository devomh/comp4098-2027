-- Inline math stays whole, with the punctuation around it (decision 0042).
--
-- Two line breaks came back in every lesson's visual check (L09-L11): KaTeX breaks inline math
-- after `=`, `+` or `-`, and a period or a closing parenthesis right after `$...$` wraps to the
-- next line on its own. This filter
--   - wraps each inline math with the punctuation that touches it, `($x$).` or `$A$,`, in a
--     `<span class="math-nowrap">`, so they break as one;
--   - adds a CSS rule: at desktop width (768 px and up) inline math never breaks inside. On a
--     phone KaTeX may still break it, so a long formula does not overflow the screen.
-- Display math, code and links are untouched.
--
-- Shared by all courses: edit this master copy, _design/assets/math-nowrap.lua, and re-copy it
-- into each course's course/assets/ with `course_config.py scaffold` (see
-- _design/quarto_style_default.md).

local CSS = [[
<style>
.math-nowrap { white-space: nowrap; }
.math-nowrap .katex { white-space: normal; }
@media (min-width: 768px) {
  .katex, .math-nowrap .katex { white-space: nowrap; }
}
</style>
]]

-- Punctuation that must not start or end a line beside the math. UTF-8 strings, matched as
-- whole prefixes or suffixes (not as a byte class).
local CLOSING = { ".", ",", ";", ":", "!", "?", ")", "]", "}", "%", "»", "”", "’", "…" }
local OPENING = { "(", "[", "¿", "¡", "«", "“", "‘" }

local used = false

local function take_prefix(text)
  local cut = 0
  local moved = true
  while moved do
    moved = false
    for _, p in ipairs(CLOSING) do
      if text:sub(cut + 1, cut + #p) == p then
        cut = cut + #p
        moved = true
        break
      end
    end
  end
  return text:sub(1, cut), text:sub(cut + 1)
end

local function take_suffix(text)
  local cut = #text
  local moved = true
  while moved do
    moved = false
    for _, p in ipairs(OPENING) do
      if cut >= #p and text:sub(cut - #p + 1, cut) == p then
        cut = cut - #p
        moved = true
        break
      end
    end
  end
  return text:sub(1, cut), text:sub(cut + 1)
end

local function is_inline_math(el)
  return el and el.t == "Math" and el.mathtype == "InlineMath"
end

function Inlines(inlines)
  local out = pandoc.Inlines({})
  local i = 1
  local n = #inlines
  while i <= n do
    local el = inlines[i]
    if is_inline_math(el) then
      local before, after = nil, nil
      -- an opening mark glued to the math: the end of the Str just written
      local last = out[#out]
      if last and last.t == "Str" then
        local keep, open = take_suffix(last.text)
        if open ~= "" then
          before = open
          if keep == "" then
            out:remove(#out)
          else
            out[#out] = pandoc.Str(keep)
          end
        end
      end
      -- a closing mark glued to the math: the start of the next Str
      local nxt = inlines[i + 1]
      local rest = nil
      if nxt and nxt.t == "Str" then
        local close, tail = take_prefix(nxt.text)
        if close ~= "" then
          after = close
          rest = tail
        end
      end
      if before or after then
        local content = pandoc.Inlines({})
        if before then content:insert(pandoc.Str(before)) end
        content:insert(el)
        if after then content:insert(pandoc.Str(after)) end
        out:insert(pandoc.Span(content, pandoc.Attr("", { "math-nowrap" })))
        if after then
          i = i + 1                          -- the next Str is consumed
          if rest ~= "" then out:insert(pandoc.Str(rest)) end
        end
      else
        out:insert(el)
      end
      used = true
    else
      out:insert(el)
    end
    i = i + 1
  end
  return out
end

function Pandoc(doc)
  if used and quarto and quarto.doc and quarto.doc.include_text then
    quarto.doc.include_text("in-header", CSS)
  end
  return nil
end

return { { Inlines = Inlines }, { Pandoc = Pandoc } }
