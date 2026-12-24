---
title: "Lab: A RAG Backend: Ingestion That Runs Again and Search Behind One Interface"
unit: "V"
lesson: 28
type: lab
runtime: colab
tags: [RAG, backend, ingestion, vector store, hash, LanceDB, gold set, final project]
difficulty: intermediate
duration: "80 mins"
---

# Lab: A RAG Backend: Ingestion That Runs Again and Search Behind One Interface

**Goal:** build the final project's backend on the course's pages: ingest a folder of texts into a vector store, each
part stored with its file, its section, the file's hash and the embedding model; search it through the backend's
interface; plan an ingestion from the files' hashes and run it again after the texts change, so that no part is added
twice and no old part is left; and examine what the backend does not guarantee by itself: a table opened before an
ingestion, a run stopped between its two writes, and old questions after new texts. This lab goes with the concept page
[A RAG Backend: Ingestion That Runs Again and Search Behind One Interface](l28_concept_rag_backend.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. The Setup installs LanceDB and copies the course's pages into a working folder; Step 1 defines the backend and ingests the pages, Step 2 searches through its interface, Step 3 changes the texts and ingests again, Step 4 opens the store from another program and a new backend, and Step 5 runs the gold set again; the two exercises of *Your Turn* write an ingestion that only adds, then compare a file's hash with a section's. In class: the Setup and Steps 1 to 5; afterwards: the two exercises of *Your Turn*. Each Step runs a given cell: predict its part (a) first, in a text cell, then run it, then write your part in a new cell.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u05_ai/l28_lab_rag_backend.ipynb)

<!-- #region -->
**Start here:** run the install cell and the Setup first, at the start of class: they take about ten seconds; read
"Why this matters" on the concept page meanwhile. Step 1's ingestion takes about two and a half minutes: start it, then
work the made-up store of [section 2 of the concept page](l28_concept_rag_backend.qmd#c2-plan) while it runs. Step 3's
ingestion takes about half a minute, and so does Exercise 1 of *Your Turn*. The lab changes its own copy of the pages,
in `/tmp/collection`, never the course's files.
<!-- #endregion -->

## Setup

The install cell installs LanceDB, the vector store of [Lesson 26](l26_concept_vector_search.qmd), at a fixed version.
It is alone in its cell, so running the second cell again installs nothing.

The second cell:

- copies the 24 course pages of [Lesson 25](l25_concept_text_embeddings.qmd) into `COLLECTION`, the folder
  `/tmp/collection`. That folder is the collection the backend ingests, and it is a copy: Step 3 adds pages to it,
  changes one and deletes another, and the course's files stay as they are. `copy_texts` reads the pages from the
  course's folder when the lab runs in it, and downloads them from the course's site on Colab;
- empties `STORE`, the folder `/tmp/chat_store` where the backend keeps its store, so that your counts are the ones
  shown here;
- defines `md5(text)`, Lesson 25's hash written in Python with `hashlib`: it gives the 32 hexadecimal characters that
  DuckDB's `md5` gives for the same text;
- turns off the notes that LanceDB, `transformers` and the model's download would print (a long text, the download's
  progress, a missing token): they say nothing about the results, and the outputs then show only what the cells print.

```python
%pip install -q lancedb==0.42.1
```

```python
import hashlib
import math
import os
import re
import shutil
import subprocess
import sys
import time
import warnings
from pathlib import Path

os.environ["LANCEDB_LOG"] = "error"             # no notes from LanceDB's engine
import lancedb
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

URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u05_ai/data"              # on Colab: the course's site
MODEL = "sentence-transformers/all-MiniLM-L6-v2"
REVISION = "1110a243fdf4706b3f48f1d95db1a4f5529b4d41"   # Lesson 25's version
COLLECTION = Path("/tmp/collection")            # the texts: a copy to change
STORE = "/tmp/chat_store"                       # the backend's store: a folder

def copy_texts(name):
    """Copy the texts of the course's data/<name> into COLLECTION: from the
    course's folder when the lab runs in it, else from the course's site."""
    here = Path("data") / name
    if here.exists():
        files = pd.read_csv(here / "index.csv")["file"]
        for file in files:
            shutil.copy(here / file, COLLECTION / file)
    else:
        files = pd.read_csv(f"{URL}/{name}/index.csv")["file"]
        for file in files:
            reply = requests.get(f"{URL}/{name}/{file}", timeout=60)
            reply.raise_for_status()
            (COLLECTION / file).write_bytes(reply.content)
    return len(files)

def md5(text):
    """The text's MD5 hash, as DuckDB's md5(text) gives it (Lesson 25)."""
    return hashlib.md5(text.encode("utf-8")).hexdigest()

shutil.rmtree(COLLECTION, ignore_errors=True)   # a fresh start, so that your
shutil.rmtree(STORE, ignore_errors=True)        # counts are the ones shown
COLLECTION.mkdir()
print(copy_texts("pages"), "files copied into", COLLECTION)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
24 files copied into /tmp/collection
~~~
</details>

The collection holds the 24 pages, one file each, and the store holds nothing yet: Step 1 builds it.
<!-- #endregion -->

## Step 1: The backend and a first ingestion

The next cell defines the class `Backend`, the final project's backend: [Lesson 27](l27_concept_rag_concepts.qmd)'s
indexing pipeline and the retrieval stage of its answering pipeline, behind one interface. Its four methods are that
interface:

- `plan(folder)` compares each file of the folder with the store by its name, the MD5 hash of its text and the
  embedding model, and returns four sorted lists of file names: new, changed, removed and unchanged;
- `ingest(folder)` brings the store up to the folder: first it deletes the parts of changed and removed files, then it
  cuts and embeds the new and changed files and adds their parts. It returns the plan's four counts and the parts
  added and deleted;
- `search(question, k=3)` gives the k parts nearest the question, nearest first, as a DataFrame of file, section, text
  and similarity;
- `files()` gives how many parts the store holds for each file.

A method whose name starts with `_` is not part of the interface: `_table()` opens the table `parts` (`None` before the
first ingestion), `_parts_of(text)` is Lesson 26's cut, and `_stored()` gives each stored file's set of (hash, model)
pairs. Each part is stored with its file, its section, its text, the file's hash (`file_md5`), the embedding model
(`model`: its name and the first seven characters of its revision, as in Lesson 25) and its vector. `report(done)`
prints one line for an ingestion.

How `plan` makes its four lists. `now` maps each file of the folder to the hash of its text. `before`, from `_stored()`,
maps each stored file to its set of (hash, model) pairs: `pairs.setdefault(r.file, set())` gives the set of the row's
file, made empty the first time the file is met, and `.add(...)` puts the row's pair in it. `same` holds the files whose
set is exactly `{(now[f], self.model_id)}`, one pair: their hash now with this backend's model. The rest works on the
two dictionaries' keys, the file names: `now.keys() - before.keys()`, in the folder and not stored, is new;
`before.keys() - now.keys()`, stored and no longer in the folder, is removed; `now.keys() & before.keys() - same` is
changed. Python applies `-` before `&`, so that last one reads `now.keys() & (before.keys() - same)`; grouped either
way it is the same set, the files in the folder and stored, less the unchanged ones.

The cell then makes a backend on `STORE`, prints its plan's counts, ingests the collection (about two and a half
minutes), prints the parts stored, and ingests a second time with nothing changed.

**(a)** Before you run it: what will the second ingestion's line say?

<!-- #region -->
*Your prediction for (a), in this text cell:*
<!-- #endregion -->

```python
class Backend:
    """The project's backend: the one place that reads and writes the store.
    Callers give folders and questions and get Python values back."""

    def __init__(self, store, model_name=MODEL, revision=REVISION):
        self.model = SentenceTransformer(model_name, revision=revision,
                                         device="cpu")
        self.model_id = f"{model_name}@{revision[:7]}"   # as in Lesson 25
        self.db = lancedb.connect(store)                  # a folder on disk

    def _table(self):
        """The table of parts, opened now; None before the first ingestion."""
        if "parts" in self.db:
            return self.db.open_table("parts")
        return None

    def _parts_of(self, text, size=254):
        """Lesson 26's cut: each section (a heading and the text under it)
        cut into the fewest parts of at most `size` word pieces."""
        found = []
        for section in re.split(r"\n(?=##+ [^\n]*\n\n[^#])", text):
            heading = section.split("\n")[0].lstrip("# ")
            spans = self.model.tokenizer(section, add_special_tokens=False,
                                         return_offsets_mapping=True)
            spans = spans["offset_mapping"]
            if not spans:                          # no text: no part
                continue
            n = math.ceil(len(spans) / size)       # parts in this section
            step = math.ceil(len(spans) / n)       # word pieces a part, at most
            for i in range(0, len(spans), step):
                last = min(i + step, len(spans)) - 1
                found.append((heading, section[spans[i][0]:spans[last][1]]))
        return found

    def _stored(self):
        """Each stored file's set of (hash, model) pairs."""
        table = self._table()
        if table is None:
            return {}
        pairs = {}
        for r in table.to_pandas()[["file", "file_md5", "model"]].itertuples():
            pairs.setdefault(r.file, set()).add((r.file_md5, r.model))
        return pairs

    def plan(self, folder):
        """What an ingestion must do with each file of the folder and each
        stored file: new, changed, removed or unchanged."""
        now = {f.name: md5(f.read_text(encoding="utf-8"))
               for f in Path(folder).glob("*.md")}
        before = self._stored()
        same = {f for f in now if before.get(f) == {(now[f], self.model_id)}}
        return {"new": sorted(now.keys() - before.keys()),
                "changed": sorted(now.keys() & before.keys() - same),
                "removed": sorted(before.keys() - now.keys()),
                "unchanged": sorted(same)}

    def ingest(self, folder):
        """Bring the store up to the folder: first delete the parts of changed
        and removed files, then add the parts of new and changed ones."""
        todo = self.plan(folder)
        gone = todo["changed"] + todo["removed"]
        deleted = 0
        if gone:                                    # a quote doubled: Lesson 22
            names = ", ".join("'" + f.replace("'", "''") + "'" for f in gone)
            deleted = self._table().count_rows(f"file IN ({names})")
            self._table().delete(f"file IN ({names})")   # the first write
        rows = []
        for file in todo["new"] + todo["changed"]:
            text = (Path(folder) / file).read_text(encoding="utf-8")
            rows += [(file, heading, part, md5(text), self.model_id)
                     for heading, part in self._parts_of(text)]
        if rows:                                    # the second write
            new = pd.DataFrame(rows, columns=["file", "section", "text",
                                              "file_md5", "model"])
            new["vector"] = list(self.model.encode(new["text"].tolist()))
            if self._table() is None:
                self.db.create_table("parts", new)
            else:
                self._table().add(new)
        counts = {what: len(files) for what, files in todo.items()}
        return {**counts, "added": len(rows), "deleted": deleted}

    def search(self, question, k=3):
        """The k parts nearest the question, nearest first: file, section,
        text and cosine similarity, in a DataFrame; nothing of the store."""
        found = (self._table().search(self.model.encode(question))
                 .distance_type("cosine").limit(k).to_pandas())
        found["similarity"] = (1 - found["_distance"]).round(2)
        return found[["file", "section", "text", "similarity"]]

    def files(self):
        """How many parts the store holds for each file."""
        table = self._table()
        if table is None:
            return {}
        return table.to_pandas()["file"].value_counts().sort_index().to_dict()

def report(done):
    """One line for what an ingestion found and did."""
    kinds = ", ".join(f"{done[k]} {k}"
                      for k in ("new", "changed", "removed", "unchanged"))
    print(f"{kinds}; parts: {done['added']:,} added, {done['deleted']:,} deleted")

backend = Backend(STORE)
print({what: len(files) for what, files in backend.plan(COLLECTION).items()})
start = time.perf_counter()
report(backend.ingest(COLLECTION))              # about two and a half minutes
first = time.perf_counter() - start             # Step 4 compares with it
print(f"{sum(backend.files().values()):,} parts stored")
report(backend.ingest(COLLECTION))              # again, nothing changed
print(f"{sum(backend.files().values()):,} parts stored")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
{'new': 24, 'changed': 0, 'removed': 0, 'unchanged': 0}
24 new, 0 changed, 0 removed, 0 unchanged; parts: 1,201 added, 0 deleted
1,201 parts stored
0 new, 0 changed, 0 removed, 24 unchanged; parts: 0 added, 0 deleted
1,201 parts stored
~~~
</details>

The store was empty, so the first plan found all 24 files new, and the ingestion cut and embedded them: 1,201 parts,
the parts of Lesson 26. That answers (a): the second plan found the 24 files unchanged, so the second ingestion
deleted nothing and added nothing, and the store still holds 1,201 parts. Running the ingestion again with no change
costs a plan and writes nothing.
<!-- #endregion -->

### Your part: the parts of each file, and a file written again

**(b)** Make `counts = backend.files()`, and print the file with the most parts, the one with the fewest, and the sum
of the counts.

**(c)** Write Lesson 1's file again with the same text, as the commented lines do, then print which list of
`backend.plan(COLLECTION)` holds it. Why that list?

```python
# counts = ____
# print("most:", max(counts, key=counts.get), max(counts.values()))
# fewest = min(counts.values())
# print("fewest:", [f for f, n in counts.items() if ____][0], fewest)
# print("all:", ____)
# one = COLLECTION / "l01_concept_data_lifecycle.md"
# one.write_text(one.read_text(encoding="utf-8"), encoding="utf-8")
# print([what for what, files in backend.plan(COLLECTION).items() if ____ in files])
```

<!-- #region -->
*Your answers, in this text cell:*

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
counts = backend.files()
print("most:", max(counts, key=counts.get), max(counts.values()))
fewest = min(counts.values())
print("fewest:", [f for f, n in counts.items() if n == fewest][0], fewest)
print("all:", sum(counts.values()))
one = COLLECTION / "l01_concept_data_lifecycle.md"
one.write_text(one.read_text(encoding="utf-8"), encoding="utf-8")
print([what for what, files in backend.plan(COLLECTION).items()
       if one.name in files])
~~~

~~~text
most: l20_concept_mongodb_aggregation.md 65
fewest: l01_concept_data_lifecycle.md 36
all: 1201
['unchanged']
~~~
</details>

**(b)** Lesson 20's page has the most parts, 65, and Lesson 1's the fewest, 36; the counts add up to the 1,201 parts
stored. **(c)** The file is in the list `unchanged`. Writing it again changed its date, not its text: the plan compares
the hash of the text, which is the same, and never the date, so an ingestion would not embed it again.
<!-- #endregion -->

## Step 2: Search through the interface

The next cell asks the backend a question, "How many bytes does a PostgreSQL page hold?", and prints the type and the
columns of what `search` returns; `show` prints each part's file, the first 30 characters of its section and its
similarity. Then it runs Lesson 26's gold set through the backend:

- `GOLD`, twenty questions, each with the lesson that answers it;
- `lesson_of(file)`, a page's lesson read from its file's name;
- `hit_at(k)`, Lesson 26's hit@k: the share of the gold questions whose lesson is the lesson of one of their k nearest
  parts;
- `nearest()`, each gold question's three nearest parts (file and section), kept in `last` for Step 5.

Last, `kept` opens the table `parts` directly, past the backend, for Step 4. That looks inside the store on purpose,
for the lesson only: a caller of the backend never opens its table.

**(a)** Before you run it: will hit@1, hit@3 and hit@5 be Lesson 26's?

<!-- #region -->
*Your prediction for (a), in this text cell:*
<!-- #endregion -->

```python
def show(found):
    """The parts' file, section (its first 30 characters) and similarity."""
    shown = found.assign(section=found["section"].str[:30])
    print(shown[["file", "section", "similarity"]].to_string(index=False))

question = "How many bytes does a PostgreSQL page hold?"
found = backend.search(question)
print(type(found).__name__, list(found.columns))
show(found)

GOLD = {  # Lesson 26's gold set: a question, the lesson that answers it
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

def lesson_of(file):
    """A course page's lesson, from its file's name: l09_... is 9."""
    return int(file[1:3])

def nearest():
    """For each gold question, its three nearest parts: file and section."""
    return {q: backend.search(q)[["file", "section"]].values.tolist()
            for q in GOLD}

def hit_at(k):
    """Lesson 26's hit@k: the share of the gold questions whose lesson is
    the lesson of one of their k nearest parts."""
    return sum(lesson in [lesson_of(f) for f in backend.search(q, k)["file"]]
               for q, lesson in GOLD.items()) / len(GOLD)

print("hit@1, hit@3, hit@5:", [hit_at(k) for k in (1, 3, 5)])
last = nearest()                                # Step 5 compares with it
kept = lancedb.connect(STORE).open_table("parts")   # outside the backend
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
DataFrame ['file', 'section', 'text', 'similarity']
                            file                    section  similarity
l09_concept_row_column_stores.md                      Pages        0.75
        l16_concept_benchmark.md A whole table, or an index        0.60
l09_concept_row_column_stores.md                    Summary        0.57
hit@1, hit@3, hit@5: [0.8, 0.9, 0.9]
~~~
</details>

`search` returned a pandas DataFrame of four columns, file, section, text and similarity: no table, no vector,
nothing of the store. The caller gave a question and got Python values back; the nearest part is Lesson 9's section
"Pages", at similarity 0.75. That answers (a): hit@1 = 0.8, hit@3 = 0.9 and hit@5 = 0.9 are the values Lesson 26
measured on its parts.
<!-- #endregion -->

### Your part: the sources, and the questions missed

**(b)** Write `sources(found)`, which gives each part's file and section in one text, a line for each part, and print
it for the question's parts, `found`.

**(c)** Which gold questions have a nearest part (`backend.search(q, 1)`) that is not of their lesson? Print each one's
lesson, the lesson found, and the question.

```python
# def sources(found):
#     return "\n".join(f"{file}, {section}" for file, section in ____)
# print(sources(found))
# for q, lesson in GOLD.items():
#     found_lesson = lesson_of(backend.search(q, 1)["file"][0])
#     if ____:
#         print(lesson, found_lesson, q)
```

<!-- #region -->
*Your answers, in this text cell:*

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
def sources(found):
    """Each part's file and section, a line for each part, in one text."""
    pairs = found[["file", "section"]].values.tolist()
    return "\n".join(f"{file}, {section}" for file, section in pairs)

print(sources(found))
for q, lesson in GOLD.items():
    found_lesson = lesson_of(backend.search(q, 1)["file"][0])
    if found_lesson != lesson:
        print(lesson, found_lesson, q)
~~~

~~~text
l09_concept_row_column_stores.md, Pages
l16_concept_benchmark.md, A whole table, or an index
l09_concept_row_column_stores.md, Summary
18 1 a field renamed after the reader's sample shortens the answer
22 23 a password with an at sign breaks the connection string
24 8 the INSERT is sent only at the flush
10 13 the minimum and maximum of each row group let a query skip it
~~~
</details>

**(b)** The three sources are Lesson 9's "Pages", Lesson 16's "A whole table, or an index" and Lesson 9's "Summary",
nearest first: what a reply built from these parts would cite. **(c)** Four questions, those of Lessons 18, 22, 24 and
10, have their nearest part in Lessons 1, 23, 8 and 13: Lesson 26's four misses at k = 1. Four misses of 20 questions
is hit@1 = 0.8.
<!-- #endregion -->

## Step 3: The texts change

The course's pages changed after Lesson 25 took its 24: Lessons 25 to 27 were written since. The next cell first copies
the store's folder to `BEFORE`, `/tmp/store_before`, for Exercise 1. Then it changes the collection, the lab's copy
only:

- it copies in the three new pages, Lessons 25 to 27's, from the course's `data/pages_update/`;
- it appends the line "Revised for Lesson 28." to Lesson 9's page, `nine`, and keeps its text before in `old_nine`
  (Exercise 2 uses it);
- it deletes Lesson 15's page, as if it were withdrawn.

Then it prints the plan, ingests the collection (about half a minute), and lists the versions of the table. The
versions come from `_table()`, which looks inside the store on purpose, for the lesson only: a caller of the backend
never needs them.

**(a)** Before you run it: what lines will the plan print?

<!-- #region -->
*Your prediction for (a), in this text cell:*
<!-- #endregion -->

```python
BEFORE = "/tmp/store_before"                    # a copy, for Exercise 1
shutil.rmtree(BEFORE, ignore_errors=True)
shutil.copytree(STORE, BEFORE)
print(copy_texts("pages_update"), "files copied in")   # Lessons 25-27's pages
nine = COLLECTION / "l09_concept_row_column_stores.md"
old_nine = nine.read_text(encoding="utf-8")     # Lesson 9's text before
nine.write_text(old_nine + "\nRevised for Lesson 28.\n", encoding="utf-8")
(COLLECTION / "l15_concept_data_at_scale.md").unlink()   # as if withdrawn
todo = backend.plan(COLLECTION)
for what in ("new", "changed", "removed"):
    for file in todo[what]:
        print(f"{what:8} {file}")
print(len(todo["unchanged"]), "unchanged")
report(backend.ingest(COLLECTION))
for v in backend._table().list_versions():      # a look inside the store
    print("version", v["version"], "holds", v["metadata"]["total_rows"], "parts")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
3 files copied in
new      l25_concept_text_embeddings.md
new      l26_concept_vector_search.md
new      l27_concept_rag_concepts.md
changed  l09_concept_row_column_stores.md
removed  l15_concept_data_at_scale.md
22 unchanged
3 new, 1 changed, 1 removed, 22 unchanged; parts: 203 added, 113 deleted
version 1 holds 1201 parts
version 2 holds 1088 parts
version 3 holds 1291 parts
~~~
</details>

That answers (a): the three pages of Lessons 25 to 27 are new, Lesson 9's page is changed (its text, so its hash, is
another), Lesson 15's is removed, and the other 22 are unchanged. The ingestion deleted 113 parts and added 203, and it
embedded only the four files new or changed. Each write made a version of the table: version 1 is Step 1's first
ingestion, with 1,201 parts; version 2 is this delete, 1,201 less 113, which is 1,088; version 3 is this add, 1,088
plus 203, which is 1,291. Step 1's second ingestion wrote nothing, so it made no version. Version 2 holds no part of
Lesson 9: between the two writes the store had none of its parts.
<!-- #endregion -->

