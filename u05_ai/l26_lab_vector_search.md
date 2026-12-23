---
title: "Lab: Vector Similarity Search: Distances, Parts of a Text and a Vector Store"
unit: "V"
lesson: 26
type: lab
runtime: colab
tags: [vector search, distance, cosine similarity, parts of a text, metadata, LanceDB, filters, hit@k, approximate index, DuckDB]
difficulty: intermediate
duration: "80 mins"
---

# Lab: Vector Similarity Search: Distances, Parts of a Text and a Vector Store

**Goal:** compare vectors by their distance and by their cosine similarity, in NumPy and in DuckDB; cut the course's
24 pages into parts the model reads whole, each with its lesson and section, and embed them; keep the parts in a
LanceDB table and search it, with a filter on the metadata first or after; and measure what a search returns, pages
against parts on twenty questions, and an approximate index against exact search. This lab goes with the concept page
[Vector Similarity Search](l26_concept_vector_search.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. The Setup installs LanceDB, reads the pages and loads the model; Step 1 compares two measures of closeness, Step 2 cuts the pages into parts and embeds them, Step 3 keeps them in a vector store, Step 4 measures pages against parts on twenty questions, and Step 5 measures an approximate index; the two exercises of *Your Turn* look into the misses, then choose a search for four uses. In class: the Setup and Steps 1 to 5; afterwards: the two exercises of *Your Turn*. Each Step runs a given cell: predict its part (a) first, in a text cell, then run it, then write your part in a new cell.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u05_ai/l26_lab_vector_search.ipynb)

<!-- #region -->
**Start here:** run the install cell and the Setup first, at the start of class: they install LanceDB, read the 24
pages and load the model in about 20 seconds. Step 2 embeds the pages' parts for about two and a half minutes: start
it, then read "What each part keeps" (section 2 of the concept page) while it runs. Step 1 creates the table `pages` in DuckDB, so running it
a second time stops with an error that the table exists: to start over, run the Setup again, then the Steps in order.
<!-- #endregion -->

## Setup

The first cell installs LanceDB, the vector store of this lab, at a fixed version: Colab lacks it. It is alone in its
cell, so running the second cell again installs nothing.

The second cell is Lesson 25's Setup, with LanceDB added. The collection is the course's own pages, the concept pages
of Lessons 1 to 24, with `index.csv`, their catalog; in the course's folder they are in `data/pages`, and on Colab the
cell fetches them from the course's site into `/tmp/pages`. The model is
[Lesson 25](l25_concept_text_embeddings.qmd)'s, `all-MiniLM-L6-v2` at the same revision, and `page_vectors` is Lesson
25's search: one vector a page, one row a page, in the order of the lessons. `con` is a DuckDB database in memory, for
Step 1. The variable `LANCEDB_LOG` is set to `"error"` before LanceDB is imported, a precaution: it limits LanceDB's
engine, which keeps a log of its own, to reporting errors, so that the outputs below hold no notes from it.

```python
%pip install -q lancedb==0.42.1
```

```python
import math
import os
import re
import warnings
from pathlib import Path

os.environ["LANCEDB_LOG"] = "error"             # no notes from LanceDB's engine
import duckdb
import lancedb
import numpy as np
import pandas as pd
import requests
import transformers
from huggingface_hub.utils import disable_progress_bars
from huggingface_hub.utils import logging as hub_logging
from lancedb.index import IvfPq
from sentence_transformers import SentenceTransformer

transformers.logging.set_verbosity_error()      # no notes about long texts
transformers.logging.disable_progress_bar()
hub_logging.set_verbosity_error()               # no notes about the download
disable_progress_bars()
warnings.filterwarnings("ignore", category=UserWarning,
                        module="huggingface_hub.utils._auth")   # no token needed

FOLDER = Path("data/pages")                     # in the course's folder
URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u05_ai/data/pages"        # on Colab: the course's site

def fetch(name):
    """One file of the collection, from the course's site, into FOLDER."""
    reply = requests.get(f"{URL}/{name}", timeout=60)
    reply.raise_for_status()
    (FOLDER / name).write_bytes(reply.content)

if not FOLDER.exists():
    FOLDER = Path("/tmp/pages")
    FOLDER.mkdir(exist_ok=True)
    fetch("index.csv")
    for name in pd.read_csv(FOLDER / "index.csv")["file"]:
        fetch(name)
catalog = pd.read_csv(FOLDER / "index.csv")
texts = [(FOLDER / name).read_text(encoding="utf-8") for name in catalog["file"]]
print(f"{len(texts)} pages, {sum(len(t) for t in texts):,} characters")

MODEL = "sentence-transformers/all-MiniLM-L6-v2"
REVISION = "1110a243fdf4706b3f48f1d95db1a4f5529b4d41"   # Lesson 25's version
model = SentenceTransformer(MODEL, revision=REVISION, device="cpu")
page_vectors = model.encode(texts)              # Lesson 25's: one row a page
print("page vectors:", page_vectors.shape)
con = duckdb.connect()                          # a database in memory
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
24 pages, 838,596 characters
page vectors: (24, 384)
~~~
</details>

The same 24 pages as Lesson 25, with the same characters, and one vector of 384 numbers for each: the vectors Lesson
25 searched.
<!-- #endregion -->

## Step 1: Distance and cosine

Lesson 25 compared two vectors by their cosine similarity. This Step measures closeness a second way, by their
distance: the length of the difference of the two vectors. For vectors $\mathbf{a}$ and $\mathbf{b}$ of $d$ numbers,
$\|\mathbf{a} - \mathbf{b}\| = \sqrt{\sum_{i=1}^{d} (a_i - b_i)^2}$, 0 only for equal vectors
([section 1 of the concept page](l26_concept_vector_search.qmd#c1-distance)).

The given cell defines `cosine` and `distance`, and prints both from Lesson 25's toy vector a = (4, 3) to the other
four, b to e. Then it puts one question, "a replica set chooses a new primary", to the 24 page vectors: the three
pages nearest it by distance and by cosine, whether the two orders agree for all 24 pages, and Lesson 17's squared
distance beside $2 - 2\cos$. Last, it keeps the page vectors in a DuckDB table, `pages`, and asks DuckDB for the three
nearest with `array_distance`.

**(a)** Before you run it: will the 24 pages, ordered by their distance from the question, be in the same order as by
their cosine with it?

<!-- #region -->
*Your prediction for (a), in this text cell:*
<!-- #endregion -->

```python
def cosine(a, b):
    """The cosine similarity of two vectors (Lesson 25)."""
    return float(a @ b / (np.linalg.norm(a) * np.linalg.norm(b)))

