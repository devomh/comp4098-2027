---
title: "Lab: Tuning RAG: k, a Similarity Threshold and the Prompt, Measured on a Gold Set"
unit: "V"
lesson: 29
type: lab
runtime: colab
tags: [RAG, tuning, similarity threshold, prompt, gold set, LanceDB, final project]
difficulty: intermediate
duration: "80 mins"
---

# Lab: Tuning RAG: k, a Similarity Threshold and the Prompt, Measured on a Gold Set

**Goal:** connect the answering pipeline of [Lesson 27](l27_concept_rag_concepts.qmd) to the backend of
[Lesson 28](l28_concept_rag_backend.qmd), so that each reply comes from the backend's `search`, with each part's file and
section in the prompt and under the reply, and a fixed reply when no part is near enough; then measure the system's
three settings on one gold set, one at a time: k, a similarity threshold and the prompt. This lab goes with the concept
page [Tuning RAG: k, a Similarity Threshold and the Prompt, Measured on a Gold Set](l29_concept_rag_tuning.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. The Setup installs LanceDB and ingests the course's pages with Lesson 28's backend; Step 1 connects the language model to the backend, Step 2 measures k, Step 3 a threshold and Step 4 the prompt; the two exercises of *Your Turn* follow one question from k = 1 to k = 5, then run the same cells on another collection. In class: the Setup and Steps 1 to 4; afterwards: the two exercises of *Your Turn*. Each Step runs a given cell: predict its part (a) first, in a text cell, then run it, then write your part in a new cell.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u05_ai/l29_lab_rag_tuning.ipynb)