### Your part: run it again, and the report's two counts

**(b)** Ingest the collection again and print the report; then print Lesson 9's and Lesson 15's parts in the store
(`backend.files()`, with `.get`).

**(c)** Account for the report's 113 and 203 from `counts` (Step 1 (b)) and `backend.files()`: print each file's parts
deleted, then each file's parts added, and the two sums.

```python
# report(backend.ingest(COLLECTION))
# print("Lesson 9:", backend.files().get(____), "Lesson 15:", ____)
# for file in todo["changed"] + todo["removed"]:
#     print("deleted", file, counts[file])
# for file in ____:
#     print("added  ", file, backend.files()[file])
# print("deleted:", ____, "added:", ____)
```

<!-- #region -->
*Your answers, in this text cell:*

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
report(backend.ingest(COLLECTION))
print("Lesson 9:", backend.files().get("l09_concept_row_column_stores.md"),
      "Lesson 15:", backend.files().get("l15_concept_data_at_scale.md"))
for file in todo["changed"] + todo["removed"]:
    print("deleted", file, counts[file])
for file in todo["new"] + todo["changed"]:
    print("added  ", file, backend.files()[file])
print("deleted:", sum(counts[f] for f in todo["changed"] + todo["removed"]),
      "added:", sum(backend.files()[f] for f in todo["new"] + todo["changed"]))
