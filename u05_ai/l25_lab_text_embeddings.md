---
title: "Lab: Unstructured Data and Embeddings: Text as Vectors"
unit: "V"
lesson: 25
type: lab
runtime: colab
tags: [unstructured data, text, keyword search, embeddings, word pieces, cosine similarity, search by meaning, DuckDB]
difficulty: intermediate
duration: "80 mins"
---

# Lab: Unstructured Data and Embeddings: Text as Vectors

**Goal:** load the course's own 24 concept pages into DuckDB as rows of text and search them by their characters;
turn texts into vectors with an embedding model and measure what part of a page the model reads; compare vectors by
their cosine similarity, by hand, in NumPy and in DuckDB; search the pages by meaning; and keep each vector with what
tells you when to embed it again. This lab goes with the concept page
[Unstructured Data and Embeddings: Text as Vectors](l25_concept_text_embeddings.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. The Setup reads the pages and loads the model; Step 1 puts the pages in a table and searches them by their characters, Step 2 embeds texts and measures what the model reads of a page, Step 3 compares vectors, Step 4 searches the pages by meaning, and Step 5 finds the vectors to embed again; the two exercises of *Your Turn* put six questions to both searches, then choose a search for four uses. In class: the Setup and Steps 1 to 5; afterwards: the two exercises of *Your Turn*. Each Step runs a given cell: predict its part (a) first, in a text cell, then run it, then write your part in a new cell.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u05_ai/l25_lab_text_embeddings.ipynb)

<!-- #region -->
**Start here:** run the Setup first, at the start of class: it reads the 24 pages and loads the model in about 20
seconds, the model's download included. There is no install cell. The table `pages` lives in this runtime's memory:
Step 5 adds a sentence to Lesson 21's text, and your part of it changes Lesson 9's title. To start over, run the Setup
again, then the Steps in order.
<!-- #endregion -->

## Setup

The collection is the course's own pages: the concept pages of Lessons 1 to 24, one Markdown file a lesson, with
`index.csv`, their catalog (lesson, title, file, url, characters, words). They were taken from the course's public
site at commit `9c36f82` and, like the course, are shared under CC-BY-4.0. In the course's folder they are in
`data/pages`; on Colab the cell fetches them from the course's site into `/tmp/pages`.

The model is sentence-transformers' `all-MiniLM-L6-v2`, loaded at a fixed revision,
`REVISION = "1110a243fdf4706b3f48f1d95db1a4f5529b4d41"`: one version of its files on the Hugging Face Hub, the one
every number of this lab was computed with. The four calls after the imports turn off the libraries' notes and progress
bars, about the download and about texts longer than the model reads, so that the outputs below stay readable. The
filter after them hides one more note, about a Hugging Face token you have not stored: this model is public, and the
lab loads it without one.

```python
import unicodedata
import warnings
from pathlib import Path

import duckdb
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
import requests
import transformers
from huggingface_hub.utils import disable_progress_bars
from huggingface_hub.utils import logging as hub_logging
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
print(f"{len(catalog)} pages, {catalog['characters'].sum():,} characters")

MODEL = "sentence-transformers/all-MiniLM-L6-v2"
REVISION = "1110a243fdf4706b3f48f1d95db1a4f5529b4d41"   # this version of it
model = SentenceTransformer(MODEL, revision=REVISION, device="cpu")
print(f"{MODEL}: {model.get_embedding_dimension()} numbers a vector")
con = duckdb.connect()                          # a database in memory
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
24 pages, 838,596 characters
sentence-transformers/all-MiniLM-L6-v2: 384 numbers a vector
~~~
</details>

The collection holds 24 pages and 838,596 characters, and every vector this model makes has 384 numbers. `con` is a
DuckDB database in memory: every table of the lab goes there.
<!-- #endregion -->

## Step 1: Pages as rows; searching by characters

A page of text has no columns inside it: to a database it is one value. DuckDB's `read_text` reads each file of a
folder as one row, where the files lie (as in [Lesson 10](../u02_analytical/l10_concept_duckdb_files.qmd)): the whole
text in `content`, its size in bytes in `size`, and its path in `filename`, whose name alone `parse_filename` keeps. The
join with `catalog` adds each page's lesson and title. The loop then prints, for Lessons 1 and 8, the characters
(`length`), the bytes, and the name of every character outside ASCII. Last, `keyword(words)` returns the lessons
whose text holds the words in any case, by `ILIKE` with `%` on both sides; the words go in as a `?` parameter, as in
[Lesson 21's lab](../u04_data_access/l21_lab_redis_cache.md).

**(a) Before you run it:** predict the two lessons' lines: are their characters and bytes equal? And does
`keyword("final seat")` find any page?

```python
con.sql(f"""
    CREATE TABLE pages AS
    SELECT c.lesson, c.title, f.content AS text, f.size AS bytes
    FROM read_text('{FOLDER}/*.md') AS f
    JOIN catalog AS c ON c.file = parse_filename(f.filename)
    ORDER BY c.lesson""")
for lesson, chars, size, text in con.sql("""
        SELECT lesson, length(text), bytes, text FROM pages
        WHERE lesson IN (1, 8)""").fetchall():
    wide = [unicodedata.name(c) for c in text if not c.isascii()]
    print(f"Lesson {lesson}: {chars:,} characters, {size:,} bytes,", wide)

def keyword(words):
    """The lessons whose text holds these characters, in any case."""
    found = con.execute("""
        SELECT lesson FROM pages WHERE text ILIKE ? ORDER BY lesson""",
        [f"%{words}%"]).fetchall()
    return [lesson for (lesson,) in found]

print("last seat: ", keyword("last seat"))
print("final seat:", keyword("final seat"))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Lesson 1: 25,921 characters, 25,923 bytes, ['MIDDLE DOT', 'MIDDLE DOT']
Lesson 8: 30,652 characters, 30,654 bytes, ['MIDDLE DOT', 'MIDDLE DOT']
last seat:  [3, 7, 8, 17, 19, 21, 22, 23, 24]
final seat: []
~~~
</details>

