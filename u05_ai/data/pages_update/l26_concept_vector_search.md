# Lesson 26: Vector Similarity Search: Distances, Parts of a Text and a Vector Store

## Learning objectives

By the end of this lesson you will be able to:

- **Compute** and compare distances: (a) the distance and the cosine similarity of two vectors, by hand, in NumPy and in DuckDB, and the k nearest by each; (b) turn one into the other for vectors of length 1, LanceDB's `_distance` included, and find vectors of other lengths that the two order otherwise. *(Apply)*
- **Build** and search a collection of parts: (a) cut texts into parts the model reads whole, each with its lesson and section, and embed them; (b) store them in a LanceDB table and search it with a distance type, a k and a filter on the lesson or section. *(Apply)*
- **Examine** what a search returns: (a) hit@k of page vectors against parts on a set of questions with known answers, and the cause of each miss; (b) a filter after the k nearest against one applied first, and an approximate index against exact search, by recall. *(Analyze)*
- **Judge**, for a use, what to embed (pages, or parts and their size), k, a filter, exact search or an index, and where to keep the vectors, from measured hit@k and recall. *(Evaluate)*

> **Where this sits:** the second lesson of Module 5. Lesson 25 put one vector on each of the course's 24 pages and searched them by meaning. This lesson measures how near two vectors are, cuts the pages into parts the model reads whole, and keeps them in a vector store. Lesson 27 hands the parts found to a language model.

> **Practice:** Lab --- Vector similarity search · · Exercises with solutions

> **In class and afterwards.** Run the lab's install cell and its Setup at the class's opening (about 20 seconds): they install LanceDB and load Lesson 25's model, all-MiniLM-L6-v2, the course's 24 pages and their vectors. The class goes through Why this matters and sections 1 to 4, with the lab's Steps 1 to 5. Before each Step, a line asks you to run it and to predict its (a) first; this page quotes whole the cells it needs. Step 2 embeds the parts for about two and a half minutes: read "What each part keeps" while it runs. For afterwards: **Three more things**, the common errors and the frequent question; the lab's two exercises; and the exercise page.

Lesson 25 found the pages nearest a question with one vector a page; this lesson asks what that vector saw of its page, and what a search needs when the answer lies further in.

## Why this matters

Lesson 25 put one vector on each of the course's 24 pages. Asked 20 questions whose answers lie in the pages, it put the right lesson first for 12. Cut into 1,201 parts that the model reads whole, the same pages and the same model put it first for 16.

The difference is what each vector stands for. The model reads at most 254 word pieces of a text, so each of Lesson 25's page vectors stood for its page's start: the title and the first lines. A question whose answer lies in section 3 of a page had nothing to match. A part is short enough to be read whole, so the parts together stand for all of every page. Module 5's "chat with your data" needs that: Lesson 27 hands the parts found to a language model, which can only use what the search found.

Four questions follow, one a section:

1.  How far apart are two vectors? Lesson 25 had the cosine; section 1 adds the distance, and says when the two agree.
2.  What should be embedded? Section 2 cuts each page into parts the model reads whole.
3.  Where are the vectors kept? Section 3 keeps the parts in a vector store, and filters them.
4.  How do we tell a better search? Section 4 counts, on 20 questions with known answers, how often each search puts the answer first.

## 1. Distance or similarity

**How far apart, not only which way.** Lesson 25 compared two vectors by the cosine of the angle between them: it looks at their directions only. Another measure looks at where they end. The **Euclidean distance** of two vectors is the length of their difference: subtract them number by number, and take the length of what is left. For vectors $\mathbf{a}$ and $\mathbf{b}$ of $d$ numbers,

$$
\|\mathbf{a} - \mathbf{b}\| = \sqrt{\sum_{i=1}^{d} (a_i - b_i)^2}.
$$

The distance is 0 only for equal vectors, and smaller for nearer ones. Since it measures where the vectors end, it depends on their lengths as well as their directions.

Take Lesson 25's toy again: a = (4, 3), b = (3, 4), c = (-3, 4), d = (8, 6), e = (-4, -3); b is a turned a little, c a quarter turn, d is a doubled and e is a reversed. From a to b, the difference is a - b = (4 - 3, 3 - 4) = (1, -1), and