~~~

~~~text
0 new, 0 changed, 0 removed, 26 unchanged; parts: 0 added, 0 deleted
Lesson 9: 52 Lesson 15: None
deleted l09_concept_row_column_stores.md 52
deleted l15_concept_data_at_scale.md 61
added   l25_concept_text_embeddings.md 51
added   l26_concept_vector_search.md 53
added   l27_concept_rag_concepts.md 47
added   l09_concept_row_column_stores.md 52
deleted: 113 added: 203
~~~
</details>

**(b)** Nothing changed since Step 3's ingestion, so the plan found the 26 files unchanged and the run wrote nothing.
Lesson 9's page has 52 parts, its new ones only, and Lesson 15's has none (`None`: the store holds no part of that
file). No part was added twice and no old part is left. **(c)** Deleted: the parts of the changed and removed files,
Lesson 9's 52 and Lesson 15's 61 before the change, 113. Added: the parts of the new and changed files, 51, 53 and 47
for Lessons 25 to 27 and 52 for Lesson 9's new text, 203. Parts after an ingestion: those before, less those deleted,
plus those added: 1,201 less 113 plus 203 is 1,291.
<!-- #endregion -->

## Step 4: Another session

The store is a folder, `/tmp/chat_store`. The next cell:

- runs another Python program (`subprocess.run` starts a new process with `sys.executable`), which opens the folder
  with LanceDB and counts its parts;