def distance(a, b):
    """The Euclidean distance of two vectors: the length of a - b."""
    return float(np.linalg.norm(a - b))

a = np.array([4.0, 3.0])                        # Lesson 25's toy
toy = {"b": [3, 4], "c": [-3, 4], "d": [8, 6], "e": [-4, -3]}
for name, v in toy.items():
    v = np.array(v, dtype=float)
    print(name, round(distance(a, v), 2), round(cosine(a, v), 2))

q = model.encode("a replica set chooses a new primary")
far = np.linalg.norm(page_vectors - q, axis=1)  # one distance a page
near = page_vectors @ q                         # one cosine a page
print("by distance:", [int(i) + 1 for i in np.argsort(far, kind="stable")[:3]])
print("by cosine:  ", [int(i) + 1 for i in np.argsort(-near, kind="stable")[:3]])
same = np.argsort(far, kind="stable") == np.argsort(-near, kind="stable")
print("one order for all 24:", bool(same.all()))
print("Lesson 17: distance squared", round(float(far[16] ** 2), 3),
      "and 2 - 2 cos", round(float(2 - 2 * near[16]), 3))
pages = pd.DataFrame({"lesson": catalog["lesson"], "embedding": list(page_vectors)})
con.sql("""CREATE TABLE pages AS
           SELECT lesson, embedding::FLOAT[384] AS embedding FROM pages""")
print(con.execute("""
    SELECT lesson, round(array_distance(embedding, ?::FLOAT[384])::DOUBLE, 3) AS d
    FROM pages ORDER BY d LIMIT 3""", [q]).fetchall())
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
b 1.41 0.96
c 7.07 0.0
d 5.0 1.0
e 10.0 -1.0
by distance: [17, 8, 15]
by cosine:   [17, 8, 15]
one order for all 24: True
Lesson 17: distance squared 1.003 and 2 - 2 cos 1.003
[(17, 1.001), (8, 1.287), (15, 1.308)]
~~~
</details>

On the toy the two measures disagree. By distance, b is nearest a (1.41) and d second (5.0); by cosine, d comes first
(1.0: the same direction as a, twice as long) and b second (0.96). The distance counts the lengths of the vectors as
well as their directions; the cosine counts only the directions.

On the pages they agree, which answers (a): the same three pages, 17, 8 and 15, and one order for all 24. Every vector
the model makes has length 1, and for two vectors of length 1 the distance squared is $2 - 2\cos$: Lesson 17's line
gives 1.003 both ways. So a larger cosine is a smaller distance, and the two orders are one. DuckDB's `array_distance`
gives the distance itself, not its square, and finds the same three lessons, nearest first.
<!-- #endregion -->

### Your part: longer vectors, and the cosine in SQL

**(b)** Make `scaled`, each page vector times its lesson number, so that Lesson n's vector is n times longer:
`page_vectors * np.arange(1, 25)[:, None]`. Print the three lessons nearest the same question `q` by distance, and by
cosine, as the given cell does.

**(c)** Write one DuckDB query on the table `pages` that returns the three lessons nearest `q` by
`1 - array_cosine_distance`, rounded to three decimals, highest first. DuckDB's `array_cosine_distance` gives 1 minus
the cosine similarity, as LanceDB's `"cosine"` `_distance` will in Step 3, so `1 - array_cosine_distance` is the
similarity itself. Are they the given cell's three by distance?

```python
# scaled = page_vectors * ____
# far = np.array([distance(v, q) for v in ____])
# near = np.array([cosine(v, q) for v in ____])
# print("by distance:", [int(i) + 1 for i in np.argsort(far, kind="stable")[:3]])
# print("by cosine:  ", [int(i) + 1 for i in np.argsort(____, kind="stable")[:3]])
```

```python
# found = con.execute("""
#     SELECT lesson, round((1 - ____)::DOUBLE, 3) AS s
#     FROM pages ORDER BY ____ LIMIT 3""", [q]).fetchall()
# print(found)
# print("the given cell's three:", [n for n, _ in found] == [17, 8, 15])
```

<!-- #region -->
*Your answers, in this text cell:*

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
scaled = page_vectors * np.arange(1, 25)[:, None]   # Lesson n's n times longer
far = np.array([distance(v, q) for v in scaled])
near = np.array([cosine(v, q) for v in scaled])
print("by distance:", [int(i) + 1 for i in np.argsort(far, kind="stable")[:3]])
print("by cosine:  ", [int(i) + 1 for i in np.argsort(-near, kind="stable")[:3]])

found = con.execute("""
    SELECT lesson,
           round((1 - array_cosine_distance(
               embedding, ?::FLOAT[384]))::DOUBLE, 3) AS s
    FROM pages ORDER BY s DESC, lesson LIMIT 3""", [q]).fetchall()
print(found)
print("the given cell's three:", [n for n, _ in found] == [17, 8, 15])
~~~