<!-- #region -->
**Start here:** run the install cell and the Setup first, at the start of class: the ingestion takes about three
minutes; read "Why this matters" and [section 1 of the concept page](l29_concept_rag_tuning.qmd#c1-connect) meanwhile.
Step 1 takes about two and a half minutes (the language model's download and ten replies), Step 2 about a minute,
Step 3 about half a minute and Step 4 about two minutes; Exercise 1 of *Your Turn* takes under a minute and
Exercise 2 about half a minute.

A reply costs seconds, so `generate` keeps each reply in `REPLIES` under its prompt and sends a prompt only once. Run
Steps 1 and 2 in order, once each: Step 1 empties `REPLIES`, so running it again sends its ten prompts again; Step 2
compares its replies' time with Step 1's, and run a second time it finds its replies kept, so its time then says
nothing against Step 1's. For your project, Exercise 2 runs the same cells on another folder: next, on yours.
<!-- #endregion -->

## Setup

The install cell installs LanceDB, the vector store of Lesson 28, at the version used there. It is alone in its cell,
so running the second cell again installs nothing.

The second cell imports what the lab uses and defines two helpers:

- `copy_texts(name, folder=COLLECTION)` copies the texts of the course's `data/<name>` into a folder: into
  `COLLECTION`, `/tmp/collection`, unless another folder is given, as Exercise 2 does. It reads the files from the
  course's folder when the lab runs in it, and downloads them from the course's site on Colab;
- `md5(text)`, Lesson 25's hash, which the backend stores for each file.

It also turns off the notes that LanceDB's engine, `transformers` and the model's download would print by themselves
(a long text, the download's progress, a missing access token): they say nothing about the results, and the outputs
then show only what the cells print.

```python
%pip install -q lancedb==0.42.1
```

```python
import hashlib
import math
import os
import re
import shutil
import textwrap
import time
import warnings
from pathlib import Path

os.environ["LANCEDB_LOG"] = "error"             # no notes from LanceDB's engine
import lancedb
import pandas as pd
import requests
import torch
import transformers
from huggingface_hub.utils import disable_progress_bars
from huggingface_hub.utils import logging as hub_logging
from sentence_transformers import SentenceTransformer
from transformers import AutoModelForCausalLM, AutoTokenizer

transformers.logging.set_verbosity_error()      # no notes about long texts
transformers.logging.disable_progress_bar()
hub_logging.set_verbosity_error()               # no notes about the download
disable_progress_bars()
warnings.filterwarnings("ignore", category=UserWarning,
                        module="huggingface_hub.utils._auth")   # no token needed

URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u05_ai/data"              # on Colab: the course's site
MODEL = "sentence-transformers/all-MiniLM-L6-v2"
REVISION = "1110a243fdf4706b3f48f1d95db1a4f5529b4d41"   # Lesson 25's version
COLLECTION = Path("/tmp/collection")            # the texts: a folder of .md files
STORE = "/tmp/chat_store"                       # the backend's store: a folder

def copy_texts(name, folder=COLLECTION):
    """Copy the texts of the course's data/<name> into the folder: from the
    course's folder when the lab runs in it, else from the course's site."""
    here = Path("data") / name
    if here.exists():
        files = pd.read_csv(here / "index.csv")["file"]
        for file in files:
            shutil.copy(here / file, folder / file)
    else:
        files = pd.read_csv(f"{URL}/{name}/index.csv")["file"]
        for file in files:
            reply = requests.get(f"{URL}/{name}/{file}", timeout=60)
            reply.raise_for_status()
            (folder / file).write_bytes(reply.content)
    return len(files)

def md5(text):
    """The text's MD5 hash, as DuckDB's md5(text) gives it (Lesson 25)."""
    return hashlib.md5(text.encode("utf-8")).hexdigest()
```

The third cell is Lesson 28's `Backend`, word for word, with its `report`: the one place that opens the store and
calls the embedding model. It then copies Lessons 1-27's pages into `COLLECTION` (the folder `data/pages` holds
Lessons 1-24's, `data/pages_update` Lessons 25-27's), empties `STORE`, `/tmp/chat_store`, so that your counts are the
ones shown, and ingests the pages: about three minutes.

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

shutil.rmtree(COLLECTION, ignore_errors=True)   # a fresh start, so that your
shutil.rmtree(STORE, ignore_errors=True)        # counts are the ones shown
COLLECTION.mkdir()
copied = copy_texts("pages") + copy_texts("pages_update")   # Lessons 1-27
print(copied, "files copied into", COLLECTION)
backend = Backend(STORE)
report(backend.ingest(COLLECTION))              # about three minutes
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
27 files copied into /tmp/collection
27 new, 0 changed, 0 removed, 0 unchanged; parts: 1,352 added, 0 deleted
~~~
</details>

The collection is Lessons 1-27's 27 pages, cut into 1,352 parts: every Step searches these parts, and only through
the backend's `search`. Lesson 27's page is among them, with its own section on the language model alone.
<!-- #endregion -->

## Step 1: The language model on the backend

The next cell loads Lesson 27's language model, at a fixed version, and defines the answering program on the backend:

- `RULE` is Lesson 27's instruction, the lines between the parts and the question asked again at the end of the
  prompt; `NOTHING` is the fixed reply, given when no part is near enough to answer;
- `generate(messages)` is Lesson 27's greedy reply, at most 48 word pieces long. It keeps each reply in `REPLIES`
  under its prompt, so a prompt asked again is not sent; `ids_of` gives a prompt's word pieces;
- `prompt(question, found)` puts each part under its file and section, as in Lesson 27;
- `ask(question, k=3, threshold=0.0, rule=RULE)` takes the k nearest parts from `search` and keeps those whose
  similarity is at least the threshold. When none is left it returns `NOTHING` with no sources, and sends nothing to
  the language model; otherwise it returns the reply and each part's file and section, its sources. `show` prints a
  question, its reply and its sources;
- `FACTS` is Lesson 27's gold set of ten questions, each with the value a right reply holds; `right` is Lesson 27's
  rule for a right reply, and `score(k, threshold, rule)` returns the questions whose reply holds their value; its
  `rule`, as in `ask`, is the instruction.

k, a threshold and the prompt are the system's three settings; tuning chooses each by a measurement on one gold
set. The cell asks the page question at Lesson 27's setting, its three values together (k = 3, t = 0, `RULE`), then
scores the ten, timed for Step 2.

**(a)** Before you run it: what will the page question's reply be?

<!-- #region -->
*Your prediction for (a), in this text cell:*
<!-- #endregion -->

```python
LM = "Qwen/Qwen2.5-0.5B-Instruct"
LM_REVISION = "7ae557604adf67be50417f59c2c2f167def9a775"
tokenizer = AutoTokenizer.from_pretrained(LM, revision=LM_REVISION)
llm = AutoModelForCausalLM.from_pretrained(LM, revision=LM_REVISION,
                                           dtype=torch.float32)
RULE = ("Answer the question from the context above only, in one sentence.\n"
        "If the context does not hold the answer, reply: I don't know.")
NOTHING = "No part of the collection is near enough to answer."
REPLIES = {}                                    # each prompt's reply, kept

def ids_of(messages):
    """The messages in the model's template, as word pieces' numbers."""
    return tokenizer.apply_chat_template(messages, add_generation_prompt=True,
                                         return_dict=True)["input_ids"]

def generate(messages, new=48):
    """Lesson 27's greedy reply, kept: a prompt asked again is not sent."""
    key = (messages[0]["content"], new)
    if key not in REPLIES:
        ids = torch.tensor([ids_of(messages)])
        with torch.no_grad():
            out = llm.generate(ids, max_new_tokens=new, do_sample=False)
        REPLIES[key] = tokenizer.decode(out[0, ids.shape[1]:],
                                        skip_special_tokens=True).strip()
    return REPLIES[key]

def prompt(question, found, rule=RULE):
    """Lesson 27's prompt: each part under its file and section."""
    context = "\n\n".join(f"[{r.file}, {r.section}]\n{r.text}"
                          for r in found.itertuples())
    text = (f"Question: {question}\n\nContext:\n{context}\n\n{rule}"
            f"\n\nQuestion: {question}")
    return [{"role": "user", "content": text}]

def ask(question, k=3, threshold=0.0, rule=RULE):
    """RAG on the backend: the reply from the k nearest parts whose
    similarity is at least the threshold, and their file and section."""
    found = backend.search(question, k)
    found = found[found["similarity"] >= threshold]
    if found.empty:                             # no part near enough
        return NOTHING, []
    reply = generate(prompt(question, found, rule))
    return reply, [f"{r.file}, {r.section}" for r in found.itertuples()]

def show(question, reply, sources=()):
    """A question, its reply wrapped at 80 characters, its sources."""
    print(question)
    print(textwrap.fill(reply, 80, initial_indent="   -> ",
                        subsequent_indent="      "))
    for source in sources:
        print("     ", source)

FACTS = {  # Lesson 27's: a question, the value a right answer holds
    "How many of the shop's customers never placed an order?": "558",
    "How many bytes does a PostgreSQL page hold?": "8192",
    "How many values does a DuckDB vector hold?": "2048",
    "On which port does the lab's MongoDB server listen?": "27017",
    "How many connections does PostgreSQL allow at once by default?": "100",
    "In what year did Gilbert and Lynch prove the CAP theorem?": "2002",
    "Which section's last seat do two students try to take at once?": "74",
    "How many rows does the registrar's roster have?": "1388",
    "How many earthquakes are in the course's saved copy of the catalog?": "7088",
    "How many orders did the shop's guests place?": "1574",
}

def right(text, value):
    """Lesson 27's rule: the text holds the value, commas removed, with no
    digit or point just before it and no digit or decimal part just after."""
    pattern = rf"(?<![\d.]){re.escape(value)}(?!\d|\.\d)"
    return re.search(pattern, text.replace(",", "")) is not None

def score(k=3, threshold=0.0, rule=RULE):
    """The questions of FACTS whose reply holds their value."""
    return [q for q, v in FACTS.items()
            if right(ask(q, k, threshold, rule)[0], v)]

question = "How many bytes does a PostgreSQL page hold?"
reply, sources = ask(question)                  # Lesson 27's k = 3
show(question, reply, sources)
start = time.perf_counter()
three = score()                                 # about two minutes
seconds = time.perf_counter() - start           # Step 2 compares with it
print("right with k = 3:", len(three), "of", len(FACTS))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
How many bytes does a PostgreSQL page hold?
   -> A PostgreSQL page holds 8 bytes.
      l09_concept_row_column_stores.md, Pages
      l27_concept_rag_concepts.md, The language model alone
      l16_concept_benchmark.md, A whole table, or an index
right with k = 3: 5 of 10
~~~
</details>

That answers (a): the reply says 8 bytes, and a PostgreSQL page holds 8,192, so the reply is wrong. The three lines
under it are its sources, nearest first: Lesson 9's "Pages", Lesson 27's "The language model alone" and Lesson 16's
"A whole table, or an index". They are the parts the program gave the language model; which of them it used, the
program does not know. At this setting 5 of the 10 questions are right: the count every later setting is compared
with.
<!-- #endregion -->

### Your part: one part, and a threshold no part reaches

**(b)** Ask the page question with k = 1 and show its reply with its sources.

**(c)** Ask it with a threshold of 0.8, show it, and score the ten with that threshold. How long did `score` take, and
why? Print the highest of the ten questions' nearest similarities (`backend.search(q, 1)`) to check your reason.

```python
# reply, sources = ask(question, k=____)
# show(question, reply, sources)
# reply, sources = ask(question, threshold=____)
# show(question, reply, sources)
# print("right with t = 0.80:", len(score(threshold=0.8)), "of", len(FACTS))
# highest = max(backend.search(q, 1)["similarity"][0] for q in ____)
# print(f"highest nearest similarity of the ten: {highest:.2f}")
```

<!-- #region -->
*Your answers, in this text cell:*

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
reply, sources = ask(question, k=1)
show(question, reply, sources)
reply, sources = ask(question, threshold=0.8)
show(question, reply, sources)
print("right with t = 0.80:", len(score(threshold=0.8)), "of", len(FACTS))
highest = max(backend.search(q, 1)["similarity"][0] for q in FACTS)
print(f"highest nearest similarity of the ten: {highest:.2f}")
~~~

~~~text
How many bytes does a PostgreSQL page hold?
   -> A PostgreSQL page holds 8,192 bytes.
      l09_concept_row_column_stores.md, Pages
How many bytes does a PostgreSQL page hold?
   -> No part of the collection is near enough to answer.
right with t = 0.80: 0 of 10
highest nearest similarity of the ten: 0.75
~~~
</details>

**(b)** With k = 1 the prompt holds Lesson 9's "Pages" alone, and the reply is right: 8,192 bytes, with one source.
**(c)** The fixed reply, with no source, and 0 of 10 right; `score` returned at once. No question's nearest part
reaches 0.80 (the highest is 0.75), so `ask` gave each question the fixed reply and sent nothing to the language
model.
<!-- #endregion -->

## Step 2: How many parts

k is the first setting. For k = 1, 2, 3, 5 and 10 the next cell measures what needs no language model: hit@k on
Lesson 26's gold set (`GOLD`, twenty questions, each with the lesson that answers it), the questions of `FACTS` whose
k parts hold their value (Lesson 27's `holds`), and the prompt's mean word pieces. Then it scores the ten with k = 1
and compares the replies' time with Step 1's, at k = 3.

**(a)** Before you run it: will the right replies rise with k?

<!-- #region -->
*Your prediction for (a), in this text cell:*
<!-- #endregion -->

```python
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

def hit_at(k):
    """Lesson 26's hit@k: the share of the gold questions whose lesson is
    the lesson of one of their k nearest parts."""
    return sum(lesson in [lesson_of(f) for f in backend.search(q, k)["file"]]
               for q, lesson in GOLD.items()) / len(GOLD)

def holds(found, value):
    """Lesson 27's: whether one of the parts found holds the value."""
    return any(right(text, value) for text in found["text"])

print(" k  hit@k  holds  word pieces")
for k in (1, 2, 3, 5, 10):
    holding = sum(holds(backend.search(q, k), v) for q, v in FACTS.items())
    size = sum(len(ids_of(prompt(q, backend.search(q, k)))) for q in FACTS)
    print(f"{k:2}  {hit_at(k):5.2f}  {holding:5}  {size // len(FACTS):11}")
start = time.perf_counter()
one = score(k=1)                                # about a minute
print("right with k = 1:", len(one), "of", len(FACTS))
print("k = 1's replies took less time than k = 3's:",
      time.perf_counter() - start < seconds)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
 k  hit@k  holds  word pieces
 1   0.80      6          260
 2   0.85      8          491
 3   0.90      8          693
 5   0.90      8         1122
10   0.95     10         2207
right with k = 1: 5 of 10
k = 1's replies took less time than k = 3's: True
~~~
</details>

That answers (a): no. hit@k rises from 0.80 to 0.95 and the questions whose parts hold the value from 6 to 10 of 10,
and neither column falls as k grows: the backend's search is exact, so the k nearest parts are among the k + 1 nearest.
The right replies do not follow them: 5 of 10 with k = 1, as many as with k = 3. Each part added costs the prompt more
than two hundred word pieces, from 260 with k = 1 to 2,207 with k = 10, and the ten replies with k = 1 took less time
than Step 1's ten with k = 3.
<!-- #endregion -->

### Your part: k = 4, and the replies that changed

**(b)** Measure k = 4 the way the cell measured the others: hit@4, the questions whose four parts hold their value,
and the prompt's mean word pieces.

**(c)** Put in `gained` the questions right with k = 3 only, and in `lost` those right with k = 1 only. For each, print
whether its parts hold the value with k = 1 and with k = 3, and name the failure where its reply is wrong.

```python
# holding = sum(holds(backend.search(q, ____), v) for q, v in FACTS.items())
# size = sum(len(ids_of(prompt(q, backend.search(q, 4)))) for q in FACTS)
# print(f"hit@4 = {hit_at(4):.2f}, holds: {holding} of 10, "
#       f"word pieces: {____}")
# gained = sorted(set(three) - set(one))        # right with k = 3 only
# lost = sorted(____)                           # right with k = 1 only
# for question in lost + gained:
#     value = FACTS[question]
#     print(question)
#     print("   holds with k = 1:", holds(backend.search(question, 1), value),
#           " with k = 3:", ____)
```

<!-- #region -->
*Your answers, in this text cell:*

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
holding = sum(holds(backend.search(q, 4), v) for q, v in FACTS.items())
size = sum(len(ids_of(prompt(q, backend.search(q, 4)))) for q in FACTS)
print(f"hit@4 = {hit_at(4):.2f}, holds: {holding} of 10, "
      f"word pieces: {size // len(FACTS)}")
gained = sorted(set(three) - set(one))          # right with k = 3 only
lost = sorted(set(one) - set(three))            # right with k = 1 only
for question in lost + gained:
    value = FACTS[question]
    print(question)
    print("   holds with k = 1:", holds(backend.search(question, 1), value),
          " with k = 3:", holds(backend.search(question, 3), value))
~~~

~~~text
hit@4 = 0.90, holds: 8 of 10, word pieces: 902
How many bytes does a PostgreSQL page hold?
   holds with k = 1: True  with k = 3: True
How many earthquakes are in the course's saved copy of the catalog?
   holds with k = 1: False  with k = 3: True
~~~
</details>

**(b)** hit@4 = 0.90 and 8 of 10, as with k = 3 and k = 5, for 902 word pieces, 209 more than with k = 3: the fourth
part gives no question a hit or its value that three parts did not. **(c)** `lost` holds the page question: its parts
hold 8,192 with k = 1 and with k = 3, yet its reply with k = 3 is wrong, a generation failure. `gained` holds the
earthquakes question: its one part with k = 1 does not hold 7,088 and its three parts with k = 3 do, so its wrong reply
with k = 1 was a retrieval failure, which k = 3 fixed. One question lost and one gained leave the count at 5: only the
replies that changed show it. Exercise 1 of this lab looks for what turns the page question's reply wrong.
<!-- #endregion -->

## Step 3: A similarity threshold

A threshold t is the second setting: of the k nearest parts, `ask` gives the language model those whose similarity is
at least t, and when even the nearest is below t the question is refused: the fixed reply, and nothing sent. To choose
t, the next cell takes each question's nearest similarity, `near`, for the 30 answerable questions (the ten of `FACTS`
and the twenty of `GOLD`) and for `NONE`, ten unanswerable questions, written so that no page answers them. For five t
it counts the answerable questions kept and the unanswerable ones refused. Then it asks the last two of `NONE` at t = 0
and at t = 0.50, and scores the ten with k = 3 and t = 0.50 against Step 1's, at t = 0.

**(a)** Before you run it: of the five t the cell prints, which is the smallest that refuses all ten unanswerable
questions?

<!-- #region -->
*Your prediction for (a), in this text cell:*
<!-- #endregion -->

```python
NONE = [  # ten questions no page answers
    "Which room does the course meet in?",
    "Who grades the course's final project?",
    "What is the instructor's email address?",
    "When is the first partial exam?",
    "How do I bake sourdough bread?",
    "Who won the 2024 World Series?",
    "How many students passed the course last year?",
    "What is the weather in Humacao today?",
    "How many credits is the course worth?",
    "What textbook does the course use?",
]
answerable = list(FACTS) + list(GOLD)           # 30 questions the pages answer
near = {q: backend.search(q, 1)["similarity"][0] for q in answerable + NONE}
for t in (0.3, 0.4, 0.45, 0.5, 0.55):
    kept = sum(near[q] >= t for q in answerable)
    refused = sum(near[q] < t for q in NONE)
    print(f"t = {t:.2f}: {kept} of {len(answerable)} answerable kept, "
          f"{refused} of {len(NONE)} unanswerable refused")
for question in NONE[-2:]:
    for t in (0.0, 0.5):
        reply, sources = ask(question, threshold=t)
        show(question, reply, sources)
held = score(threshold=0.5)
print("right with k = 3 and t = 0.50:", len(held), "of", len(FACTS))
print("right at t = 0 only:", sorted(set(three) - set(held)))
print("right at t = 0.50 only:", sorted(set(held) - set(three)))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
t = 0.30: 30 of 30 answerable kept, 2 of 10 unanswerable refused
t = 0.40: 29 of 30 answerable kept, 4 of 10 unanswerable refused
t = 0.45: 28 of 30 answerable kept, 7 of 10 unanswerable refused
t = 0.50: 25 of 30 answerable kept, 10 of 10 unanswerable refused
t = 0.55: 20 of 30 answerable kept, 10 of 10 unanswerable refused
How many credits is the course worth?
   -> The course is worth 1 credit.
      l04_concept_logical_design.md, One-to-many: the key goes to the many side
      l05_concept_normalization.md, A split that adds rows
      l03_concept_er_modeling.md, 1. Things, facts and links
How many credits is the course worth?
   -> No part of the collection is near enough to answer.
What textbook does the course use?
   -> The course uses the textbook "Learning Concepts: Data Lifecycle" by
      [Author Name].
      l01_concept_data_lifecycle.md, Learning objectives
      l03_concept_er_modeling.md, 1. Things, facts and links
      l27_concept_rag_concepts.md, Learning objectives
What textbook does the course use?
   -> No part of the collection is near enough to answer.
right with k = 3 and t = 0.50: 5 of 10
right at t = 0 only: []
right at t = 0.50 only: []
~~~
</details>

That answers (a): 0.50, the first row with 10 of 10 unanswerable questions refused; it keeps 25 of the 30 answerable
ones. Down the table, each higher t keeps as many answerable questions or fewer and refuses as many unanswerable ones
or more. At t = 0 the two questions about the course get replies made up from parts that do not answer them,
each with three sources that look like evidence: a course worth 1 credit, a textbook by "[Author Name]". At 0.50 both
get the fixed reply. The ten questions stay at 5 of 10 right, with no right reply lost and none gained.
<!-- #endregion -->

### Your part: what 0.50 refuses, and what 0.45 keeps

**(b)** Which answerable questions does t = 0.50 refuse? Print each with its nearest similarity, lowest first.

**(c)** Which unanswerable questions does t = 0.45 keep? Print each with its nearest similarity, lowest first, then
show the textbook question's reply with t = 0.45.

```python
# print("answerable refused at t = 0.50:")
# for q in sorted(answerable, key=near.get):
#     if near[q] < ____:
#         print(f"{near[q]:.2f}  {q}")
# print("unanswerable kept at t = 0.45:")
# for q in sorted(NONE, key=near.get):
#     if ____:
#         print(f"{near[q]:.2f}  {q}")
# reply, sources = ask(NONE[-1], threshold=____)
# show(NONE[-1], reply, sources)
```

<!-- #region -->
*Your answers, in this text cell:*

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
print("answerable refused at t = 0.50:")
for q in sorted(answerable, key=near.get):
    if near[q] < 0.5:
        print(f"{near[q]:.2f}  {q}")
print("unanswerable kept at t = 0.45:")
for q in sorted(NONE, key=near.get):
    if near[q] >= 0.45:
        print(f"{near[q]:.2f}  {q}")
reply, sources = ask(NONE[-1], threshold=0.45)
show(NONE[-1], reply, sources)
~~~

~~~text
answerable refused at t = 0.50:
0.37  a field renamed after the reader's sample shortens the answer
0.42  the INSERT is sent only at the flush
0.45  In what year did Gilbert and Lynch prove the CAP theorem?
0.46  a password with an at sign breaks the connection string
0.46  the database cannot see a row that points to the wrong person
unanswerable kept at t = 0.45:
0.46  Who grades the course's final project?
0.49  How many students passed the course last year?
0.49  What textbook does the course use?
What textbook does the course use?
   -> The course uses the textbook "Learning Concepts: Data Lifecycle" by
      [Author Name].
      l01_concept_data_lifecycle.md, Learning objectives
      l03_concept_er_modeling.md, 1. Things, facts and links
      l27_concept_rag_concepts.md, Learning objectives
~~~
</details>

**(b)** Five answerable questions are refused, from 0.37 to 0.46: four of Lesson 26's gold set and one of the ten, the
CAP question, at 0.45. Step 3 lost no right reply, so the CAP question's reply was wrong at t = 0 too.
**(c)** Three unanswerable questions are kept, from 0.46 to 0.49, all three about the course, and the textbook
question gets its made-up reply again, from the parts at 0.45 or more. Two of them, at 0.49, are nearer their nearest
part than the CAP question, at 0.45, which the pages answer: a similarity measures how near the embedding model puts a
part's text to the question, by meaning as Lesson 25 measured it, not whether the part answers it. So here no t keeps
all 30 answerable questions and refuses all ten unanswerable ones: a threshold judges nearness, not truth.
<!-- #endregion -->

## Step 4: The prompt

The prompt is the third setting, and its instruction is the part a team writes in its own words. `NEAREST` adds one
line to Lesson 27's instruction, `RULE`: the parts are in order, the nearest first, and if they disagree the reply
uses the first. The next cell scores the ten with `NEAREST` at Step 3's setting, k = 3 and t = 0.50, beside Step 3's
count with `RULE` (`held`), and shows the reply of each question whose verdict changed.

**(a)** Before you run it: will `NEAREST` make the page question right?

<!-- #region -->
*Your prediction for (a), in this text cell:*
<!-- #endregion -->

```python
NEAREST = ("Answer the question from the context above only, in one sentence.\n"
           "The parts are in order, the nearest to the question first; "
           "if they disagree, use the first.\n"
           "If the context does not hold the answer, reply: I don't know.")
other = score(threshold=0.5, rule=NEAREST)      # about two minutes
print("right with Lesson 27's instruction:", len(held), "of", len(FACTS))
print("right with NEAREST:", len(other), "of", len(FACTS))
for question in FACTS:
    if (question in held) != (question in other):
        reply, sources = ask(question, threshold=0.5, rule=NEAREST)
        show(question, reply)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
right with Lesson 27's instruction: 5 of 10
right with NEAREST: 2 of 10
How many connections does PostgreSQL allow at once by default?
   -> The parts are in order, the nearest to the question first; if they
      disagree, use the first.
Which section's last seat do two students try to take at once?
   -> Section 3.
How many earthquakes are in the course's saved copy of the catalog?
   -> I don't know.
~~~
</details>

That answers (a): no. The page question is not among the questions whose verdict changed, and it was wrong with
`RULE`, so it is wrong with `NEAREST` too. `NEAREST` gets 2 of 10 right against 5, and the three questions that
changed all went from right to wrong: one reply repeats the instruction's new line, one names a section where the
value is 74, and one is "I don't know." An instruction that reads as an improvement lowered the count on this gold
set, and reading it did not tell: the measurement did.
<!-- #endregion -->

### Your part: the questions right with one instruction, and the repeated line

**(b)** Print the questions right with one instruction only, each with the instruction.

**(c)** Of `NEAREST`'s ten replies, how many came from the language model, and how many of those repeat its new line,
that is, hold "The parts are in order"?

```python
# for question in FACTS:
#     if (question in held) != (question in other):
#         print("RULE" if question in held else "NEAREST", "only:", ____)
# replies = [ask(q, threshold=0.5, rule=NEAREST)[0] for q in FACTS]
# sent = [r for r in replies if r != ____]
# print(len(sent), "replies from the language model;",
#       sum("The parts are in order" in r for r in sent), "repeat the new line")
```

<!-- #region -->
*Your answers, in this text cell:*

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
for question in FACTS:
    if (question in held) != (question in other):
        print("RULE" if question in held else "NEAREST", "only:", question)
replies = [ask(q, threshold=0.5, rule=NEAREST)[0] for q in FACTS]
sent = [r for r in replies if r != NOTHING]
print(len(sent), "replies from the language model;",
      sum("The parts are in order" in r for r in sent), "repeat the new line")
for q, r in zip(FACTS, replies):
    if "The parts are in order" in r:
        print("  ", q)
~~~

~~~text
RULE only: How many connections does PostgreSQL allow at once by default?
RULE only: Which section's last seat do two students try to take at once?
RULE only: How many earthquakes are in the course's saved copy of the catalog?
9 replies from the language model; 2 repeat the new line
   How many of the shop's customers never placed an order?
   How many connections does PostgreSQL allow at once by default?
~~~
</details>

**(b)** Three questions are right with `RULE` only: the connections question, the last seat's and the earthquakes
question; none is right with `NEAREST` only. **(c)** 9 of the ten replies came from the language model: t = 0.50
refuses the CAP question, which gets the fixed reply. 2 of the 9 repeat the new line: the connections question's,
shown above, and the shop's customers question's, which is wrong with both instructions. Each one-line change to the instruction is
measured the same way: the count, then the replies that changed.
<!-- #endregion -->

## Your Turn

### Exercise 1: The page question at each k

Steps 1 and 2 showed the page question right with k = 1 and wrong with k = 3. Follow it from k = 1 to k = 5.

**(a)** With `page = "How many bytes does a PostgreSQL page hold?"`, print its reply with k = 1, 2, 3, 4 and 5, each
with whether it is right. The replies with k = 1 and k = 3 are kept in `REPLIES`, so three prompts are new: under a
minute.

**(b)** With `found = backend.search(page, 5)`, print each part's file, section and similarity, whether it holds
8,192 (`right`) and whether it holds "8 bytes". Does one part explain the wrong reply? Which failure is it?

**(c)** What is the lowest threshold, in hundredths, that drops Lesson 27's part from the page question's parts? How
many answerable questions does it keep (`near`), and what is the page question's reply there?

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution</summary>

~~~python
page = "How many bytes does a PostgreSQL page hold?"
for k in range(1, 6):
    reply = ask(page, k)[0]
    print(k, right(reply, FACTS[page]), reply)
found = backend.search(page, 5)
for file, section, text, similarity in zip(found["file"], found["section"],
                                           found["text"], found["similarity"]):
    eight = re.search(r"\b8 bytes", text) is not None
    print(f"{file}, {section}")
    print(f"   similarity {similarity:.2f}, 8192: {right(text, '8192')}, "
          f"8 bytes: {eight}")
t = 0.63                                        # Lesson 27's part is at 0.62
print("t =", t, "keeps", sum(near[q] >= t for q in answerable), "of",
      len(answerable), "answerable questions")
reply, sources = ask(page, threshold=t)
show(page, reply, sources)
~~~

~~~text
1 True A PostgreSQL page holds 8,192 bytes.
2 True A PostgreSQL page holds 8,192 bytes.
3 False A PostgreSQL page holds 8 bytes.
4 True A PostgreSQL page holds 8,192 bytes.
5 False I don't know.
l09_concept_row_column_stores.md, Pages
   similarity 0.75, 8192: True, 8 bytes: False
l27_concept_rag_concepts.md, The language model alone
   similarity 0.62, 8192: True, 8 bytes: True
l16_concept_benchmark.md, A whole table, or an index
   similarity 0.60, 8192: False, 8 bytes: False
l09_concept_row_column_stores.md, Summary
   similarity 0.57, 8192: True, 8 bytes: False
l27_concept_rag_concepts.md, How many parts fit
   similarity 0.57, 8192: False, 8 bytes: False
t = 0.63 keeps 8 of 30 answerable questions
How many bytes does a PostgreSQL page hold?
   -> A PostgreSQL page holds 8,192 bytes.
      l09_concept_row_column_stores.md, Pages
~~~
</details>

**(a)** The reply is right with k = 1, 2 and 4, and wrong with k = 3 ("8 bytes") and k = 5 ("I don't know."). **(b)**
Three of the five parts hold 8,192: Lesson 9's two and Lesson 27's. Only Lesson 27's, second at 0.62, also holds
"8 bytes": its page quotes the wrong reply. Yet it does not explain the wrong reply by itself: it is in the prompt with
k = 2 and with k = 4, and both replies are right. Neither does Lesson 16's part, third, which holds neither value: it is
in the prompt with k = 4 too. Every prompt from k = 1 to 5 holds Lesson 9's "Pages", with 8,192, so each wrong reply
is a generation failure. **(c)** 0.63 drops Lesson 27's part, and the page question is right again, from Lesson 9's
"Pages" alone, but it keeps only 8 of the 30 answerable questions. k = 1 also makes the page question right (Step 1's
(b)) and refuses no question.
<!-- #endregion -->

### Exercise 2: Another collection

Your project has a collection of its own: run the same cells on another folder. Lessons 25-27's pages
stand for your collection here.

- Copy them into `OTHER`, `Path("/tmp/other")`, with `copy_texts("pages_update", OTHER)`; set
  `backend = Backend(OTHER_STORE)`, with `OTHER_STORE = "/tmp/other_store"`, and ingest `OTHER` (about half a minute).
- Copy `MINE`, five questions each with the file that answers it, and `NOT_MINE`, three questions this collection
  does not answer:

~~~python
MINE = {  # a question, the file that answers it
    "the most word pieces the embedding model reads":
        "l25_concept_text_embeddings.md",
    "how many parts the 24 pages were cut into":
        "l26_concept_vector_search.md",
    "the language model's context window":
        "l27_concept_rag_concepts.md",
    "keyword search misses a word written another way":
        "l25_concept_text_embeddings.md",
    "an approximate index can miss some exact parts":
        "l26_concept_vector_search.md",
}
NOT_MINE = ["the fact table in the middle of a star schema",
            "the pool runs dry when a connection is not given back",
            "Which room does the course meet in?"]
~~~

- Write `hit_files(k)`, hit@k by file, and print it for k = 1 and k = 3; then print each question's nearest
  similarity.

**(a)** Which thresholds suit this collection, and does the lab's 0.50 serve?

**(b)** Ask "How many parts were the 24 pages cut into?" and the room question with t = 0.50, and show each reply
with its sources. Then set `backend = Backend(STORE)`, so that `ask` searches the course's pages again.

**(c)** What would you change in these cells for your own collection?

**Hint:** `hit_files` is `hit_at` with each question's file in place of its lesson.

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution</summary>

~~~python
OTHER = Path("/tmp/other")                      # Lessons 25-27's pages
OTHER_STORE = "/tmp/other_store"
shutil.rmtree(OTHER, ignore_errors=True)
shutil.rmtree(OTHER_STORE, ignore_errors=True)
OTHER.mkdir()
print(copy_texts("pages_update", OTHER), "files copied into", OTHER)
backend = Backend(OTHER_STORE)
report(backend.ingest(OTHER))

def hit_files(k):
    """hit@k by file: the share of MINE's questions whose file is the file
    of one of their k nearest parts."""
    return sum(file in list(backend.search(q, k)["file"])
               for q, file in MINE.items()) / len(MINE)

print(f"hit@1 by file: {hit_files(1):.2f}, hit@3 by file: {hit_files(3):.2f}")
for q in list(MINE) + NOT_MINE:
    print(f"{backend.search(q, 1)['similarity'][0]:.2f}  {q}")
for question in ["How many parts were the 24 pages cut into?", NOT_MINE[-1]]:
    reply, sources = ask(question, threshold=0.5)
    show(question, reply, sources)
backend = Backend(STORE)                        # the course's pages again
~~~

~~~text
3 files copied into /tmp/other
3 new, 0 changed, 0 removed, 0 unchanged; parts: 151 added, 0 deleted
hit@1 by file: 1.00, hit@3 by file: 1.00
0.69  the most word pieces the embedding model reads
0.56  how many parts the 24 pages were cut into
0.54  the language model's context window
0.60  keyword search misses a word written another way
0.57  an approximate index can miss some exact parts
0.34  the fact table in the middle of a star schema
0.33  the pool runs dry when a connection is not given back
0.38  Which room does the course meet in?
How many parts were the 24 pages cut into?
   -> The 24 pages were cut into 1,201 parts.
      l26_concept_vector_search.md, Parts the model reads whole
      l26_concept_vector_search.md, Parts the model reads whole
      l26_concept_vector_search.md, Why this matters
Which room does the course meet in?
   -> No part of the collection is near enough to answer.
~~~
</details>

**(a)** The 3 pages give 151 parts, and hit@1 and hit@3 by file are 1.00: each of the five questions finds a part of
its file first. Their nearest similarities run from 0.54 to 0.69, and the three others' from 0.33 to 0.38. Any t
above 0.38 and not above 0.54 keeps the five and refuses the three, so the lab's 0.50 serves here. **(b)** The parts
question gets a reply with three sources, all from Lesson 26's page, the file `MINE` gives for it. The first two
source lines are the same because they are two parts of one section: "Parts the model reads whole" is too long for one
part, so Lesson 26's cut made several parts of it, two of them among the three nearest, and `ask` lists each part
given. A project may show each file and section
once. The room question gets the fixed reply. **(c)** `COLLECTION` and `STORE` point to your folder and your store; `GOLD` gives each question
its file, as `hit_files` reads it; `FACTS` holds your questions with their values, and `NONE` questions your
collection cannot answer. Then every measurement runs again: k, the threshold and the prompt.
<!-- #endregion -->

## Summary

- Lesson 27's answering pipeline runs on Lesson 28's backend: `ask` takes its parts from `search`, puts each under its
  file and section, shows them as the reply's sources, and gives the fixed reply, with nothing sent to the language
  model, when no part reaches the threshold.
- k: hit@k and the questions whose parts hold the value never fell as k grew; the right replies stayed at 5 of 10 with
  k = 1 and k = 3, with one question lost and one gained, and k = 3's prompts were more than twice as long.
- The threshold: 0.50 refused all ten unanswerable questions, kept 25 of the 30 answerable ones and lost no right
  reply; the two kinds of questions overlap in similarity, so no threshold here separates them all.
- The prompt: `NEAREST`, one line longer than `RULE`, lowered the right replies from 5 to 2 of 10.
- The lab's setting is k = 3, t = 0.50 and Lesson 27's instruction: 5 of 10 right and 10 of 10 unanswerable questions
  refused. k = 1 ties it with fewer word pieces; k = 3 gives the reader three sources to check.
- For your project, the same cells run on your folder, with your own gold sets; the project's brief says what the
  system must show. The [exercise page](l29_exercises_rag_tuning.qmd) works each setting by hand, and Lesson 30 is
  the presentations.