- counts the parts of `kept`, the table opened in Step 2, before Step 3's ingestion;
- makes a new backend on the same folder, as a later session would, prints its plan's counts, and says whether that
  took under a tenth of Step 1's ingestion.

**(a)** Before you run it: what will the two counts be?

<!-- #region -->
*Your prediction for (a), in this text cell:*
<!-- #endregion -->

```python
program = ("import lancedb\n"
           f"table = lancedb.connect({STORE!r}).open_table('parts')\n"
           "print(table.count_rows(), 'parts')")
out = subprocess.run([sys.executable, "-c", program], capture_output=True,
                     text=True)
print("another program:", out.stdout.strip())
print("kept since Step 2:", kept.count_rows(), "parts")
start = time.perf_counter()
again = Backend(STORE)                          # a new session's backend
print({what: len(files) for what, files in again.plan(COLLECTION).items()})
print("opened in under a tenth of Step 1's ingestion:",
      time.perf_counter() - start < first / 10)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
another program: 1291 parts
kept since Step 2: 1201 parts
{'new': 0, 'changed': 0, 'removed': 0, 'unchanged': 26}
opened in under a tenth of Step 1's ingestion: True
~~~
</details>

That answers (a). The other program counted 1,291 parts, the store as Step 3 left it: the store is the folder, and
another program opens it with no part embedded again. `kept` still counts 1,201: it was opened before Step 3's
ingestion, and a table opened before an ingestion answers, by default, from the version it opened, with no error. That
is why the backend opens the table at each call, through `_table()`, and never keeps one. The new backend's plan found
the 26 files unchanged, so a later session searches the store as it is, with nothing to embed.
[Lesson 15](../u02_analytical/l15_concept_data_at_scale.qmd) said a session's files end with it; more exactly, they
last as long as the runtime. *Runtime, Restart session* starts a new Python process on the same disk, and
`/tmp/chat_store` is still there, as it was for the other program above (the Setup, run again, empties it on purpose);
a new runtime starts with an empty disk, and running the Setup and Step 1 again rebuilds the store.
<!-- #endregion -->

### Your part: another model, and a stop between the two writes

**(b)** Make `other = Backend(STORE)` and set `other.model_id = "another-model@0000000"`, as if it embedded with
another model; setting `model_id` by hand looks inside the backend on purpose, for the lesson only. Print its plan's
counts. Why those counts, and what would `other.ingest(COLLECTION)` do? Do not run it.

**(c)** Run only the first write of an ingestion, as a run stopped between its two writes would leave the store:
`backend._table().delete("file = 'l25_concept_text_embeddings.md'")` (a look inside, on purpose). Then print the list
of the plan that holds that file, ingest and print the report, and print that file's parts after.

```python
# other = Backend(STORE)
# other.model_id = "another-model@0000000"
# print({what: len(files) for what, files in ____.plan(COLLECTION).items()})
# backend._table().delete("file = 'l25_concept_text_embeddings.md'")
# print([what for what, files in backend.plan(COLLECTION).items() if ____ in files])
# report(____)
# print(backend.files()["l25_concept_text_embeddings.md"], "parts")
```

<!-- #region -->
*Your answers, in this text cell:*

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
other = Backend(STORE)
other.model_id = "another-model@0000000"     # a look inside, for the lesson only
print({what: len(files) for what, files in other.plan(COLLECTION).items()})
backend._table().delete("file = 'l25_concept_text_embeddings.md'")   # a stop
print([what for what, files in backend.plan(COLLECTION).items()
       if "l25_concept_text_embeddings.md" in files])
report(backend.ingest(COLLECTION))
print(backend.files()["l25_concept_text_embeddings.md"], "parts")
~~~

~~~text
{'new': 0, 'changed': 26, 'removed': 0, 'unchanged': 0}
['new']
1 new, 0 changed, 0 removed, 25 unchanged; parts: 51 added, 0 deleted
51 parts
~~~
</details>

**(b)** All 26 files are changed: every stored pair names the model of `backend`, and the plan of `other` compares it
with another model's name. Its ingestion would delete every part, all 1,291, and cut and embed the 26 files again: a
store's vectors were made by one model (Lesson 25), and a question embedded by another must not be compared with them.
**(c)** With its parts deleted, Lesson 25's page is new to the plan, which compares the folder with what is stored. The
next ingestion added its 51 parts back and repaired the store. Until it ran, a search could not return any part of
that file, with no error.
<!-- #endregion -->

## Step 5: Old questions, new parts

After an ingestion, run the gold set again and compare it with the run before: its hit@k, and each question's nearest
parts. The next cell computes hit@1, hit@3 and hit@5 again, puts each gold question's three nearest parts in `now`, and
counts the questions whose three nearest parts (file and section) differ from `last`, Step 2's. Then it shows the three
nearest parts of Step 2's question and of a question that Lesson 15's page, now removed, answered.

**(a)** Before you run it: will hit@k change?

<!-- #region -->
*Your prediction for (a), in this text cell:*
<!-- #endregion -->

```python
print("hit@1, hit@3, hit@5:", [hit_at(k) for k in (1, 3, 5)])
now = nearest()
moved = [q for q in GOLD if now[q] != last[q]]
print(len(moved), "of", len(GOLD), "gold questions have other nearest parts")
for question in ["How many bytes does a PostgreSQL page hold?",
                 "copies of each row with new keys by a cross join"]:
    print(question)
    show(backend.search(question))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