$$
\begin{aligned}
\|\mathbf{a} - \mathbf{b}\| &= \sqrt{1^2 + (-1)^2} = \sqrt{2} \approx 1.41 \\
\|\mathbf{a} - \mathbf{c}\| &= \sqrt{7^2 + (-1)^2} = \sqrt{50} \approx 7.07 \\
\|\mathbf{a} - \mathbf{d}\| &= \sqrt{(-4)^2 + (-3)^2} = \sqrt{25} = 5 \\
\|\mathbf{a} - \mathbf{e}\| &= \sqrt{8^2 + 6^2} = \sqrt{100} = 10
\end{aligned}
$$

Beside each, the cosine with a, from Lesson 25:

| From a to  | Distance | Cosine |
|------------|----------|--------|
| b (3, 4)   | 1.41     | 0.96   |
| c (-3, 4)  | 7.07     | 0      |
| d (8, 6)   | 5        | 1      |
| e (-4, -3) | 10       | -1     |

Nearest first, the distance orders them b, d, c, e: smaller is nearer. The cosine orders them d, b, c, e: larger is more similar. The two swap b and d. d is a doubled, so it points exactly the same way (cosine 1), yet it ends 5 away from a, while b, turned a little, ends only 1.41 away.

*Figure: The same toy: b is nearer a than d is, though d points the same way.*

The dashed segments are distances. The one from a's head to b's is short, 1.41, though the arrows are not parallel. The one to d runs along a's own line (drawn a little beside it, so that both show): its length is 5, the length a has to grow. The cosine sees only the angle between the arrows, and the angle from a to d is 0.

**A search by either.** A **similarity search** returns the stored vectors nearest the question's vector, by a distance or a similarity chosen beforehand: the **k nearest** (some tools say the "top k"). An exact search, like Lesson 25's, compares the question with every stored vector, and its answer is a ranking of k rows, fewer when fewer than k are stored. The toy shows that the choice matters: asked for the one vector nearest a, the distance answers b and the cosine d.

### Vectors of length 1: one order

The two measures disagree on the toy because its vectors have different lengths. When every vector has length 1, the squared distance is a function of the cosine alone. Expand the square as an inner product, and use $\|\mathbf{a}\| = \|\mathbf{b}\| = 1$, so that $\mathbf{a} \cdot \mathbf{b} = \cos(\mathbf{a}, \mathbf{b})$:

$$
\begin{aligned}
\|\mathbf{a} - \mathbf{b}\|^2 &= (\mathbf{a} - \mathbf{b}) \cdot (\mathbf{a} - \mathbf{b}) \\
&= \|\mathbf{a}\|^2 - 2\,\mathbf{a} \cdot \mathbf{b} + \|\mathbf{b}\|^2 \\
&= 2 - 2\cos(\mathbf{a}, \mathbf{b})
\end{aligned}
$$

The larger the cosine, the smaller the squared distance, and so the smaller the distance: for vectors of length 1, the nearer by distance is the more similar by cosine, and the two give one order.

On the toy, divide each vector by its length: a, b, c and e have length 5, and d has length 10, so d becomes the same vector as a. The cosines do not change, and each distance from a is now the square root of $2 - 2\cos$; for b, c, d and e in turn,

$$
\begin{aligned}
\sqrt{2 - 2 \cdot 0.96} &= \sqrt{0.08} \approx 0.28 \\
\sqrt{2 - 2 \cdot 0} &= \sqrt{2} \approx 1.41 \\
\sqrt{2 - 2 \cdot 1} &= \sqrt{0} = 0 \\
\sqrt{2 - 2 \cdot (-1)} &= \sqrt{4} = 2
\end{aligned}
$$

Nearest first, d, b, c, e: the cosine's order. The model's vectors all have length 1 (Lesson 25), so on the course's pages the two measures must agree.

Run Step 1 of the lab now; predict its (a) first.

