-- `%%sql` cells coloured as SQL on the site (decision 0068).
--
-- A lab's SQL sits in a ```python block that starts with the notebook magic `%%sql` (decision 0067):
-- a ```sql block would never run (lint J2). The site then coloured it as Python: no keyword stood
-- out and `-- a comment` read as two minus signs. This filter changes the block's language to `sql`.
-- The text is untouched, so the page still shows the cell the student runs, and Colab is unaffected.
-- Plain `sql`, not the highlighter's `sqlpostgresql`: that one takes `name` and the aliases `a`, `c`
-- and `t` for keywords. `sql` misses only `TEXT` and `OFFSET` among the words the course uses.
--
-- Scope: code blocks of class `python` whose first line is `%%sql`, with or without a connection's
-- name after it. `%sql` lines inside a Python cell stay Python.
-- Order: after lab-figures.lua, which looks for class `python`.
--
-- Shared by all courses: edit this master copy, _design/assets/sql-cells.lua, and re-copy it into
-- each course's course/assets/ with `course_config.py scaffold` (see _design/quarto_style_default.md).

function CodeBlock(block)
  if not block.classes:includes("python") then
    return nil
  end
  local first = block.text:match("^[^\n]*")
  if first ~= "%%sql" and not first:match("^%%%%sql%s") then
    return nil
  end
  block.classes = block.classes:map(function(class)
    return class == "python" and "sql" or class
  end)
  return block
end