hit@1, hit@3, hit@5: [0.8, 0.9, 0.9]
2 of 20 gold questions have other nearest parts
How many bytes does a PostgreSQL page hold?
                            file                    section  similarity
l09_concept_row_column_stores.md                      Pages        0.75
     l27_concept_rag_concepts.md   The language model alone        0.62
        l16_concept_benchmark.md A whole table, or an index        0.60
copies of each row with new keys by a cross join
                          file                        section  similarity
    l11_concept_outer_joins.md Lesson 11: Outer Joins: Keepin        0.51
  l05_concept_normalization.md  The same fact in several rows        0.50
l06_concept_denormalization.md Built from the normalized tabl        0.49
~~~
</details>

That answers (a): hit@k did not change, 0.8, 0.9 and 0.9, yet 2 of the 20 gold questions have other nearest parts.
hit@k alone would not show it; comparing each question's nearest parts with the run before does. Step 2's question now
has a part of Lesson 27's page second, at 0.62: Lesson 16's part moved to third and Lesson 9's "Summary" left the
three. The question of Lesson 15's page finds parts of Lessons 11, 5 and 6, at 0.51 or less: no part of the removed
page is left to find.
<!-- #endregion -->

### Your part: the new second part, and the questions it moved

**(b)** Print the sentences about a page's bytes in Step 2's question's second part,
`backend.search(question)["text"][1]`. The cell above changed `question`, so set it again first.
`re.split(r"(?<=[.!?])\s+|\n+", text)` cuts a text into sentences and lines. What does each sentence say?