``` python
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

``` text
b 1.41 0.96
c 7.07 0.0
d 5.0 1.0
e 10.0 -1.0
by distance: [17, 8, 15]
by cosine:   [17, 8, 15]
one order for all 24: True
Lesson 17: distance squared 1.003 and 2 - 2 cos 1.003
[(17, 1.001), (8, 1.287), (15, 1.308)]
```

The first four lines are the toy's table. On the 24 page vectors, the question about a replica set finds Lessons 17, 8 and 15 first by distance and by cosine, and the whole order of the 24 pages is the same both ways. For Lesson 17, the squared distance and $2 - 2\cos$ are both 1.003, as the derivation says. DuckDB's `array_distance` computes the same distance in SQL, with `?` for the question's vector: its first row, 1.001, is the square root of 1.003 to three decimals.

## 2. Parts of a text

### Parts the model reads whole

Lesson 25's cut: the model reads at most 256 word pieces, two of them its own marks, so a page's vector stood for its first 254 word pieces, the rest unseen. A **part** of a text (most tools call it a "chunk") is short enough that the model reads it whole, and gets its own vector.

The rule here: take each section of a page, a heading and the text under it, and cut it into the fewest parts of at most 254 word pieces, of nearly equal size. A section of $p$ word pieces, the marks not counted, cut at size $s$, makes

$$
n = \left\lceil \frac{p}{s} \right\rceil \text{ parts, of at most } \left\lceil \frac{p}{n} \right\rceil \text{ word pieces each,}
$$

where $\lceil \cdot \rceil$ is "rounded up", as in Lesson 9. The lab computes both with `math.ceil`. The split needs text under a heading, so a heading with only a subheading under it starts no section of its own: it ends the section before it.

By hand, Lesson 21's section "An old answer" has 945 word pieces:

$$
\begin{aligned}
n &= \left\lceil \frac{945}{254} \right\rceil = \lceil 3.72 \rceil = 4 \\[6pt]
\left\lceil \frac{945}{4} \right\rceil &= \lceil 236.25 \rceil = 237 \\[6pt]
945 - 3 \cdot 237 &= 234
\end{aligned}
$$

Four parts: three of 237 word pieces and a last of 234. A cut at 254 alone would leave 254, 254, 254 and 183.

Run Step 2 of the lab now; predict its (a) first.

``` python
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

``` text
1,201 parts, at most 256 word pieces with the marks
characters: 837,146 of 838,596
Lesson 21, An old answer: [237, 237, 237, 234]
only white space left out: True
```

The 24 pages make 1,201 parts, and the longest has 256 word pieces with the marks, the model's limit: every part is read whole. The parts hold 837,146 of the pages' 838,596 characters, 99.8%, and the last line says that only white space was left out (between sections, and around the cuts). Lesson 25's vectors read 2.7% of the same characters. Lesson 21's section comes out as computed by hand.

Step 2 goes on to embed the 1,201 parts, about two and a half minutes: read the next section while it runs.

### What each part keeps

Beside its text and its vector, each part keeps its lesson and its section (the heading over it): its **metadata**. The lab's table `parts` has one row a part, with the columns `lesson`, `section` and `text`, and Step 2 adds its vector. The search can then show where each part it finds lies, and, in section 3, filter by it.

A part is a copy of some of its page's text. When a page changes, its parts are cut and embedded again; Lesson 25 kept a hash of each page's text to find the vectors to embed again, and the same hash, kept for each part, finds the parts that changed.

When Step 2 ends, its last lines search the parts for "the last seat". The three nearest are Lesson 17's "An election by majority" (similarity 0.45), Lesson 3's "A many with a limit" (0.40) and Lesson 17's "A server alone" (0.38). Each comes with its lesson and section, so the reader sees where to look. That is not a better answer: Lesson 8's section "The race for the last seat" is not among the three. Lesson 25's page vectors, asked for their three nearest, put Lesson 13 first, then 17 and 9, with no section to show.

## 3. A vector store

### A vector store: LanceDB

The lab could keep the parts' vectors in a NumPy array, or in a DuckDB column, as Lesson 25 did. A **vector store** keeps vectors with their text and metadata, and answers similarity searches itself. This course uses LanceDB. It runs inside the program, as DuckDB does (Lesson 10), and keeps a table in a folder on disk. ChromaDB is another vector store.

Four calls do the work. `lancedb.connect(folder)` opens the folder; `db.create_table(name, rows)` writes a table, one row a part with a `vector` column; `table.search(v).distance_type(kind).limit(k)` finds the k rows nearest the vector `v`; and `.to_pandas()` returns them as a data frame. Each row found comes with a column `_distance`, **smaller for nearer**:

- with `"cosine"`, `_distance` is 1 minus the cosine similarity;
- with `"l2"`, the default for a table with no index, it is the squared distance, which on vectors of length 1 is $2 - 2\cos$.

So a part at similarity 0.8 to the question has a `"cosine"` `_distance` of $1 - 0.8 = 0.2$, and an `"l2"` `_distance` of $2 - 2 \cdot 0.8 = 0.4$.

**A smaller \_distance is nearer**

Both distance types put the nearest part first, with the smallest `_distance`. A similarity is read the other way: to get it back from a `"cosine"` search, take 1 minus the `_distance`.

### A filter first, or after

A use may limit where to look: only the later lessons, only one section. A filter on the metadata is an SQL condition, given to `where(...)`, such as `where("lesson >= 21")`. It can run at one of two moments:

- **filter first** (`prefilter=True`, the default; "pre-filtering"): the rows that pass are found, and the k nearest are taken among them. The search returns k rows when at least k pass, and all that pass otherwise;
- **filter after** (`prefilter=False`, "post-filtering"): the k nearest are found among all the rows, and the filter keeps those of them that pass. It returns k rows only when all k pass: often fewer, maybe none.

It is the order of a query in Lesson 1: a `WHERE` runs before the `ORDER BY` and the `LIMIT`. Over a table `hits` of each part's lesson and `_distance`, the two filters are

``` sql
-- filter first
SELECT lesson FROM hits WHERE lesson >= 21 ORDER BY _distance LIMIT 5;
-- filter after
SELECT lesson FROM (SELECT * FROM hits ORDER BY _distance LIMIT 5)
WHERE lesson >= 21;
```

By hand: a search finds five parts, of Lessons 12, 3, 17, 3 and 9, nearest first. Filtered after the search by `lesson < 10`, it keeps 3, 3 and 9: three rows of five. Filtered first, it would return five rows, all of lessons under 10, provided that at least five parts pass.

Run Step 3 of the lab now; predict its (a) first.

``` python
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

``` text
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
```

Both distance types find Step 2's three parts, in the same order. The `"cosine"` `_distance` values, 0.55, 0.60 and 0.62, are 1 minus Step 2's similarities; the `"l2"` values, 1.11, 1.21 and 1.24, are twice them, to rounding. With `lesson >= 21`, the filter first returns five rows; the filter after returns two, since only two of the five parts nearest overall come from Lesson 21 or later. The three rows missing raise no error. The table reopened from its folder still holds its 1,201 rows.

## 4. Measuring a search

### Twenty questions, two searches

"The parts work better" means nothing until it is counted. A **gold set** is a list of questions written with the answer each should find, here the lesson whose page answers it. **hit@k** is the share of its questions whose answer is among the first k results: the questions answered in the first k, over all the questions,

$$
\text{hit@}k = \dfrac{\text{questions answered in the first } k}{\text{questions}}.
$$

It measures the search itself, before any language model reads the results (Lesson 27), and two designs are compared on the same gold set. The lab's gold set has 20 questions, each checked against its page; for instance "my earlier changes when one statement in a transaction is refused" (Lesson 8) and "count the customers who never ordered as zero" (Lesson 11).

By hand, on three made-up questions, with the lessons of the first three results of each search:

| Question | Answer | Pages' first three | Parts' first three |
|----------|--------|--------------------|--------------------|
| A        | 12     | 12, 11, 14         | 11, 12, 3          |
| B        | 20     | 18, 19, 20         | 20, 18, 20         |
| C        | 7      | 6, 9, 5            | 6, 9, 4            |

A part search can return one lesson more than once, as B's 20 and 20: each is another part of that page. The pages put the answer first for A only, and among the first three for A and B; the parts put it first for B only, and among the first three for A and B. Neither finds C's lesson.

$$
\begin{aligned}
\text{pages: hit@}1 &= \dfrac{1}{3} \approx 0.33, \quad \text{hit@}3 = \dfrac{2}{3} \approx 0.67 \\[6pt]
\text{parts: hit@}1 &= \dfrac{1}{3} \approx 0.33, \quad \text{hit@}3 = \dfrac{2}{3} \approx 0.67
\end{aligned}
$$

A tie at both k, but at k = 1 it comes from different questions: the pages answer A, the parts B. The share says how often; the rows say which questions to read.

Run Step 4 of the lab now; predict its (a) first.

``` python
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

``` text
hit@1: pages 0.60, parts 0.80
hit@3: pages 0.75, parts 0.90
hit@5: pages 0.85, parts 0.90
```

At k = 1 the parts lead, 0.80 against 0.60: 16 questions against 12, the numbers of Why this matters. At k = 3 they lead 0.90 against 0.75, and at k = 5 by 0.90 against 0.85: the gap shrinks as k grows. Why it shrinks is Step 4's question (c).

### An index: smaller codes, approximate

An exact search compares the question with every stored vector: here 1,201 comparisons of 384 numbers for each question, and the count grows with the collection. An index spends less on each comparison. LanceDB's IVF-PQ index does two things:

- it groups the vectors into partitions of near vectors, and the search of a large collection can read only the partitions nearest the question. LanceDB picks how many to read, more when needed ("Leave unset to use Auto", says its page "Vector Indexing"); here the answers came from all 4 partitions;
- it keeps a short code of each vector, 48 bytes in place of the 1,536 bytes of its 384 numbers, and compares the question with the codes.