~~~text
by distance: [1, 2, 3]
by cosine:   [17, 8, 15]
[(17, 0.499), (8, 0.172), (15, 0.144)]
the given cell's three: True
~~~
</details>

**(b)** Multiplying a vector by a positive number leaves its cosine with any vector unchanged, so the order by cosine
is still 17, 8, 15. The distance now counts the lengths: `q` has length 1, and the three shortest vectors, Lessons 1,
2 and 3, of lengths 1, 2 and 3, are now the nearest it. **(c)** `1 - array_cosine_distance` is the cosine similarity,
and its three lessons are the given cell's three by distance, in the same order: 17, 8 and 15.
<!-- #endregion -->

## Step 2: Parts of the pages

Lesson 25's search had one vector a page, and the model read only the start of each page. This Step cuts every page
into parts the model reads whole ([section 2 of the concept page](l26_concept_vector_search.qmd#c2-parts)).
`parts_of` splits a page into sections, each a heading and the text under it, and cuts a section longer than `size`
word pieces (254 by default) into the fewest parts of at most `size` pieces, of nearly equal size. For a section of
$p$ word pieces cut at size $s$, that is $n = \lceil p / s \rceil$ parts of at most $\lceil p / n \rceil$ pieces,
rounded up (`math.ceil`). `re.split` cuts the page at each line break followed by a heading (`##` or more), a blank
line and a line that does not start with `#`; the `(?=...)` only looks at what follows, without taking it, so each
heading stays at the start of its section, and a heading with only a subheading under it starts no section of its own,
as on the concept page. Each part keeps its lesson and its section's heading, its metadata. `table_of_parts` does it
for the 24 pages, one row a part, and the cell then measures the parts.

**(a)** Before you run it: what is the most word pieces in one part, the model's marks included? And about what share
of the pages' characters do the parts hold?

<!-- #region -->
*Your prediction for (a), in this text cell:*
<!-- #endregion -->

```python
def parts_of(text, size=254):
    """A page cut into parts the model reads whole: each section (a heading
    and the text under it) cut into parts of at most `size` word pieces."""
    found = []
    for section in re.split(r"\n(?=##+ [^\n]*\n\n[^#])", text):
        heading = section.split("\n")[0].lstrip("# ")
        spans = model.tokenizer(section, add_special_tokens=False,
                                return_offsets_mapping=True)["offset_mapping"]
        n = math.ceil(len(spans) / size)        # parts in this section
        step = math.ceil(len(spans) / n)        # word pieces a part, at most
        for i in range(0, len(spans), step):
            last = min(i + step, len(spans)) - 1
            found.append((heading, section[spans[i][0]:spans[last][1]]))
    return found

def table_of_parts(size=254):
    """Every page's parts, one row a part, with its lesson and section."""
    rows = [(lesson, heading, part)
            for lesson, text in zip(catalog["lesson"], texts)
            for heading, part in parts_of(text, size)]
    return pd.DataFrame(rows, columns=["lesson", "section", "text"])

parts = table_of_parts()
sizes = [len(model.tokenizer(t)["input_ids"]) for t in parts["text"]]
print(f"{len(parts):,} parts, at most {max(sizes)} word pieces with the marks")
total = sum(len(t) for t in texts)
print(f"characters: {parts['text'].str.len().sum():,} of {total:,}")
old = parts[(parts["lesson"] == 21) & (parts["section"] == "An old answer")]
print("Lesson 21, An old answer:", [len(model.tokenizer(
    t, add_special_tokens=False)["input_ids"]) for t in old["text"]])
kept = parts.groupby("lesson")["text"].agg("".join)   # each page's parts, joined
print("only white space left out:", all(
    re.sub(r"\s", "", kept[n]) == re.sub(r"\s", "", t)
    for n, t in zip(catalog["lesson"], texts)))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
1,201 parts, at most 256 word pieces with the marks
characters: 837,146 of 838,596
Lesson 21, An old answer: [237, 237, 237, 234]
only white space left out: True
~~~
</details>

The 24 pages became 1,201 parts. The model adds two marks of its own to every text, one at each end, so 254 word
pieces of text are 256 with the marks: the most in any part, and the most the model reads. The model reads every part
whole. Together the parts hold 837,146 of the 838,596 characters, 99.8%, where Lesson 25's one vector a page read
2.7% of them; the last line shows that what was left out is white space only. Lesson 21's section "An old answer" has
945 word pieces: $\lceil 945 / 254 \rceil = 4$ parts of at most $\lceil 945 / 4 \rceil = 237$, which are 237, 237,
237 and 234.
<!-- #endregion -->

The next cell embeds the 1,201 parts, one vector each, in about two and a half minutes: start it, and read "What each
part keeps" ([section 2 of the concept page](l26_concept_vector_search.qmd#c2-metadata)) while it runs. `nearest_parts` is Lesson
25's search, on the parts: it returns the k parts nearest a question, each with its lesson, its section and its
similarity, two decimals.

```python
vectors = model.encode(parts["text"].tolist())  # about two and a half minutes
print(vectors.shape)

def nearest_parts(question, k=3):
    """The k parts nearest the question: lesson, section, similarity."""
    scores = vectors @ model.encode(question)
    best = np.argsort(-scores, kind="stable")[:k]
    return [(int(parts["lesson"][i]), parts["section"][i],
             round(float(scores[i]), 2)) for i in best]

for found in nearest_parts("the last seat"):
    print(found)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
(1201, 384)
(17, 'An election by majority', 0.45)
(3, 'A many with a limit', 0.4)
(17, 'A server alone', 0.38)
~~~
</details>

One vector of 384 numbers for each part. An answer is now a section of a page, by its lesson and its heading: for
"the last seat", Lesson 17's "An election by majority" first, at a similarity of 0.45, then a section of Lesson 3 and
another of Lesson 17.
<!-- #endregion -->

### Your part: parts a lesson, and the last seat

**(b)** Make `counts`, the number of parts of each lesson. Print the lesson with the fewest parts and the one with the
most, each with its number, and Lesson 8's section with the most parts, with its number.

**(c)** Print `nearest_parts("two students want the last seat")`, one part a line, and below it Lesson 25's three
nearest pages for the same question (with `page_vectors`, as the given cell of Step 1 does).

```python
# counts = parts.groupby(____).size()
# print("fewest:", counts.idxmin(), counts[counts.idxmin()])
# print("most:", ____)
# in_8 = parts[parts["lesson"] == 8].groupby("section").size()
# print("Lesson 8:", ____)
```

```python
# question = "two students want the last seat"
# for found in nearest_parts(question):
#     print(found)
# scores = page_vectors @ ____
# print("pages:", [int(i) + 1 for i in np.argsort(____, kind="stable")[:3]])
```

<!-- #region -->
*Your answers, in this text cell:*

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
counts = parts.groupby("lesson").size()
print("fewest:", counts.idxmin(), counts[counts.idxmin()])
print("most:", counts.idxmax(), counts[counts.idxmax()])
in_8 = parts[parts["lesson"] == 8].groupby("section").size()
print("Lesson 8:", in_8.idxmax(), in_8[in_8.idxmax()])

question = "two students want the last seat"
for found in nearest_parts(question):
    print(found)
scores = page_vectors @ model.encode(question)
print("pages:", [int(i) + 1 for i in np.argsort(-scores, kind="stable")[:3]])
~~~

~~~text
fewest: 1 36
most: 20 65
Lesson 8: Adding rows: INSERT 5
(3, 'A many with a limit', 0.61)
(8, 'A frequent question', 0.45)
(23, '1. Three jobs in one function', 0.45)
pages: [11, 13, 6]
~~~
</details>

**(b)** Lesson 1 has the fewest parts, 36, and Lesson 20 the most, 65; Lesson 8's section with the most parts is
"Adding rows: INSERT", with 5. **(c)** The parts name sections: the second is Lesson 8's "A frequent question", in the
lesson whose section "The race for the last seat" this question is about. The pages are Lessons 11, 13 and 6, none of
them Lesson 8: a page vector was made from the start of its page, and Lesson 8's race is further down. A part points
to a section, a page vector to a page's start.
<!-- #endregion -->

## Step 3: A vector store

A vector store keeps vectors with their text and metadata, and answers similarity searches
([section 3 of the concept page](l26_concept_vector_search.qmd#c3-store)). LanceDB runs inside this program, as
DuckDB does, and keeps each table in a folder on disk, here `/tmp/lessons`.
`table.search(v).distance_type(kind).limit(k)` returns the k rows nearest `v`, with a column `_distance`, smaller for
nearer rows: with `"l2"` it is the squared distance, with `"cosine"` 1 minus the cosine similarity.

The given cell stores `parts`, with a column `vector`, as the table `parts`. It searches it for "the last seat" with
each distance type, three rows each; then runs a filter on the metadata, `lesson >= 21`, first and then after a search
of five ([the filter, first or after](l26_concept_vector_search.qmd#c3-filter)); and last, opens the table again from
its folder.

**(a)** Before you run it: Step 2 found Lesson 17's "An election by majority" at a similarity of 0.45. What cosine
`_distance` will LanceDB give it? And of the five parts nearest "the last seat", how many will the filter after the
search leave?

<!-- #region -->
*Your prediction for (a), in this text cell:*
<!-- #endregion -->

```python
db = lancedb.connect("/tmp/lessons")            # a folder on disk
table = db.create_table("parts", parts.assign(vector=list(vectors)),
                        mode="overwrite")
q = model.encode("the last seat")
shown = ["lesson", "section", "_distance"]
for kind in ("l2", "cosine"):
    found = table.search(q).distance_type(kind).limit(3).to_pandas()
    print(kind, found[shown].round(2).to_string(index=False), sep="\n")
for first in (True, False):
    found = (table.search(q).distance_type("cosine").limit(5)
             .where("lesson >= 21", prefilter=first).to_pandas())
    print("filter first:" if first else "filter after:", found["lesson"].tolist())
again = lancedb.connect("/tmp/lessons").open_table("parts")
print("opened again:", again.count_rows(), "rows")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
l2
 lesson                 section  _distance
     17 An election by majority       1.11
      3     A many with a limit       1.21
     17          A server alone       1.24
cosine
 lesson                 section  _distance
     17 An election by majority       0.55
      3     A many with a limit       0.60
     17          A server alone       0.62
filter first: [21, 21, 21, 21, 23]
filter after: [21, 21]
opened again: 1201 rows
~~~
</details>

Both distance types give Step 2's three parts in Step 2's order. With `"cosine"`, the first part's `_distance` is 0.55,
1 minus Step 2's 0.45; with `"l2"` it is 1.11, twice the cosine `_distance` to rounding, since for vectors of length 1
the squared distance is $2 - 2\cos$. In both, smaller is nearer. The filter first takes the five nearest among the
parts of Lessons 21 to 24, and returns five rows; the filter after takes the five nearest of all the parts and keeps
those of Lessons 21 to 24: two. The table is in its folder, not in a Python variable: opened again, it has its 1,201
rows.
<!-- #endregion -->

### Your part: a search function, and a filter that finds nothing

**(b)** Write `search(question, k=3, where=None)`: the k parts nearest the question with `distance_type("cosine")`,
the filter `where` first when one is given, returned as a list of (lesson, section, similarity), the similarity
being 1 minus `_distance`, rounded to two decimals. Print `search("two students want the last seat")`, one part a
line, and compare it with Step 2 (c).

**(c)** Print the lessons of `search("a copy of the data on another server", 5, "lesson >= 21")`, then of the same
search with the filter after (`prefilter=False`), then of the five nearest with no filter. Why does the filter after
give what it gives?

```python
# def search(question, k=3, where=None):
#     """The k parts nearest the question: lesson, section, similarity."""
#     found = table.search(model.encode(question)).distance_type(____).limit(k)
#     if where is not None:
#         found = found.where(where, prefilter=____)
#     found = found.to_pandas()
#     return [(int(n), s, round(1 - float(d), 2))
#             for n, s, d in zip(found["lesson"], found["section"], ____)]
#
# for found in search("two students want the last seat"):
#     print(found)
```

```python
# question = "a copy of the data on another server"
# print("filter first:", [n for n, _, _ in search(question, 5, ____)])
# found = (table.search(model.encode(question)).distance_type("cosine").limit(5)
#          .where("lesson >= 21", prefilter=____).to_pandas())
# print("filter after:", found["lesson"].tolist())
# print("no filter:", ____)
```

<!-- #region -->
*Your answers, in this text cell:*

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
def search(question, k=3, where=None):
    """The k parts nearest the question: lesson, section, similarity."""
    found = table.search(model.encode(question)).distance_type("cosine").limit(k)
    if where is not None:
        found = found.where(where, prefilter=True)
    found = found.to_pandas()
    return [(int(n), s, round(1 - float(d), 2))
            for n, s, d in zip(found["lesson"], found["section"],
                               found["_distance"])]

for found in search("two students want the last seat"):
    print(found)

question = "a copy of the data on another server"
print("filter first:", [n for n, _, _ in search(question, 5, "lesson >= 21")])
found = (table.search(model.encode(question)).distance_type("cosine").limit(5)
         .where("lesson >= 21", prefilter=False).to_pandas())
print("filter after:", found["lesson"].tolist())
print("no filter:", [n for n, _, _ in search(question, 5)])
~~~

~~~text
(3, 'A many with a limit', 0.61)
(8, 'A frequent question', 0.45)
(23, '1. Three jobs in one function', 0.45)
filter first: [22, 23, 21, 22, 23]
filter after: []
no filter: [17, 17, 7, 1, 17]
~~~
</details>

**(b)** The same three parts as Step 2 (c), with the same similarities: 1 minus LanceDB's cosine `_distance` is the
similarity `nearest_parts` computed. **(c)** With the filter first, five parts of Lessons 21 to 24, from Lessons
22, 23, 21, 22 and 23. With the filter after, none: the five nearest parts of all are from Lessons 17, 7 and 1, and none of them passes
`lesson >= 21`. A filter after the k nearest keeps those of the k that pass: k rows only when all k pass, and none
when none does.
<!-- #endregion -->

## Step 4: Twenty questions, pages against parts

Which search finds the answer more often, one vector a page or the parts? To measure it, the questions must come with
their answers. A gold set is questions written with the answer each should find, here the lesson whose page answers
it; hit@k is the share of its questions whose answer is among the first k results
([section 4 of the concept page](l26_concept_vector_search.qmd#c4-gold)):

$$
\text{hit@}k = \dfrac{\text{questions answered in the first } k}{\text{questions}}.
$$

The given cell writes the gold set, `GOLD`: 20 questions written for this lesson, each with its lesson.
`page_lessons` is Lesson 25's search, on one vector a page; `part_lessons` searches the parts in LanceDB; both return
the lessons of the k nearest, nearest first. `hit_at` measures either one for a k.

**(a)** Before you run it: by the pages, 12 of the 20 questions find their lesson first; by the parts, 16. Will the
parts' lead grow or shrink at k = 5?

<!-- #region -->
*Your prediction for (a), in this text cell:*
<!-- #endregion -->

```python
GOLD = {  # a question: the lesson that answers it
    "my earlier changes when one statement in a transaction is refused": 8,
    "count the customers who never ordered as zero": 11,
    "pandas drops the rows whose group is missing": 12,
    "tied rows get the same rank and the next number is skipped": 13,
    "months with no data are missing from the moving average": 14,
    "read a query plan from the most indented step": 16,
    "a server alone cannot become primary": 17,
    "a field renamed after the reader's sample shortens the answer": 18,
    "a document with no customer field against one with null": 20,
    "a slow reader puts the old value back after the delete": 21,
    "a password with an at sign breaks the connection string": 22,
    "the pool runs dry when a connection is not given back": 23,
    "the INSERT is sent only at the flush": 24,
    "a dependency the rows can refute but never prove": 5,
    "a professor who teaches no section yet": 3,
    "a mobile phone number kept in its own table": 4,
    "the database cannot see a row that points to the wrong person": 2,
    "a load that stops halfway without a transaction": 1,
    "the minimum and maximum of each row group let a query skip it": 10,
    "the fact table in the middle of a star schema": 6,
}

def page_lessons(question, k):
    """Lesson 25's search: the lessons of the k pages nearest the question."""
    scores = page_vectors @ model.encode(question)
    return [int(i) + 1 for i in np.argsort(-scores, kind="stable")[:k]]

def part_lessons(question, k):
    """The lessons of the k parts nearest the question, nearest first."""
    found = table.search(model.encode(question)).distance_type("cosine")
    return found.limit(k).to_pandas()["lesson"].tolist()

def hit_at(search, k):
    """The share of GOLD's questions whose lesson is among the first k found."""
    return sum(lesson in search(q, k) for q, lesson in GOLD.items()) / len(GOLD)

for k in (1, 3, 5):
    print(f"hit@{k}: pages {hit_at(page_lessons, k):.2f},",
          f"parts {hit_at(part_lessons, k):.2f}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
hit@1: pages 0.60, parts 0.80
hit@3: pages 0.75, parts 0.90
hit@5: pages 0.85, parts 0.90
~~~
</details>

The parts lead at each k shown, but their lead shrinks, which answers (a): from 0.20 at k = 1 to 0.05 at k = 5. At
k = 5 the pages find the lesson of 17 questions among their first five, the parts of 18. Your part looks at the
questions the parts miss, and at why the pages catch up.
<!-- #endregion -->

### Your part: the misses, and k from 1 to 5

**(b)** Make `misses`, a list of the questions whose first part is another lesson's, each as (question, its lesson,
the lessons of its first three parts), and print it, one question a line.

**(c)** Print hit@k of both searches for k = 1 to 5. Count the questions whose five nearest parts are all from one
lesson. Why do the pages catch up as k grows?

```python
# misses = [(question, lesson, part_lessons(question, 3))
#           for question, lesson in GOLD.items() if ____]
# for question, lesson, found in misses:
#     print(lesson, found, question)
```

```python
# for k in range(1, 6):
#     print(f"hit@{k}: pages {____:.2f}, parts {____:.2f}")
# print("five parts of one lesson:",
#       sum(len(set(part_lessons(question, 5))) == ____ for question in GOLD))
```

<!-- #region -->
*Your answers, in this text cell:*

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
misses = [(question, lesson, part_lessons(question, 3))
          for question, lesson in GOLD.items()
          if part_lessons(question, 1) != [lesson]]
for question, lesson, found in misses:
    print(lesson, found, question)

for k in range(1, 6):
    print(f"hit@{k}: pages {hit_at(page_lessons, k):.2f},",
          f"parts {hit_at(part_lessons, k):.2f}")
print("five parts of one lesson:",
      sum(len(set(part_lessons(question, 5))) == 1 for question in GOLD))
~~~

~~~text
18 [1, 18, 2] a field renamed after the reader's sample shortens the answer
22 [23, 22, 22] a password with an at sign breaks the connection string
24 [8, 8, 8] the INSERT is sent only at the flush
10 [13, 12, 13] the minimum and maximum of each row group let a query skip it
hit@1: pages 0.60, parts 0.80
hit@2: pages 0.70, parts 0.90
hit@3: pages 0.75, parts 0.90
hit@4: pages 0.80, parts 0.90
hit@5: pages 0.85, parts 0.90
five parts of one lesson: 9
~~~
</details>

**(b)** Four questions miss with the parts: their first part is from Lesson 1, 23, 8 or 13. For the questions of
Lessons 18 and 22 the answer is still among the first three parts; for those of Lessons 24 and 10 it is not.
Exercise 1 looks at why. **(c)** The pages gain at each k from 1 to 5, from 0.60 to 0.85; the parts stay at 0.90 from
k = 2. Nine of the 20 questions have their five nearest parts all from one lesson: for them a larger k brings more
parts of a lesson already found, where five pages are always five lessons, a fifth of the 24. So a larger k adds new
lessons to the pages' answer, and fewer to the parts', and the pages catch up.
<!-- #endregion -->

## Step 5: An approximate index

An exact search compares the question with every stored vector. An approximate index compares it with a short code of
each vector instead ([section 4 of the concept page](l26_concept_vector_search.qmd#c4-index)): the index of this Step
groups the vectors into 4 partitions and keeps a code of 48 bytes for each, in place of its 1,536 (384 numbers of 4
bytes). Distances on the codes are approximate, so the k parts it returns may differ from exact search's. Its recall@k
measures that: the exact search's parts that the index also returns, over all of them,

$$
\text{recall@}k = \dfrac{\text{exact parts the index returns}}{k \times \text{questions}}.
$$

`refine_factor(10)` ranks more candidates again by their full vectors.

The given cell stores the same rows again as `indexed` and builds the index on its column `vector`. For each question
of `GOLD`, it compares the index's five parts with exact search's five on `table`, by their text, first alone and then
with `refine_factor(10)`.

**(a)** Before you run it: will the index return every part exact search returns, for all 20 questions?

<!-- #region -->
*Your prediction for (a), in this text cell:*
<!-- #endregion -->

```python
indexed = db.create_table("indexed", parts.assign(vector=list(vectors)),
                          mode="overwrite")     # the same rows, then an index
indexed.create_index("vector", config=IvfPq(distance_type="cosine",
                                            num_partitions=4, num_sub_vectors=48))
by_index = refined = 0
for question in GOLD:
    q = model.encode(question)
    exact = table.search(q).distance_type("cosine").limit(5)
    truth = set(exact.to_pandas()["text"])
    index = indexed.search(q).distance_type("cosine").limit(5)
    by_index += len(truth & set(index.to_pandas()["text"]))
    better = indexed.search(q).distance_type("cosine").refine_factor(10)
    refined += len(truth & set(better.limit(5).to_pandas()["text"]))
print("the index alone finds every exact part:", by_index == 5 * len(GOLD))
print("with refine_factor(10):", refined == 5 * len(GOLD))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
the index alone finds every exact part: False
with refine_factor(10): True
~~~
</details>

The index alone did not return all of the 100 exact parts, five for each of the 20 questions, which answers (a); with
`refine_factor(10)` it returned them all. The index is trained at random, so a second build can miss other parts, but
in every build tried for this lab the index alone missed some, and the refined search none. The index is approximate:
its answers can differ from exact search's with no error in the code.
<!-- #endregion -->

### Your part: recall, and the index built again

**(b)** Write `recall(refine=None)`: recall@5 of `indexed` on the gold set, with `refine_factor(refine)` when `refine`
is given. Print it alone, and with refine 10.

**(c)** Build the index again twice, with `create_index(..., replace=True)` and the given cell's settings, and print
recall@5 after each build, alone and with refine 10. What changes from build to build, and what does not?

```python
# def recall(refine=None):
#     """recall@5 of the index on GOLD: the exact parts it also returns."""
#     by_index = 0
#     for question in GOLD:
#         q = model.encode(question)
#         exact = table.search(q).distance_type("cosine").limit(5)
#         index = indexed.search(q).distance_type("cosine")
#         if refine is not None:
#             index = index.refine_factor(____)
#         by_index += len(set(exact.to_pandas()["text"])
#                         & set(index.limit(5).to_pandas()["text"]))
#     return by_index / ____
#
# print(f"recall@5: alone {recall():.2f}, refined {____:.2f}")
```

```python
# for build in (1, 2):
#     indexed.create_index("vector", config=____, replace=True)
#     print(f"build {build}: alone {recall():.2f}, refined {recall(10):.2f}")
```

<!-- #region -->
*Your answers, in this text cell:*

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
def recall(refine=None):
    """recall@5 of the index on GOLD: the exact parts it also returns."""
    by_index = 0
    for question in GOLD:
        q = model.encode(question)
        exact = table.search(q).distance_type("cosine").limit(5)
        index = indexed.search(q).distance_type("cosine")
        if refine is not None:
            index = index.refine_factor(refine)
        by_index += len(set(exact.to_pandas()["text"])
                        & set(index.limit(5).to_pandas()["text"]))
    return by_index / (5 * len(GOLD))

print(f"recall@5: alone {recall():.2f}, refined {recall(10):.2f}")

for build in (1, 2):
    indexed.create_index("vector", config=IvfPq(
        distance_type="cosine", num_partitions=4, num_sub_vectors=48), replace=True)
    print(f"build {build}: alone {recall():.2f}, refined {recall(10):.2f}")
~~~

~~~text
recall@5: alone 0.80, refined 1.00
build 1: alone 0.84, refined 1.00
build 2: alone 0.80, refined 1.00
~~~
</details>

Your numbers for the index alone may differ from these: each build trains the index at random. **(b)** Alone, the
index's recall@5 is below 1; with refine 10 it is 1.00, every exact part. **(c)** From build to build, the recall of
the index alone changed, and stayed below 1; the refined recall stayed 1.00. The exact search, which the recall is
measured against, does not change, and refining ranks the candidates again by their full vectors, as exact search
does.
<!-- #endregion -->

## Your Turn

### Exercise 1: The misses, and Lesson 25's questions

Lesson 25's lab put six questions to its search on pages, each with the lesson that answers it; they are given below
as `L25_QUESTIONS`.

**(a)** Count the questions that `page_lessons` gets right first, and those `part_lessons` gets right first. Which
questions do the parts still miss?

**(b)** For each question of Step 4's `misses`, print the lesson and section of its first part. This part uses the
list `misses` that Step 4 (b) made: if you did not finish that part, run its solution first. With `words`, a function
that returns a text's words of four letters or more, print the question's words that are in that part, and the
question's words that are not on the page of its own lesson. Then name a likely cause of the miss, a sign and not a
proof, since the model compares meanings, not words: "the same words" when the part shares a word with the question
(another lesson's section uses its words), "other words" when a word of the question is not on its lesson's page,
and both when both hold.

**Hint:** `set(re.findall(r"[a-z]{4,}", text.lower()))` is the set of words of `text`; `texts[lesson - 1]` is the
page of a lesson; `table.search(...).limit(1).to_pandas()` gives the first part with its `section` and `text`.

```python
L25_QUESTIONS = {"selectinload": 24, "FOR UPDATE NOWAIT": 8,
                 "read a Parquet file without loading it": 10,
                 "connections kept open and lent": 23,
                 "a copy of an answer that is quicker to read": 21,
                 "a field inside an array of documents": 20}
# TODO: (a) right first by pages, by parts; (b) words, and each miss's likely cause
```

<!-- #region -->
<details><summary>Solution</summary>

~~~python
print("right first, by pages:", sum(page_lessons(question, 1) == [lesson]
      for question, lesson in L25_QUESTIONS.items()), "of 6")
print("right first, by parts:", sum(part_lessons(question, 1) == [lesson]
      for question, lesson in L25_QUESTIONS.items()), "of 6")
print("the parts still miss:", [question for question, lesson
      in L25_QUESTIONS.items() if part_lessons(question, 1) != [lesson]])

def words(text):
    """A text's words of four letters or more, in lower case."""
    return set(re.findall(r"[a-z]{4,}", text.lower()))

for question, lesson, found in misses:
    first = (table.search(model.encode(question)).distance_type("cosine")
             .limit(1).to_pandas())
    shared = words(question) & words(first["text"][0])
    other = words(question) - words(texts[lesson - 1])
    cause = ["the same words"] * bool(shared) + ["other words"] * bool(other)
    print(f"Lesson {lesson}: first part Lesson {first['lesson'][0]},",
          first["section"][0])
    print("   shared:", ", ".join(sorted(shared)) or "none",
          "| not on its page:", ", ".join(sorted(other)) or "none")
    print("   likely cause:", " and ".join(cause))
~~~

~~~text
right first, by pages: 2 of 6
right first, by parts: 4 of 6
the parts still miss: ['FOR UPDATE NOWAIT', 'a field inside an array of documents']
Lesson 18: first part Lesson 1, 2. From a request to an answer
   shared: answer, field | not on its page: shortens
   likely cause: the same words and other words
Lesson 22: first part Lesson 23, A pool lends connections
   shared: connection, password | not on its page: sign
   likely cause: the same words and other words
Lesson 24: first part Lesson 8, The race for the last seat
   shared: insert | not on its page: none
   likely cause: the same words
Lesson 10: first part Lesson 13, PARTITION BY: each row's own group
   shared: each, group | not on its page: none
   likely cause: the same words
~~~
</details>

**(a)** Lesson 25's search on pages finds the lesson of 2 of its six questions first, the parts 4. The parts still
miss "FOR UPDATE NOWAIT" and "a field inside an array of documents". **(b)** For the questions of Lessons 18 and 22
both signs hold: the first part, another lesson's section, shares words with the question ("answer" and "field";
"connection" and "password"), and the question has a word that is not on its own lesson's page ("shortens", "sign").
For Lessons 24 and 10 the sign is the same words only: every word of four letters or more of the question is on its
page, but another lesson's section shares some of them too ("insert"; "each" and "group"). Each is a likely cause,
not a proven one: the model compares meanings, and shared words are only what this count can see.
<!-- #endregion -->

### Exercise 2: Smaller parts, and four uses

**(a)** Make `small = table_of_parts(128)`, parts of at most 128 word pieces, embed them into `small_vectors` (about
two minutes), and keep them in a LanceDB table, `small_table`. Write `small_lessons(question, k)`, the lessons of the
k nearest smaller parts, and print hit@1, hit@3 and hit@5 of the pages, of Step 4's parts and of the smaller parts.

**(b)** Choose, for each of these uses, the parts' size (or the pages), k, a filter, exact search or an index, citing
an output of this lab for each choice:

1. a chatbot that must quote the paragraph that answers a student's question;
2. "pages like this one", at the foot of each concept page;
3. a search box on the pages of one module only;
4. the course's search, if the university put every course's pages in it: millions of parts. Where do those vectors
   live?

```python
# TODO: (a) small, small_vectors, small_table, small_lessons;
#       hit@1, 3, 5 of the pages, the parts and the smaller parts
```

<!-- #region -->
*Your answers to (b), in this text cell:*

1.

2.

3.

4.
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
small = table_of_parts(128)
small_vectors = model.encode(small["text"].tolist())   # about two minutes
small_table = db.create_table("small", small.assign(vector=list(small_vectors)),
                              mode="overwrite")

def small_lessons(question, k):
    """The lessons of the k smaller parts nearest the question."""
    found = small_table.search(model.encode(question)).distance_type("cosine")
    return found.limit(k).to_pandas()["lesson"].tolist()

print(f"{len(small):,} parts of at most 128 word pieces")
for k in (1, 3, 5):
    print(f"hit@{k}: pages {hit_at(page_lessons, k):.2f},",
          f"parts {hit_at(part_lessons, k):.2f},",
          f"smaller parts {hit_at(small_lessons, k):.2f}")
~~~

~~~text
2,159 parts of at most 128 word pieces
hit@1: pages 0.60, parts 0.80, smaller parts 0.90
hit@3: pages 0.75, parts 0.90, smaller parts 1.00
hit@5: pages 0.85, parts 0.90, smaller parts 1.00
~~~

**(a)** On these 20 questions the smaller parts did better at each k: 0.90 at k = 1, and every question at k = 3.
They are 2,159 parts, nearly twice as many vectors to keep and to compare with each question. Twenty questions are
few: measure again on a larger gold set before you settle on a size.

**(b)** One defensible set of choices:

1. **The chatbot:** parts of the size that measured best, here 128 word pieces (hit@1 of 0.90, against 0.80 for 254),
   so that the part found is close to the paragraph to quote; a small k, since the smaller parts' hit@3 was already
   1.00; and exact search, since Step 5's index alone missed parts that exact search returns.
2. **"Pages like this one":** the page vectors, one a page, as in Lesson 25. The use compares pages, and one vector a
   page returns each page once, where the parts of one page filled all five places for 9 of the 20 questions
   (Step 4 (c)).
3. **One module's search box:** the parts, with the filter on the module's lessons first, such as `lesson >= 21` for
   Lessons 21 to 24: in Step 3 (c) the filter first returned five parts and the filter after none.
4. **Every course's pages:** exact search compares each question with every one of millions of vectors; an index
   compares it with short codes instead. Use one only with `refine_factor` and its recall measured against exact
   search on a gold set (Step 5: alone it missed exact parts, refined it returned them all). The vectors live in a
   vector store on disk, as LanceDB keeps its table in a folder (Step 3: opened again, all 1,201 rows), and not only
   in a NumPy array in one program's memory.
</details>
<!-- #endregion -->

## Summary

- The distance counts the lengths of two vectors as well as their directions, the cosine only the directions: on
  Lesson 25's toy they order b to e otherwise (b, d, c, e by distance; d, b, c, e by cosine). The model's vectors all
  have length 1, so $\|\mathbf{a} - \mathbf{b}\|^2 = 2 - 2\cos$ and the two give one order; the page vectors made
  longer by their lesson numbers were ordered otherwise.
- The 24 pages became 1,201 parts of at most 254 word pieces, 256 with the model's marks, so the model reads each one
  whole. Each part keeps its lesson and section, and the parts hold all the pages' text but white space.
- LanceDB keeps the parts with their vectors in a table in a folder on disk. Its `_distance` is smaller for nearer
  rows: with `"l2"` the squared distance, with `"cosine"` 1 minus the cosine similarity. A filter first returned k
  rows of Lessons 21 to 24; after the k nearest, it kept two for "the last seat" and none for "a copy of the data on
  another server".
- On the gold set's 20 questions, hit@1 was 0.60 for the pages and 0.80 for the parts, and the pages caught up as k
  grew: 0.85 against 0.90 at k = 5. Parts of 128 word pieces reached 0.90 at k = 1 on the same questions.
- The approximate index alone missed some of exact search's parts in every build; with `refine_factor(10)` it returned
  them all. Choose a search's design from such measurements, per use.
- Lesson 27 gives the parts a search returns to a language model, which writes an answer from them.
  [Three more things on the concept page](l26_concept_vector_search.qmd#to-read-later) and
  [the exercise page](l26_exercises_vector_search.qmd) go on from here.