**(c)** Which gold questions have a part of Lessons 25 to 27 among their three nearest (`now`)? Print each one's lesson
and the question.

```python
# question = "How many bytes does a PostgreSQL page hold?"
# second = backend.search(question)["text"][1]
# for sentence in re.split(r"(?<=[.!?])\s+|\n+", second):
#     if ____:
#         print(sentence.strip())
# for q, parts in now.items():
#     if any(lesson_of(file) >= 25 for file, section in ____):
#         print(GOLD[q], q)
```

<!-- #region -->
*Your answers, in this text cell:*

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
question = "How many bytes does a PostgreSQL page hold?"   # the loop changed it
second = backend.search(question)["text"][1]
for sentence in re.split(r"(?<=[.!?])\s+|\n+", second):
    if "bytes" in sentence:
        print(sentence.strip())
for q, parts in now.items():
    if any(lesson_of(file) >= 25 for file, section in parts):
        print(GOLD[q], q)
~~~

~~~text
-> A PostgreSQL page holds 8 bytes.
- "A PostgreSQL page holds 8 bytes." is wrong: a page holds 8,192 bytes.
18 a field renamed after the reader's sample shortens the answer
24 the INSERT is sent only at the flush
~~~
</details>

**(b)** The first line is a wrong reply that Lesson 27's page quotes, "A PostgreSQL page holds 8 bytes."; the second
says that it is wrong and gives the right value: a page holds 8,192 bytes. The part holds both values, and a language
model given this part would read both (Lesson 29). **(c)** Two questions, those of Lessons 18 and 24, have a part of
the new pages among their three nearest. Each of them must have moved, since Step 2's store held no part of those
pages; the cell above counted 2 questions with other nearest parts, so these two are the ones that moved.
<!-- #endregion -->