Here, then, the error comes from the codes. A distance computed on a code is **approximate**, so the k parts the index returns may differ from exact search's k, and nothing reports it. The share it finds is its **recall**: the exact search's parts that the index also returns, over all of them,

$$
\text{recall@}k = \dfrac{\text{exact parts the index returns}}{k \times \text{questions}}.
$$

By hand, on one made-up question: exact search returns parts 11, 42, 7, 90 and 3, by part number, and the index returns parts 42, 11, 63, 7 and 3. Four parts are in both, 11, 42, 7 and 3; the index lost part 90 and returned part 63 in its place. The order does not count, only which parts come back:

$$
\begin{aligned}
\frac{4}{5 \times 1} &= 0.80 && \text{recall@5}
\end{aligned}
$$

`refine_factor` asks the index for more candidates than k and ranks them again by their full vectors, which brings back parts the codes misplaced.

Run Step 5 of the lab now; predict its (a) first.

``` python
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

``` text
the index alone finds every exact part: False
with refine_factor(10): True
```

On the 20 questions, the index alone misses some of the parts exact search finds, so its recall@5 is below 1; refined, it finds them all. Neither search raised an error. The index is trained at random: build it a second time and it may answer otherwise, which is why the cell prints only what held in every build.

### Which search for which use

Each choice of this lesson is made per use, from measurements on that use's own questions. A newspaper's archive has four uses:

| Use | What to embed | How to search |
|----|----|----|
| A reader's question, answered in any paragraph of long reports | parts | exact search |
| "Articles like this one" | one vector an article | exact search |
| Questions about the sports section only | parts | a filter first, on the section |
| A century of papers, millions of parts | parts | an index, its recall measured against exact search |

Parts when the answer may lie anywhere in a long text; one vector a page, or an article, when the question is the whole text. A filter first when the use limits where to look. Exact search while it is quick enough; an index only with its recall measured against exact search, on a gold set of the use's questions. And the vectors go in NumPy, DuckDB or a vector store according to who reads them, how many there are and whether they must stay on disk.

Lesson 1's table "Which system for which job" gains a row: to search texts by meaning, a vector store beside the database. At 1,201 parts, NumPy finds the same parts as LanceDB (Steps 2 and 3); the store's place is set by what it adds, in the frequent question below. Whether to search by keyword or by meaning stays Lesson 25's choice.

## Three more things

1.  **A third distance type.** `distance_type("dot")` gives 1 minus the inner product of the two vectors. For vectors of length 1 the inner product is the cosine, so its values are the `"cosine"` values. No cell of the lab prints it.
2.  **Parts that overlap.** A cut can fall in the middle of a sentence, and then neither part holds it whole. Parts that share their edges (an overlap of some word pieces) keep such a sentence whole in one of them, at the cost of more parts. Named here, not used in this course.
3.  **Other stores and indexes.** ChromaDB is another vector store; DuckDB's `vss` extension adds a vector index to DuckDB; HNSW is another kind of index, a graph of near vectors. Ways to reorder or mix the results (MMR, hybrid search with keywords, reranking) are left to Lesson 29.

## Common errors

1.  **A larger `_distance` read as more similar.** It is a distance: smaller is nearer, and LanceDB returns the rows nearest first. Sort ascending; to get the similarity of a `"cosine"` search, take 1 minus the `_distance`.
2.  **The `_distance` of `"l2"` taken for the distance.** It is the distance squared: 1.11 in Step 3, for a distance of about 1.05. On vectors of length 1 it is $2 - 2\cos$. Nor is the distance the sum of the differences' sizes (their absolute values: the Manhattan distance): from a to b in the toy, $|1| + |-1| = 2$, while the distance is $\sqrt{2} \approx 1.41$.
3.  **A filter after the search expected to return k rows.** It returns only those of the k nearest that pass: two of five in Step 3, with no error. When the use limits where to look, filter first.
4.  **hit@k reported at a k near the collection's size.** With 24 pages, a page search asked for k = 24 returns every page, so its hit@24 is 1 whatever the vectors. Report k = 1 too, where the designs differ most.
5.  **An index's answer taken as exact.** An approximate index can miss parts exact search finds, with no error. Measure its recall against exact search on your questions, and refine (`refine_factor`) if it is too low.

## A frequent question

**"Do I need a vector store for 1,201 vectors?"** Not for the search at this size. `nearest_parts`, the lab's NumPy search, and LanceDB's search return the same three parts for "the last seat" (Steps 2 and 3). What the store adds is around the search: the rows kept with their metadata, in a table on disk that is reopened after the program ends; a filter written in SQL; and an index when the collection grows. Its cost is one package more to install and keep.

## Exercises

- In the lab, after its five steps, two tasks: *the misses, and Lesson 25's questions* (Exercise 1 of the lab), on what the searches miss; and *smaller parts, and four uses* (Exercise 2 of the lab), on what to embed and which search to choose for a use.
- In the exercises with solutions, with no model to run:
  - *Distance or similarity*: Exercise 1 on the exercise page, distances by hand, and Exercise 2 on the exercise page, the nearest articles of a help center, in SQL.
  - *Parts and filters*: Exercise 3 on the exercise page, cutting a page, and Exercise 4 on the exercise page, a filter first, or after.
  - *Measuring a search*: Exercise 5 on the exercise page, hit@k and recall by hand, and Exercise 6 on the exercise page, true or false.
  - *Choosing*: Exercise 7 on the exercise page, CafeCoop, a coffee cooperative.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Euclidean distance** | how far apart two vectors end | $\lVert\mathbf{a}-\mathbf{b}\rVert$, the length of the difference: 0 for equal vectors, smaller for nearer; depends on the lengths as well as the directions, so it can order otherwise than the cosine; for length 1, its square is $2-2\cos$ and the two give one order |
| **Similarity search, k nearest** | the stored vectors nearest a question | the k nearest by a distance or a similarity chosen beforehand; an exact search compares the question with every stored vector; a ranking of k rows, fewer when fewer are stored |
| **Part of a text, metadata** | a long text the model must read whole | each section cut into the fewest parts of at most 254 word pieces, of nearly equal size; each keeps its lesson and section and gets its own vector; the parts hold all the text but white space |
| **Vector store** | vectors kept with their text and metadata | LanceDB, in the program, a table in a folder: `table.search(v).distance_type(kind).limit(k)`; `_distance` smaller for nearer: `"l2"` (default, no index) the squared distance, `"cosine"` 1 minus the similarity |
| **Metadata filter, first or after** | a use that limits where to look | `where("...")` first by default: the k nearest that pass, all that pass when fewer do; `prefilter=False`: those of the k nearest that pass, often fewer, maybe none |
| **Approximate index, recall** | a collection too large to compare with every vector | IVF-PQ: partitions and short codes; recall@k, the share of the exact k it returns, can fall below 1 with no error; `refine_factor` ranks more candidates again by their full vectors; trained at random |
| **Gold set, hit@k** | to tell a better search | questions written with their answers; hit@k, the share whose answer is among the first k; two designs on one gold set; a large k against a small collection hides differences |
| **Choosing a search's design** | per use, from measurements | parts for answers anywhere in a long text, one vector a page for "pages like this one"; a filter first when the use limits where to look; exact search while quick enough, an index with its recall measured; NumPy, DuckDB or a store by who reads the vectors, how many, on disk or not |

## Key points

- The Euclidean distance of two vectors is the length of their difference, smaller for nearer vectors; it depends on the lengths as well as the directions, so it can order vectors otherwise than the cosine similarity; for vectors of length 1 its square is $2 - 2\cos$, and the two give one order.
- A long text is searched as parts the model reads whole, each stored with its vector and its metadata; a vector store returns the k parts nearest the question; a filter on the metadata applied first returns the k nearest among the parts that pass (all of them when fewer pass), and applied after the search keeps only those of the k that pass: at most k, often fewer, maybe none.
- hit@k is the share of a gold set's questions whose answer is among the first k results; on the course's 20 questions, parts put the right lesson first more often than whole pages, and a large k against a small collection can hide the difference.
- Choose from measurements: parts when the answer may lie anywhere in a long text, one vector a page for "pages like this one"; a filter first when the use limits where to look; exact search while it is quick enough, an index only with its recall measured against exact search.

## Where to go deeper

Optional: what the exercises need is on this page.

- LanceDB, "Vector Search": `search`, `distance_type`, `limit` and the `_distance` column.
- LanceDB, "Metadata Filtering in LanceDB": `where`, and filtering before or after the search.
- LanceDB, "Vector Indexing": IVF-PQ, its partitions and codes, and `refine_factor`.
- DuckDB 1.3, "Array Functions": `array_distance`, `array_cosine_similarity` and the other functions on fixed-size arrays.