Lesson 1 has 25,921 characters in 25,923 bytes, two bytes more. The list says where they come from: the page's only
characters outside ASCII are two middle dots, and UTF-8 stores a middle dot in two bytes and an ASCII character in one.
Lesson 8 is the same. So `length` counts characters, and `read_text`'s `size` counts bytes. "last seat" is in nine
pages and "final seat" in none: a keyword search compares characters, and no page writes "final seat".
<!-- #endregion -->

### Your part: locks, seats and wider files

**(b)** In a new cell: print `keyword("FOR UPDATE")` and `keyword("for update")`, then `keyword("lock")`. Keep in
`in_lock` the lessons that hold "lock" but not "FOR UPDATE", and print it. Lesson 9 is among them: take its text
from `pages` and count, in the text lowercased, "lock", "block" and "clock" (`text.lower().count("lock")`). Why is
Lesson 9 there?

**(c)** Write `seat_not_last`: one query that returns `lesson` and `title` of the pages that hold "seat" but not
"last seat", by lesson. Print one line a page.

**(d)** Write `wider`: one query over `read_text('{FOLDER}/*.md')` alone, with neither `pages` nor `catalog`, that
returns each file's name (`parse_filename(filename)`), its `size` and the `length` of its `content`, for the files with
more than 2 bytes over their characters, by name. Print one line a file. Then print, as the given cell does, the names
of the characters outside ASCII in those lessons' texts. What gives each file its third byte over?

```python
# print(keyword("FOR UPDATE"), keyword("for update"))
# print("lock:", ____)
# in_lock = [n for n in ____ if n not in ____]
# print("lock but not FOR UPDATE:", in_lock)
# nine = con.sql("SELECT text FROM pages WHERE lesson = 9").fetchone()[0].lower()
# print("Lesson 9: lock", nine.count("lock"), "| block", ____, "| clock", ____)
```

```python
# seat_not_last = con.sql("""
#     SELECT lesson, title FROM pages
#     WHERE ____
#     ORDER BY lesson""").fetchall()
# for lesson, title in seat_not_last:
#     print(lesson, title)
```

```python
# wider = con.sql(f"""
#     SELECT ____
#     FROM read_text('{FOLDER}/*.md')
#     WHERE ____
#     ORDER BY name""").fetchall()
# for name, size, chars in wider:
#     print(name, f"{size:,}", f"{chars:,}")
# for lesson, text in con.sql("""
#         SELECT lesson, text FROM pages
#         WHERE lesson IN (____) ORDER BY lesson""").fetchall():
#     print(lesson, [____ for c in text if not c.isascii()])
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
print(keyword("FOR UPDATE"), keyword("for update"))
print("lock:", keyword("lock"))
in_lock = [n for n in keyword("lock") if n not in keyword("FOR UPDATE")]
print("lock but not FOR UPDATE:", in_lock)
nine = con.sql("SELECT text FROM pages WHERE lesson = 9").fetchone()[0].lower()
print("Lesson 9: lock", nine.count("lock"), "| block", nine.count("block"),
      "| clock", nine.count("clock"))

seat_not_last = con.sql("""
    SELECT lesson, title FROM pages
    WHERE text ILIKE '%seat%' AND NOT text ILIKE '%last seat%'
    ORDER BY lesson""").fetchall()
for lesson, title in seat_not_last:
    print(lesson, title)

wider = con.sql(f"""
    SELECT parse_filename(filename) AS name, size, length(content) AS chars
    FROM read_text('{FOLDER}/*.md')
    WHERE size - length(content) > 2
    ORDER BY name""").fetchall()
for name, size, chars in wider:
    print(name, f"{size:,}", f"{chars:,}")
for lesson, text in con.sql("""
        SELECT lesson, text FROM pages
        WHERE lesson IN (5, 9, 16, 19) ORDER BY lesson""").fetchall():
    print(lesson, [unicodedata.name(c) for c in text if not c.isascii()])
~~~

~~~text
[8, 23, 24] [8, 23, 24]
lock: [1, 7, 8, 9, 10, 15, 16, 17, 23, 24]
lock but not FOR UPDATE: [1, 7, 9, 10, 15, 16, 17]
Lesson 9: lock 2 | block 1 | clock 1
1 The Data Lifecycle: From an Earthquake Catalog to an Answer
4 Logical Design: From an ER Diagram to Tables and Keys
6 Denormalization: the Cost of Reads and Writes, and the Star Schema
9 Row Stores and Column Stores: Storage Layouts, Compression and Vectorized Execution
10 DuckDB on Files: CSV and Parquet Queried in Place, Compared with PostgreSQL
16 The Performance Benchmark: PostgreSQL and DuckDB on Ten Million Rows
l05_concept_normalization.md 30,253 30,250
l09_concept_row_column_stores.md 36,639 36,636
l16_concept_benchmark.md 40,886 40,883
l19_concept_mongodb_crud.md 37,579 37,576
5 ['MIDDLE DOT', 'MIDDLE DOT', 'NO-BREAK SPACE']
9 ['MIDDLE DOT', 'MIDDLE DOT', 'NO-BREAK SPACE']
16 ['MIDDLE DOT', 'MIDDLE DOT', 'NO-BREAK SPACE']
19 ['MIDDLE DOT', 'MIDDLE DOT', 'NO-BREAK SPACE']
~~~
</details>

**(a)** The four lines of the expected output above: each lesson has two bytes more than characters, and "final
seat" finds no page.

**(b)** Both forms find Lessons 8, 23 and 24: `ILIKE` ignores case. "lock" finds ten lessons, seven of them without
"FOR UPDATE": 1, 7, 9, 10, 15, 16 and 17. Lesson 9 holds "lock" twice, and each time inside a longer
word: once in "blocks" and once in "clock". A keyword search finds the characters wherever they are, inside a longer
word too, so Lesson 9 is found for a word it never uses.

**(c)** Six pages hold "seat" and never "last seat": Lessons 1, 4, 6, 9, 10 and 16. The two conditions are two
`ILIKE`s on the same text, one of them negated.

**(d)** Four files have more than 2 bytes over their characters, each three over: Lessons 5, 9, 16 and 19
(`l05_concept_normalization.md`, 30,253 bytes and 30,250 characters; `l09_concept_row_column_stores.md`, 36,639 and
36,636; `l16_concept_benchmark.md`, 40,886 and 40,883; `l19_concept_mongodb_crud.md`, 37,579 and 37,576). Besides the
two middle dots, each holds one no-break space (`'\xa0'` in Python): it takes two bytes in UTF-8, one more than an
ASCII space, and that is the third byte. `read_text` gives the file's `size` and its `content` in one
row, so the bytes and the characters are compared without the table `pages`.
<!-- #endregion -->

## Step 2: Embeddings and the cut

An embedding model turns a text into a vector, a fixed number of numbers: 384 for this model, whatever the text's
length. `model.encode` takes a list of texts and returns one row a text. The model reads a text as word pieces, at most
256 of them, its two marks (one at the start, one at the end) included: a longer text is cut, and its vector stands for
its first 254 pieces.

The first cell embeds five sentences, lettered A to E in the order of `SENTENCES`: A, the last seat in a section; B, the
same event in other words; C, the last seat on a flight; D, a meeting room's seats; E, a cache's old count. It prints
the shape and type of `vectors`, the first four numbers of A's vector, the length of each vector (`axis=1` takes each
row's length), and the word pieces of a short text.

**(a) Before you run them:** predict the shape of `vectors` and the five lengths; and, for the second cell, whether
Lesson 8's two vectors, of its whole page and of the characters the model reads, are the same.

```python
SENTENCES = [
    "Two students tried to take the last seat in the section.",
    "Both enrollments went through although only one place was left.",
    "We booked the last seat on the flight to Miami.",
    "The meeting room has a round table with six seats.",
    "The cache answered with an old count of free places.",
]
vectors = model.encode(SENTENCES)               # one row a sentence
print(vectors.shape, vectors.dtype)
print(np.round(vectors[0][:4], 3), "...")
print("lengths:", np.round(np.linalg.norm(vectors, axis=1), 3))
print(model.tokenizer.tokenize("Both enrollments went through"))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
(5, 384) float32
[ 0.036  0.068  0.034 -0.008] ...
lengths: [1. 1. 1. 1. 1.]
['both', 'enrollment', '##s', 'went', 'through']
~~~
</details>

