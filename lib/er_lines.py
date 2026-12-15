"""Draw an ER diagram from crow's foot lines, written as Mermaid writes them (decision 0071).

    from er_lines import er_diagram
    er_diagram(["PROFESSOR |o..o{ SECTION : teaches"])

A line is `LEFT <mark>..<mark> RIGHT : verb`. The left mark is one of  |o  ||  }o  }|
and the right one of  o|  ||  o{  |{ : the character next to a box is the maximum
(| one; } or { many), the inner one, next to the line's middle, is the minimum
(o zero; | one). `..` is a relationship, drawn dashed; `--` an identifying one, drawn
solid, and the entity across from its `||` end is weak (double border).

Attributes are optional, a list for each entity: "emp_id PK" is a key (underlined; on a
weak entity, its partial key), "/age" is derived (italic), "{phone}" multivalued and
"name (first, last)" composite are written as they are. The result is a graphviz.Graph:
a notebook cell that ends with it shows the diagram.
"""
import html
import re

import graphviz

# Graphviz draws an arrow's shapes from the box inward: the maximum, then the minimum.
_MAX = {"|": "tee", "}": "crow", "{": "crow"}
_MIN = {"o": "odot", "|": "tee"}
LEFT_MARKS = ("|o", "||", "}o", "}|")
RIGHT_MARKS = ("o|", "||", "o{", "|{")
_LINE = re.compile(r"^\s*(\w+)\s+(\S\S)(\.\.|--)(\S\S)\s+(\w+)\s*:\s*(.+?)\s*$")
HEADER = "#e8eef7"


def _arrow(mark, side):
    marks, other = (LEFT_MARKS, RIGHT_MARKS) if side == "left" else (RIGHT_MARKS, LEFT_MARKS)
    if mark not in marks:
        hint = ""
        if mark in other:
            hint = f" ('{mark}' is written on the {'right' if side == 'left' else 'left'} end)"
        raise ValueError(f"the {side} end's mark '{mark}' is not one of {' '.join(marks)}{hint}")
    outer, inner = (mark[0], mark[1]) if side == "left" else (mark[1], mark[0])
    return _MAX[outer] + _MIN[inner]


def parse(line):
    """One line -> dict(left, right, verb, tail, head, identifying, lmark, rmark)."""
    m = _LINE.match(line)
    if not m:
        raise ValueError(f"cannot read {line!r}: write ENTITY <mark>..<mark> ENTITY : verb")
    left, lmark, link, rmark, right, verb = m.groups()
    return {"left": left, "right": right, "verb": verb, "lmark": lmark, "rmark": rmark,
            "tail": _arrow(lmark, "left"), "head": _arrow(rmark, "right"),
            "identifying": link == "--"}


def _cell(attr, weak):
    key = attr.endswith(" PK")
    text = attr.removesuffix(" PK")
    derived = text.startswith("/")
    out = html.escape(text)
    if key:
        # &#160;: a plain space after </u> is dropped by Quarto's Graphviz (no xml:space="preserve")
        out = f"<u>{out}</u>" + ("&#160;(partial key)" if weak else "")
    if derived:
        out = f"<i>{out}</i>"
    return f'<tr><td align="left">{out}</td></tr>'


def box(name, attrs=(), weak=False):
    """The HTML label of one entity's box (a weak entity: a double border)."""
    rows = f'<tr><td bgcolor="{HEADER}"><b>{html.escape(name)}</b></td></tr>'
    rows += "".join(_cell(a, weak) for a in attrs)
    inner = f'<table border="1" cellborder="0" cellspacing="0" cellpadding="4">{rows}</table>'
    if weak:
        return f'<<table border="1" cellborder="0" cellspacing="2" cellpadding="0"><tr><td>{inner}</td></tr></table>>'
    return f"<{inner}>"


def er_diagram(lines, attributes=None, direction="LR", extra=()):
    """A diagram of crow's foot lines. `lines`: a list, or one text with a line each;
    `attributes`: {entity: [attribute, ...]}; `extra`: Graphviz statements for the layout,
    such as "{ rank=same; SECTION; COURSE; }"."""
    attributes = attributes or {}
    if isinstance(lines, str):
        lines = [s for s in lines.splitlines() if s.strip()]
    parsed = [parse(s) for s in lines]
    weak = set()
    for p in parsed:
        if p["identifying"] and (p["lmark"] == "||") != (p["rmark"] == "||"):
            weak.add(p["right"] if p["lmark"] == "||" else p["left"])
    g = graphviz.Graph(graph_attr={"rankdir": direction, "nodesep": "0.5", "ranksep": "0.9"},
                       node_attr={"shape": "plaintext", "fontname": "Helvetica", "fontsize": "11"},
                       edge_attr={"dir": "both", "fontname": "Helvetica", "fontsize": "10"})
    seen = []
    for p in parsed:
        for e in (p["left"], p["right"]):
            if e not in seen:
                seen.append(e)
                g.node(e, box(e, attributes.get(e, ()), e in weak))
        g.edge(p["left"], p["right"], label=f" {p['verb']} ", arrowtail=p["tail"],
               arrowhead=p["head"], style="solid" if p["identifying"] else "dashed")
    for statement in extra:
        g.body.append(f"\t{statement}\n")
    return g