## Your Turn

### Exercise 1: An ingestion that only adds

What does a backend leave if its ingestion never deletes? Write `AddOnly`, a subclass of `Backend` whose `ingest` is
`Backend`'s without its delete: the same plan, the same parts added, nothing deleted. Make `old = AddOnly(BEFORE)`, a
backend on Step 3's copy of the store, made before the texts changed, and ingest `COLLECTION` with it (about half a
minute). Then print:

- its report, and the parts it holds for Lesson 9's page, for Lesson 15's, and in all;
- the three nearest parts of Step 5's two questions (`show`);
- `old.plan(COLLECTION)`'s changed and removed files, after the ingestion;
- the old parts, those whose file is gone or whose hash is no longer their file's (`old._table().to_pandas()`, a look
  inside on purpose), and how many of them hold the text of a current part.

What does each output show about an ingestion that only adds?

```python
# TODO: AddOnly, its ingestion of COLLECTION into BEFORE's copy,
# and its old parts
```

<!-- #region -->
*Your answers, in this text cell:*
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
class AddOnly(Backend):
    """Backend's ingestion without its delete: it only adds."""

    def ingest(self, folder):
        todo = self.plan(folder)
        rows = []
        for file in todo["new"] + todo["changed"]:
            text = (Path(folder) / file).read_text(encoding="utf-8")
            rows += [(file, heading, part, md5(text), self.model_id)
                     for heading, part in self._parts_of(text)]
        if rows:
            new = pd.DataFrame(rows, columns=["file", "section", "text",
                                              "file_md5", "model"])
            new["vector"] = list(self.model.encode(new["text"].tolist()))
            if self._table() is None:
                self.db.create_table("parts", new)
            else:
                self._table().add(new)
        counts = {what: len(files) for what, files in todo.items()}
        return {**counts, "added": len(rows), "deleted": 0}

old = AddOnly(BEFORE)                           # Step 3's copy, before the change
report(old.ingest(COLLECTION))
held = old.files()
print("Lesson 9:", held["l09_concept_row_column_stores.md"],
      "Lesson 15:", held["l15_concept_data_at_scale.md"],
      "all:", sum(held.values()))
for q in ["How many bytes does a PostgreSQL page hold?",
          "copies of each row with new keys by a cross join"]:
    print(q)
    show(old.search(q))
after = old.plan(COLLECTION)
print("changed:", after["changed"])
print("removed:", after["removed"])
rows = old._table().to_pandas()                 # a look inside, for the lesson
hashes = {f.name: md5(f.read_text(encoding="utf-8"))
          for f in COLLECTION.glob("*.md")}
old_texts = [t for f, h, t in zip(rows["file"], rows["file_md5"], rows["text"])
             if h != hashes.get(f)]                # file gone, or another hash
current = {t for f, h, t in zip(rows["file"], rows["file_md5"], rows["text"])
           if h == hashes.get(f)}