Five vectors of 384 numbers each, stored as 32-bit floats; each has length 1, and so will the page vectors of Step 3.
The four words became five pieces, lowercased: "enrollments" is two, `enrollment` and `##s`, where `##` marks a piece
that continues the word before it.
<!-- #endregion -->

The second cell defines `pieces(text)`, a text's word pieces with the two marks, and `characters_read(text)`, how many
of a text's first characters the model reads: the tokenizer gives each piece its span in the text, and the last piece
read ends there. `texts` holds the 24 pages, by lesson. The cell embeds Lesson 8 whole and cut at the characters read,
then measures the 24 pages.

```python
def pieces(text):
    """The word pieces the tokenizer makes of a text, its two marks included."""
    return len(model.tokenizer(text)["input_ids"])

def characters_read(text):
    """How many of a text's first characters the model reads."""
    spans = model.tokenizer(text, return_offsets_mapping=True)["offset_mapping"]
    last = min(len(spans), model.max_seq_length) - 2   # the last piece read
    return spans[last][1]

texts = [t for (t,) in con.sql("SELECT text FROM pages ORDER BY lesson").fetchall()]
page = texts[7]                                 # Lesson 8
read = characters_read(page)
print(f"Lesson 8: {len(page):,} characters, {pieces(page):,} word pieces")
print(f"the model reads {read:,} characters, up to: {page[read - 30:read]!r}")
whole, start = model.encode([page, page[:read]])
print("the same vector:", np.allclose(whole, start))
reads = [characters_read(t) for t in texts]
total = sum(len(t) for t in texts)
print(f"24 pages: {sum(reads):,} of {total:,} characters read",
      f"({sum(reads) / total:.1%})")
inside = sum(t.index("## Learning objectives") < r < t.index("Where this sits")
             for t, r in zip(texts, reads))
print(f"stops inside the learning objectives: {inside} of 24 pages")
share, most = max((r / len(t), n) for n, (t, r) in enumerate(zip(texts, reads), 1))
print(f"the most of one page read: {share:.1%}, Lesson {most}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Lesson 8: 30,652 characters, 8,344 word pieces
the model reads 874 characters, up to: '; (b) why two enrollments that'
the same vector: True
24 pages: 22,287 of 838,596 characters read (2.7%)
stops inside the learning objectives: 24 of 24 pages
the most of one page read: 3.8%, Lesson 3
~~~
</details>

Lesson 8's page is 8,344 word pieces, and the model reads its first 874 characters, which end in the middle of a
sentence of its learning objectives. The whole page and those 874 characters give the same vector: nothing past the cut
reaches it. Over the 24 pages the model reads 22,287 of 838,596 characters, 2.7%: each page's vector stands for its
title and the start of its learning objectives, and the most it reads of any one page is 3.8%, of Lesson 3's.
<!-- #endregion -->

### Your part: Lesson 21, and the share read

**(b)** In a new cell, for Lesson 21 (`texts[20]`): print its characters and word pieces, the characters the model
reads and the last 30 of them, and whether its vector equals the vector of those first characters.

**(c)** Keep in `ratios` each page's characters read over its characters. Print the smallest share and its lesson
(the cell printed the largest); the lessons read least and most, in characters read; and the shortest and the longest
pages, with their characters. Does a page's number of characters decide how many of them the model reads?

```python
# page21 = texts[20]
# read21 = ____
# print(f"Lesson 21: {len(page21):,} characters, {____:,} word pieces")
# print(f"the model reads {read21:,} characters, up to: {page21[____]!r}")
# whole21, start21 = model.encode([page21, ____])
# print("the same vector:", np.allclose(whole21, start21))
```

```python
# ratios = [____ for t, r in zip(texts, reads)]
# share, least = min((s, n) for n, s in enumerate(ratios, start=1))
# print(f"smallest share read: {share:.1%}, Lesson {least}")
# low, high = min(____), max(____)      # (characters read, lesson)
# print(f"read least: Lesson {low[1]}, {low[0]:,};",
#       f"most: Lesson {high[1]}, {high[0]:,}")
# short, long = ____                    # (characters, lesson)
# print(f"shortest: Lesson {short[1]}, {short[0]:,};",
#       f"longest: Lesson {long[1]}, {long[0]:,}")
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
page21 = texts[20]
read21 = characters_read(page21)
print(f"Lesson 21: {len(page21):,} characters, {pieces(page21):,} word pieces")
print(f"the model reads {read21:,} characters,",
      f"up to: {page21[read21 - 30:read21]!r}")
whole21, start21 = model.encode([page21, page21[:read21]])
print("the same vector:", np.allclose(whole21, start21))

ratios = [r / len(t) for t, r in zip(texts, reads)]
share, least = min((s, n) for n, s in enumerate(ratios, start=1))
print(f"smallest share read: {share:.1%}, Lesson {least}")
low = min((r, n) for n, r in enumerate(reads, start=1))
high = max((r, n) for n, r in enumerate(reads, start=1))
print(f"read least: Lesson {low[1]}, {low[0]:,};",
      f"most: Lesson {high[1]}, {high[0]:,}")
short = min((len(t), n) for n, t in enumerate(texts, start=1))
long = max((len(t), n) for n, t in enumerate(texts, start=1))
print(f"shortest: Lesson {short[1]}, {short[0]:,};",
      f"longest: Lesson {long[1]}, {long[0]:,}")
~~~

~~~text
Lesson 21: 37,122 characters, 11,361 word pieces
the model reads 879 characters, up to: 'opy not deleted after a write,'
the same vector: True
smallest share read: 2.0%, Lesson 20
read least: Lesson 19, 818; most: Lesson 23, 1,067
shortest: Lesson 3, 25,915; longest: Lesson 23, 45,693
~~~
</details>

**(a)** `vectors` is (5, 384), and the five lengths are 1. Lesson 8's two vectors are the same.

**(b)** Lesson 21 has 37,122 characters and 11,361 word pieces; the model reads its first 879 characters, up to
"opy not deleted after a write,", and its vector is the vector of those 879 characters.