print("old parts:", len(old_texts), "with a current part's text:",
      sum(t in current for t in old_texts))
~~~

~~~text
3 new, 1 changed, 1 removed, 22 unchanged; parts: 203 added, 0 deleted
Lesson 9: 104 Lesson 15: 61 all: 1404
How many bytes does a PostgreSQL page hold?
                            file                  section  similarity
l09_concept_row_column_stores.md                    Pages        0.75
l09_concept_row_column_stores.md                    Pages        0.75
     l27_concept_rag_concepts.md The language model alone        0.62
copies of each row with new keys by a cross join
                        file                   section  similarity
l15_concept_data_at_scale.md k copies in one statement        0.59
l15_concept_data_at_scale.md                Key points        0.59
l15_concept_data_at_scale.md k copies in one statement        0.53
changed: ['l09_concept_row_column_stores.md']
removed: ['l15_concept_data_at_scale.md']
old parts: 113 with a current part's text: 51
~~~
</details>

The add-only ingestion found the same plan as Step 3's, 3 new, 1 changed, 1 removed and 22 unchanged, and added the
same 203 parts, but deleted none. The store holds 1,404 parts, 1,201 plus 203: 104 for Lesson 9's page, its 52 old
parts and its 52 new ones, and 61 for Lesson 15's, a page no longer in the folder. Step 2's question gets Lesson 9's
"Pages" twice, its old copy and its new one, so two of its three nearest parts are one section; the question of Lesson
15's page gets three parts of that removed page. A search returns old parts with no error. The plan after still finds
Lesson 9's page changed, since two hashes are stored for it, and Lesson 15's removed: the backend's ingestion would
repair this store. The old parts are 113, Lesson 9's 52 old ones and Lesson 15's 61; 51 of them, Lesson 9's old parts
outside the section that the appended line changed, hold a current part's text.
<!-- #endregion -->

### Exercise 2: A section's hash or a file's

Step 3 embedded every part of Lesson 9's page again for one line appended to it. Would a hash for each section have
saved that?

**(a)** Write `sections(text)`, the sections of a text as the cut makes them (the `re.split` of `_parts_of`). Make
`old_hashes`, the hashes of `old_nine`'s sections, and `changed`, the sections of Lesson 9's page now (`nine`) whose
hash is not in `old_hashes`. Print each changed section's first line, as `sections` gives it, and its parts
(`backend._parts_of`, a look inside on purpose, for the lesson only); then print the parts Step 3 embedded for Lesson
9's page.

**(b)** Choose, citing (a), a file's hash or a section's for each collection: the course's pages, revised a few times a
term; a fee table of 300 parts, edited every weekday; a collection of short files of one section each.

```python
# TODO: sections, old_hashes, changed, and their parts against Step 3's
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
def sections(text):
    """The cut's sections of a text: each heading with the text under it."""
    return re.split(r"\n(?=##+ [^\n]*\n\n[^#])", text)

old_hashes = {md5(s) for s in sections(old_nine)}
changed = [s for s in sections(nine.read_text(encoding="utf-8"))
           if md5(s) not in old_hashes]
for s in changed:
    print(s.split("\n")[0], "|", len(backend._parts_of(s)), "part")
print("parts Step 3 embedded for Lesson 9:", backend.files()[nine.name])
~~~

~~~text
## Where to go deeper | 1 part
parts Step 3 embedded for Lesson 9: 52
~~~
</details>

**(a)** One section changed, the last one, "Where to go deeper" (`sections` gives its heading with its `## `, which
`_parts_of` strips), where the line was appended: 1 part. Step 3 embedded all 52 of the page's parts; a plan by section
hashes would have embedded 1. **(b)** The course's pages: a file's hash. It is simpler, and a revision, a few times a
term, costs about a page's 50 parts again, rarely. The fee table: a section's hash: each weekday's edit then costs the
parts of the sections edited, not all 300. The short files of one section: a file's hash, since a section's hash marks
the same parts changed and saves nothing.
<!-- #endregion -->

## Summary

- The final project's backend is Lesson 27's indexing pipeline and its retrieval behind one interface: `plan`,
  `ingest`, `search` and `files`. Callers give folders and questions and get Python values back; only the backend's
  methods open the store and call the embedding model.
- Each part is stored with its file, section, the file's hash and the embedding model. The plan compares them with the
  folder: new, changed, removed, unchanged. The first ingestion stored 1,201 parts, and a second one with no change
  wrote nothing.
- After the texts changed, the ingestion deleted the 113 parts of the changed and removed files and added the 203 parts
  of the new and changed ones: 1,291 parts, none twice and no old part left. An ingestion that only adds left 113 old
  parts, and searches returned them with no error.
- An ingestion writes at most twice, a delete then an add, each a version of the table, and no transaction holds the two: a
  run stopped between them leaves a file with no part, which the next plan finds new and the next ingestion repairs.
- The store is a folder: another program and a new backend opened it with nothing embedded again, and it lasts as long
  as the runtime. A table opened before an ingestion kept answering from its old version.
- After the new pages, hit@k stayed at Lesson 26's values while 2 of the 20 gold questions got other nearest parts:
  compare each question's nearest parts after each ingestion, not hit@k alone.
- Lesson 29 connects a language model to `search`, and tunes k and a similarity threshold.