**(c)** The smallest share is 2.0%, Lesson 20's. Lesson 19 is read least (818 characters) and Lesson 23 most (1,067);
the shortest page is Lesson 3 (25,915 characters) and the longest Lesson 23 (45,693). So no: Lesson 23 is both the
longest and the most read, but the shortest page, Lesson 3, is not the least read. Every page here is past the limit,
so the model reads 254 word pieces of each, and how many characters those pieces cover depends on the words at the
start of the page, not on the page's length. A text under the limit is read whole
([Exercise 5 on the exercise page](l25_exercises_text_embeddings.qmd#exercise-5-intermediate)).
<!-- #endregion -->

## Step 3: Similarities by hand and in a matrix

The cosine similarity of two vectors, neither of length 0, is their inner product divided by the product of their
lengths ([section 3 of the concept page](l25_concept_text_embeddings.qmd#c3-cosine)). `cosine(a, b)` computes it with
`@`, the inner product, and `np.linalg.norm`, the length. The cell tries it first on two vectors of two numbers,
$\mathbf{a} = (4, 3)$ and $\mathbf{b} = (3, 4)$, then on sentences A and B of Step 2, and last on the five sentences
at once: `vectors @ vectors.T` is the matrix of every inner product, its row $i$ and column $j$ being sentences $i$ and
$j$.

**(a) Before you run it:** compute by hand the three cosines of the first line: of $\mathbf{a}$ with $\mathbf{b}$, with
$2\mathbf{a}$ (a doubled) and with $-\mathbf{a}$ (a reversed).

```python
def cosine(a, b):
    """The cosine similarity of two vectors."""
    return float(a @ b / (np.linalg.norm(a) * np.linalg.norm(b)))

a, b = np.array([4.0, 3.0]), np.array([3.0, 4.0])
print(round(cosine(a, b), 2), round(cosine(a, 2 * a), 2), round(cosine(a, -a), 2))
A, B = vectors[0], vectors[1]                   # the first two sentences
print(round(cosine(A, B), 3), round(float(A @ B), 3))
print(np.round(vectors @ vectors.T, 2))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
0.96 1.0 -1.0
0.411 0.411
[[ 1.    0.41  0.36  0.23 -0.01]
 [ 0.41  1.    0.3   0.11  0.22]
 [ 0.36  0.3   1.    0.24  0.13]
 [ 0.23  0.11  0.24  1.    0.08]
 [-0.01  0.22  0.13  0.08  1.  ]]
~~~
</details>

$\mathbf{a}$ and $\mathbf{b}$ point almost the same way, 0.96; doubling $\mathbf{a}$ changes its length and not its
direction, 1.0; the reversed vector points the opposite way, $-1.0$. For sentences A and B the cosine and the inner
product are both 0.411: the two vectors have length 1, so the product of their lengths is 1. In the matrix, row A
reads: B 0.41, C 0.36, D 0.23, E $-0.01$. B shares no word with A and is the nearest of the four; C, which shares "the
last seat" with A, comes second. The diagonal is 1, each sentence with itself.
<!-- #endregion -->

The second cell embeds the 24 pages, one row a lesson in `page_vectors`, and draws their matrix of similarities as
colours, from 0, dark, to 1, yellow.

```python
page_vectors = model.encode(texts)              # one row a lesson
similar = page_vectors @ page_vectors.T         # lesson i against lesson j
fig, ax = plt.subplots(figsize=(6, 5))
shown = ax.imshow(similar, cmap="viridis", vmin=0, vmax=1)
ax.set_xticks(range(24), labels=range(1, 25), fontsize=7)
ax.set_yticks(range(24), labels=range(1, 25), fontsize=7)
ax.set_xlabel("lesson")
ax.set_ylabel("lesson")
fig.colorbar(shown, label="cosine similarity")
plt.show()
print(similar.shape, "lowest:", round(float(similar.min()), 2))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
(24, 24) lowest: 0.1
~~~
</details>

The matrix is 24 by 24, lesson against lesson. Its diagonal, each lesson with itself, is 1, the yellow line from corner
to corner; every other square is below it. The lowest similarity is 0.1: every pair of pages has a positive similarity,
and no square sits below 0, the dark end of the scale.
<!-- #endregion -->

### Your part: the closest pair, and the modules

**(b)** Copy `similar` into `off` and set its diagonal to $-1$ with `np.fill_diagonal(off, -1)`, so that a lesson
against itself is left out. Keep in `pairs` every pair of different lessons with its similarity, and print the two
lessons with the highest similarity, and its value.

**(c)** Keep in `module` each lesson's module: Lessons 1 to 8, 9 to 16, 17 to 20 and 21 to 24. Find each lesson's
nearest other lesson (its row of `off`), and count how many lie in its own module. Which do not, and what is their
nearest?

```python
# off = similar.copy()
# np.fill_diagonal(off, -1)                    # a lesson against itself left out
# pairs = [(float(off[i, j]), i + 1, j + 1) for i in range(24) for j in ____]
# value, first, second = ____
# print(f"most similar: Lessons {first} and {second}, {value:.2f}")
```

```python
# module = [1] * 8 + ____
# near = [max((off[i, j], j) for j in range(24))[1] for i in range(24)]
# same = sum(____ for i in range(24))
# print(f"nearest in its own module: {same} of 24")
# print("the others:", [(i + 1, near[i] + 1) for i in range(24) if ____])
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
off = similar.copy()
np.fill_diagonal(off, -1)                    # a lesson against itself left out
pairs = [(float(off[i, j]), i + 1, j + 1)
         for i in range(24) for j in range(i + 1, 24)]
value, first, second = max(pairs)
print(f"most similar: Lessons {first} and {second}, {value:.2f}")

module = [1] * 8 + [2] * 8 + [3] * 4 + [4] * 4
near = [max((off[i, j], j) for j in range(24))[1] for i in range(24)]
same = sum(module[i] == module[near[i]] for i in range(24))
print(f"nearest in its own module: {same} of 24")
print("the others:",
      [(i + 1, near[i] + 1) for i in range(24) if module[i] != module[near[i]]])
~~~

~~~text
most similar: Lessons 2 and 7, 0.70
nearest in its own module: 21 of 24
the others: [(9, 6), (17, 8), (21, 2)]
~~~
</details>

**(a)** $\mathbf{a} \cdot \mathbf{b} = 4 \cdot 3 + 3 \cdot 4 = 24$ and both lengths are 5, so
$\cos(\mathbf{a}, \mathbf{b}) = 24/25 = 0.96$; $2\mathbf{a}$ has the direction of $\mathbf{a}$, so 1; $-\mathbf{a}$
the opposite one, so $-1$.

**(b)** Lessons 2 and 7, with 0.70: the relational model's keys and references, and the table definitions of
PostgreSQL.

**(c)** For 21 of the 24 lessons the nearest other lesson is in its own module. The other three: Lesson 9's nearest is
Lesson 6, Lesson 17's is Lesson 8, and Lesson 21's is Lesson 2. These vectors stand for each page's title and the start
of its learning objectives (Step 2), and that much places 21 of the 24 lessons beside a lesson of their own module.
<!-- #endregion -->

## Step 4: A search by meaning

A search by meaning embeds the question with the same model and orders the pages by their similarity with it.
`nearest(question, k)` does it in NumPy: every vector has length 1, so `page_vectors @ model.encode(question)` is the 24
cosines at once, and `np.argsort(-scores, kind="stable")[:k]` keeps the $k$ highest (`kind="stable"` keeps two equal
scores in lesson order). The cell then keeps the vectors in DuckDB, in a
column `embedding` of type `FLOAT[384]` (an array of 384 numbers) filled lesson by lesson, and orders the pages by
`array_cosine_similarity` in SQL. Last, it asks about the last seat, a name from Python code, `putconn`, and a typo.

**(a) Before you run it:** will NumPy and DuckDB give the same three lessons, with the same similarities?

```python
def nearest(question, k=3):
    """The k lessons nearest the question, with their similarity."""
    scores = page_vectors @ model.encode(question)
    best = np.argsort(-scores, kind="stable")[:k]
    return [(int(i) + 1, round(float(scores[i]), 3)) for i in best]

con.sql("ALTER TABLE pages ADD COLUMN embedding FLOAT[384]")
for lesson, vector in enumerate(page_vectors, start=1):
    con.execute("UPDATE pages SET embedding = ? WHERE lesson = ?", [vector, lesson])
question = "rank rows inside each group"
print("numpy:  ", nearest(question))
print("duckdb: ", con.execute("""
    SELECT lesson,
           round(array_cosine_similarity(embedding, ?::FLOAT[384])::DOUBLE, 3) AS s
    FROM pages ORDER BY s DESC LIMIT 3""", [model.encode(question)]).fetchall())
print("keyword:", keyword(question))
print("the last seat:", nearest("the last seat", 2))
seat = keyword("last seat")
read_in = [n for n in seat if texts[n - 1].lower().find("last seat") < reads[n - 1]]
print(f"'last seat' read in: {read_in};",
      f"past the cut in the other {len(seat) - len(read_in)}")
print("putconn:", keyword("putconn"), nearest("putconn", 1))
typo = model.encode(["the last seat", "the lsat seat"])
print("the lsat seat:", round(float(typo[0] @ typo[1]), 2), keyword("lsat seat"))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
numpy:   [(13, 0.556), (12, 0.386), (9, 0.264)]
duckdb:  [(13, 0.556), (12, 0.386), (9, 0.264)]
keyword: []
the last seat: [(13, 0.174), (17, 0.13)]
'last seat' read in: [17]; past the cut in the other 8
putconn: [23] [(22, 0.126)]
the lsat seat: 0.6 []
~~~
</details>

NumPy and DuckDB agree: Lessons 13, 12 and 9, with 0.56, 0.39 and 0.26. Lesson 13 is Window Functions and Rankings, and
the keyword search finds no page, since no page holds the question's characters in that order. "The last seat" goes
the other way: the words are in nine pages (Step 1), yet the search by meaning puts first Lesson 13, which does not hold
them, with 0.17, and Lesson 17 second, with 0.13. The next line shows part of why: of the nine pages, the model reads
"last seat" in Lesson 17 only, where it is in the title; in the other eight it lies past the cut. Lesson 17's words are
read, and it still ranks second: words read are not enough to rank first. The keyword search finds
`putconn` in Lesson 23's page, and the search by meaning puts Lesson 22 first, with 0.13. A typo, "lsat", gives 0.6
with the right words' vector, and the keyword search finds nothing.
<!-- #endregion -->

### Your part: five questions, and the search in SQL

**(b)** In a new cell, for each of these five questions print, on one line, `nearest(q, 1)` and `keyword(q)`:
"store each fact once to avoid anomalies", "which servers keep working when the network is cut", "the moving average of
the last three months", "two students take the final place in a full class at the same moment", "what does a cache do
when the data changes".

**(c)** Write `search(question, k)`: one DuckDB query that returns `lesson`, `title` and the similarity, rounded to
three decimals, highest first. Run `search("what does a cache do when the data changes", 3)`, print each lesson with its
similarity and, on the next line, its title, and say whether its lessons are those of `nearest`.

```python
# for n, q in enumerate(["store each fact once to avoid anomalies",
#                        ____], start=1):
#     print(f"{n}: nearest {____}, keyword {____}")
```

```python
# def search(question, k):
#     """The k lessons nearest the question: lesson, title, similarity."""
#     return con.execute("""
#         SELECT lesson, title, round(____, 3) AS s
#         FROM pages ORDER BY ____ LIMIT ?""",
#         [model.encode(question), k]).fetchall()
#
# question = "what does a cache do when the data changes"
# found = search(question, 3)
# for lesson, title, s in found:
#     print(lesson, s)
#     print("   ", title)
# print("the same lessons as nearest:", ____)
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
for n, q in enumerate(["store each fact once to avoid anomalies",
                       "which servers keep working when the network is cut",
                       "the moving average of the last three months",
                       "two students take the final place in a full class"
                       " at the same moment",
                       "what does a cache do when the data changes"], start=1):
    print(f"{n}: nearest {nearest(q, 1)}, keyword {keyword(q)}")

def search(question, k):
    """The k lessons nearest the question: lesson, title, similarity."""
    return con.execute("""
        SELECT lesson, title,
               round(array_cosine_similarity(
                   embedding, ?::FLOAT[384])::DOUBLE, 3) AS s
        FROM pages ORDER BY s DESC, lesson LIMIT ?""",
        [model.encode(question), k]).fetchall()

question = "what does a cache do when the data changes"
found = search(question, 3)
for lesson, title, s in found:
    print(lesson, s)
    print("   ", title)
print("the same lessons as nearest:",
      [row[0] for row in found] == [n for n, _ in nearest(question, 3)])
~~~

~~~text
1: nearest [(5, 0.454)], keyword []
2: nearest [(17, 0.354)], keyword []
3: nearest [(14, 0.407)], keyword []
4: nearest [(8, 0.225)], keyword []
5: nearest [(21, 0.422)], keyword []
21 0.422
    Redis Concepts and Practice: Keys, Values and a Cache in Front of the Database
24 0.334
    Implementation Patterns: DAOs, Repositories and SQLAlchemy's ORM
8 0.321
    Changing Data in PostgreSQL: INSERT, UPDATE, DELETE and Transactions
the same lessons as nearest: True
~~~
</details>

**(a)** Yes: the same lessons, 13, 12 and 9, with the same similarities.

**(b)** The search by meaning puts first Lesson 5 (normalization and its anomalies), 17 (replicas and the CAP theorem),
14 (moving averages), 8 (transactions) and 21 (the cache), with similarities from 0.23 to 0.45; the keyword search finds
none of the five, since no page holds a whole question's characters. The fourth question, in other words than Lesson
8's, has the lowest similarity of the five, and Lesson 8 is still first.

**(c)** Lessons 21, 24 and 8, with 0.422, 0.334 and 0.321: the same three as `nearest`. The second key of the
`ORDER BY`, `lesson`, decides the order of two pages with the same rounded similarity.
<!-- #endregion -->

## Step 5: Which vectors to embed again

A stored vector was made from its text by one model: when the text or the model changes, the vector is a copy of
something that no longer exists, like a cached answer ([section 4 of the concept page](l25_concept_text_embeddings.qmd#c4-copy)).
The cell stores beside each vector the model that made it, with its revision's first seven characters, in `model`, and
the MD5 hash of the text it was made from in `text_md5`: `md5(text)` is 32 hexadecimal characters computed from the
text. Then it adds a sentence at the end of Lesson 21's text, lists the rows whose text no longer matches its hash, and
embeds Lesson 21's new text.

**(a) Before you run it:** predict the two lines: which lessons changed since they were embedded, and whether Lesson
21's vector changes.

```python
con.sql("ALTER TABLE pages ADD COLUMN model VARCHAR")
con.sql("ALTER TABLE pages ADD COLUMN text_md5 VARCHAR")
con.execute("UPDATE pages SET model = ?, text_md5 = md5(text)",
            [f"{MODEL}@{REVISION[:7]}"])
con.sql("""UPDATE pages SET text = text || 'One more sentence.'
           WHERE lesson = 21""")               # a revision at the page's end
print("changed since embedded:",
      con.sql("SELECT lesson FROM pages WHERE md5(text) <> text_md5").fetchall())
text21 = con.sql("SELECT text FROM pages WHERE lesson = 21").fetchone()[0]
print("vector changed:", not np.allclose(model.encode(text21), page_vectors[20]))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
changed since embedded: [(21,)]
vector changed: False
~~~
</details>

The hash flags Lesson 21, and no other row. Its vector does not change, because the sentence went in past the cut: the
model reads the same first 879 characters as before. The hash cannot tell an edit the model reads from one it does not
read; it flags the row, and embedding the row again gives the right vector in both cases.
<!-- #endregion -->

### Your part: a new title, and a new model

**(b)** In a new cell: make `new9`, Lesson 9's text with its first line, "# Lesson 9: Row Stores and Column Stores:
Storage Layouts, Compression and Vectorized Execution", replaced by "# Lesson 9: Row and Column Stores", and `UPDATE`
the row. Keep in `stale` the lessons whose text changed since they were embedded, and print it. For each one, embed its
text, print the cosine of the new vector with the old one (`page_vectors`), and update `embedding` and `text_md5` in
one `UPDATE`, with `text_md5 = md5(text)` in SQL. Last, print the rows changed since embedded again. Leave
`page_vectors` as it is: only the column `embedding` changes.

**(c)** `NEW_MODEL = "sentence-transformers/all-MiniLM-L12-v2@c004d8e"`: count, by one query on `model`, the rows a
change to this model would embed again.

```python
# new9 = "# Lesson 9: Row and Column Stores" + texts[8][texts[8].index("\n"):]
# con.execute("UPDATE pages SET text = ? WHERE lesson = 9", [new9])
# stale = [n for (n,) in con.sql("""
#     SELECT lesson FROM pages WHERE ____ ORDER BY lesson""").fetchall()]
# print("changed since embedded:", stale)
# for n in stale:
#     text = con.execute("SELECT text FROM pages WHERE lesson = ?",
#                        [n]).fetchone()[0]
#     vector = model.encode(text)
#     print(f"Lesson {n}: cosine with the old vector", round(cosine(____), 3))
#     con.execute("""UPDATE pages SET ____ WHERE lesson = ?""", [vector, n])
# print("changed since embedded:", con.sql(
#     "SELECT lesson FROM pages WHERE md5(text) <> text_md5").fetchall())
```

```python
# NEW_MODEL = "sentence-transformers/all-MiniLM-L12-v2@c004d8e"
# again = con.execute("SELECT count(*) FROM pages WHERE ____",
#                     [NEW_MODEL]).fetchone()[0]
# print(f"to embed again for {NEW_MODEL}: {again} rows")
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
new9 = "# Lesson 9: Row and Column Stores" + texts[8][texts[8].index("\n"):]
con.execute("UPDATE pages SET text = ? WHERE lesson = 9", [new9])
stale = [n for (n,) in con.sql("""
    SELECT lesson FROM pages WHERE md5(text) <> text_md5
    ORDER BY lesson""").fetchall()]
print("changed since embedded:", stale)
for n in stale:
    text = con.execute("SELECT text FROM pages WHERE lesson = ?",
                       [n]).fetchone()[0]
    vector = model.encode(text)
    print(f"Lesson {n}: cosine with the old vector",
          round(cosine(vector, page_vectors[n - 1]), 3))
    con.execute("""UPDATE pages SET embedding = ?, text_md5 = md5(text)
                   WHERE lesson = ?""", [vector, n])
print("changed since embedded:", con.sql(
    "SELECT lesson FROM pages WHERE md5(text) <> text_md5").fetchall())

NEW_MODEL = "sentence-transformers/all-MiniLM-L12-v2@c004d8e"
again = con.execute("SELECT count(*) FROM pages WHERE model <> ?",
                    [NEW_MODEL]).fetchone()[0]
print(f"to embed again for {NEW_MODEL}: {again} rows")
~~~

~~~text
changed since embedded: [9, 21]
Lesson 9: cosine with the old vector 0.976
Lesson 21: cosine with the old vector 1.0
changed since embedded: []
to embed again for sentence-transformers/all-MiniLM-L12-v2@c004d8e: 24 rows
~~~
</details>

**(a)** `[(21,)]` and `False`: the hash flags Lesson 21, and its vector stays the same.

**(b)** Lessons 9 and 21 changed. Lesson 9's new title is in what the model reads, so its vector moves: 0.976 with the
old one. Lesson 21's edit lies past the cut, and its new vector is the old one, 1.0. After the `UPDATE` no row is
flagged. `page_vectors` still holds the vectors of the pages as they were read, so Exercise 1's `nearest` reads those.

**(c)** All 24 rows: every vector was made by the other model, so a new model means embedding the whole table again.
A vector is compared only with vectors of the model that made it
([Three more things on the concept page](l25_concept_text_embeddings.qmd#to-read-later)).
<!-- #endregion -->

## Your Turn

### Exercise 1: Six questions, two searches

Six questions, each with the lesson that answers it, are given in the cell below as `QUESTIONS` and `ANSWERS`.

**(a)** Keep in `results`, a table, each question, its answer, `keyword(q)` and the lesson `nearest(q, 1)` puts first,
and print it.

**(b)** Count the questions each search gets right: by keyword, when it returns the answer alone; by meaning, when
its first lesson is the answer; and by either.

**(c)** Two questions neither search gets right. For each, find where the words that answer it begin in its page
(`text.find`): "quicker to read" in Lesson 21, "a field of any element of an array" in Lesson 20, and compare that with
`characters_read` of the page. For the second, print `nearest(q, 2)`.

**Hint:** `texts` holds the pages as Step 2 read them; `reads` holds `characters_read` of each.

```python
QUESTIONS = ["selectinload", "FOR UPDATE NOWAIT",
             "read a Parquet file without loading it",
             "connections kept open and lent",
             "a copy of an answer that is quicker to read",
             "a field inside an array of documents"]
ANSWERS = [24, 8, 10, 23, 21, 20]               # the lesson that answers each
# TODO: (a) results, (b) the three counts, (c) the two misses
```

<!-- #region -->
<details><summary>Solution</summary>

~~~python
results = pd.DataFrame({
    "question": QUESTIONS, "answer": ANSWERS,
    "keyword": [keyword(q) for q in QUESTIONS],
    "meaning": [nearest(q, 1)[0][0] for q in QUESTIONS]})
print(results)

by_keyword = [k == [a] for k, a in zip(results["keyword"], ANSWERS)]
by_meaning = [m == a for m, a in zip(results["meaning"], ANSWERS)]
print("right by keyword:", sum(by_keyword), "| by meaning:", sum(by_meaning),
      "| by either:", sum(k or m for k, m in zip(by_keyword, by_meaning)))

for n, words in [(21, "quicker to read"),
                 (20, "a field of any element of an array")]:
    print(f"Lesson {n}: {words!r} at character {texts[n - 1].find(words):,};",
          f"read: {characters_read(texts[n - 1]):,}")
print(nearest(QUESTIONS[5], 2))
~~~

~~~text
                                      question  answer keyword  meaning
0                                 selectinload      24    [24]       22
1                            FOR UPDATE NOWAIT       8     [8]       23
2       read a Parquet file without loading it      10      []       10
3               connections kept open and lent      23      []       23
4  a copy of an answer that is quicker to read      21      []       16
5         a field inside an array of documents      20      []       18
right by keyword: 2 | by meaning: 2 | by either: 4
Lesson 21: 'quicker to read' at character 2,810; read: 879
Lesson 20: 'a field of any element of an array' at character 305; read: 875
[(18, 0.472), (20, 0.414)]
~~~
</details>

**(a)** The keyword search returns Lesson 24 for `selectinload` and Lesson 8 for `FOR UPDATE NOWAIT`, and nothing for
the other four; the search by meaning puts first Lessons 22, 23, 10, 23, 16 and 18.

**(b)** Two right by keyword (the two code names), two by meaning (the Parquet file and the pool's connections), four
by either: each search gets right two questions the other gets wrong.

**(c)** In Lesson 21 the words that answer the question begin at character 2,810, and the model reads 879: the answer
lies past the cut, so the page's vector cannot stand for it. In Lesson 20 they begin at character 305, inside the 875
characters read, and yet the search by meaning puts Lesson 18 first (0.47) and Lesson 20 second (0.41). Not every miss
is the cut.
<!-- #endregion -->

### Exercise 2: Four searches for the course's pages

A help page for the course needs four searches. For each, choose keyword search, search by meaning or both, and the
text to embed, if any, and support the choice with an output measured in this lab (Steps 1 to 5 and Exercise 1):

**(a)** a box where students type questions in their own words;

**(b)** the list of every page that uses `FOR UPDATE`;

**(c)** "pages like this one" under each page;

**(d)** a chatbot that must quote the paragraph that answers a question.

**(e)** What does the table keep beside each vector, and when is a row embedded again?

<!-- #region -->
*Your answers, in this text cell:*

**(a)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(a)** Both. The search by meaning for questions in the student's own words: in Step 4 (b) it put the right lesson
first for all five questions, and the keyword search found none. The keyword search when a code name is typed: in
Exercise 1 it alone found `selectinload` and `FOR UPDATE NOWAIT`.

**(b)** Keyword search, with nothing to embed: the list needs a yes or no for every page, and in Step 1 (b)
`keyword("FOR UPDATE")` gave exactly the pages that hold the words, 8, 23 and 24, in any case.

**(c)** Search by meaning on the page vectors as they are: they stand for each page's title and the start of its
learning objectives, and in Step 3 (c) that placed 21 of the 24 lessons nearest a lesson of their own module.

**(d)** Not the page vectors: the answer may lie past the cut, as Lesson 21's did at character 2,810 of a page whose
vector stands for its first 879 (Exercise 1 (c)). The texts to embed are parts of the pages short enough for the model
to read whole; Lesson 26 goes on from there.

**(e)** `model`, the model and its revision, and `text_md5`, the hash of the text the vector was made from. A row is
embedded again when either differs: when `md5(text)` no longer equals `text_md5`, as Lessons 9 and 21 in Step 5, or
when the search's model is another, which in Step 5 (c) meant all 24 rows.
</details>
<!-- #endregion -->

## Summary

- A page of text is one value: `read_text` reads each file as a row, `length` counts its characters and `size` its
  bytes; Lessons 1 and 8 have two bytes more than characters, for their two middle dots. `ILIKE` finds characters in
  any case: "last seat" in nine pages, "final seat" in none, and "lock" inside "blocks" and "clock".
- The model turns a text into 384 numbers of length 1, but reads at most 254 word pieces of it: of the 24 pages,
  22,287 of 838,596 characters (2.7%), each page's title and the start of its learning objectives.
- For vectors of length 1 the cosine similarity is the inner product, and `vectors @ vectors.T` gives every pair at
  once. The page vectors placed 21 of the 24 lessons nearest a lesson of their own module.
- The search by meaning found the right page for five questions in other words, where the keyword search found none;
  the keyword search found the code names. In Exercise 1 each got two of six right, four by either.
- Beside each vector, `model` and `text_md5` say which rows to embed again: a changed hash or another model.
  [Three more things on the concept page](l25_concept_text_embeddings.qmd#to-read-later) and
  [the exercise page](l25_exercises_text_embeddings.qmd) go on from here.
