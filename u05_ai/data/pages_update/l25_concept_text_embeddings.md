# Lesson 25: Unstructured Data and Embeddings: Text as Vectors

## Learning objectives

By the end of this lesson you will be able to:

- **Use** SQL on unstructured data: (a) read text files into DuckDB as rows with their metadata, telling characters from bytes; (b) search the text by its characters with `ILIKE`, and say what a search finds and misses. *(Apply)*
- **Compute** and keep embeddings: (a) embed texts with a sentence-transformers model and store the vectors beside their texts in DuckDB, with the model and the text's hash; (b) compute cosine similarity by hand, in NumPy and in DuckDB, and read a matrix of similarities. *(Apply)*
- **Examine** what an embedding captures and leaves out: (a) a search by meaning against a keyword search on the same questions, where each finds the right text and where it fails; (b) the model's limit of word pieces: which part of a text its vector stands for, and an edit the vector does not see. *(Analyze)*
- **Judge**, for each search a use needs, keyword search, search by meaning or both, which text to embed, and what to store beside each vector so that the rows to embed again are found. *(Evaluate)*

> **Where this sits:** the first lesson of Module 5. Module 4 ended with the code that reads and writes the university's rows. This module turns to texts: whole pages kept as values, and the vectors a model makes of them, which the module's final project searches. Lesson 26 goes on to search these pages in parts the model reads whole.

> **Practice:** Lab --- Text as vectors · · Exercises with solutions

> **In class and afterwards.** Start the lab's Setup at the class's opening (about 20 seconds, the model's download included): it loads the model this lesson uses and the index of the course's own 24 concept pages, the texts this page searches. The class goes through Why this matters and sections 1 to 4, with the lab's Steps 1 to 5. Before each Step, a line asks you to run it and to predict its (a) first; this page quotes whole the cells it needs. For afterwards: **Three more things**, the common errors and the frequent question; the lab's two exercises; and the exercise page.

The pages of this course are the data now: Lessons 1 to 24, each a long text, read into a table and searched two ways.

## Why this matters

**22,287 characters of 838,596.** The course's 24 pages hold 838,596 characters. The model this module uses turns each page into a vector, and reads 22,287 of those characters, 2.7%. Asked for the last seat, a story nine pages tell, it answers Lesson 13.

Module 5's final project is a "chat with your data" over these pages: a question in, the pages that answer it out. Before any of that, this lesson answers four questions: what a table can do with a text (section 1); what a vector of a text is, and what part of the text it holds (section 2); how close two vectors are (section 3); and what to keep beside a vector, and which search to use (section 4). A vector of a text holds what the model read of it, and of a long text the model reads only the start.

## 1. Text and binary data in a table

### Texts and files as values

A column of the university's tables holds one value with a meaning of its own: a capacity, a name, a date. A page of this course is different: its title, its objectives and its sections are all inside one long text, with no columns to split them. **Unstructured data** has no columns inside it. It comes in two kinds:

- **a text**: characters, stored as bytes through an encoding, UTF-8 here;
- **a binary value**, such as an image, an audio file or a PDF: bytes only, with no characters to read. The course's pages had figures; they were dropped from the collection, which keeps the texts.

In UTF-8 an ASCII character (a letter of English, a digit, a space) takes one byte, and other characters take more. "Peñuelas" has 8 characters and takes 9 bytes: the ñ takes two.

A table keeps such a value whole, as one value, beside the columns that describe it, its **metadata**: a file name, a size, a lesson, a title. DuckDB queries a file where it lies (Lesson 10), and two of its functions read a folder of files, one row a file:

``` sql
SELECT filename, size, last_modified, content
FROM read_text('pages/*.md');     -- content: VARCHAR, the file's text

SELECT filename, size, last_modified, content
FROM read_blob('images/*.png');   -- content: BLOB, the file's bytes
```

| Column | What it holds |
|----|----|
| `filename` | the file's path, as the glob found it |
| `content` | the whole file: `VARCHAR` for `read_text`, `BLOB` for `read_blob` |
| `size` | the file's size in bytes |
| `last_modified` | when the file last changed |

`length(content)` counts a text's characters; its `size` is larger when a character takes more than one byte. The text itself is one value that SQL compares whole or searches by its characters. The metadata is what SQL can sort and filter on: in the lab, `index.csv` gives each page its lesson and title, joined to the files by name.

### Searching by characters

Five sentences, lettered A to E, run through this page and the lab:

|     | Sentence                                                        |
|-----|-----------------------------------------------------------------|
| A   | Two students tried to take the last seat in the section.        |
| B   | Both enrollments went through although only one place was left. |
| C   | We booked the last seat on the flight to Miami.                 |
| D   | The meeting room has a round table with six seats.              |
| E   | The cache answered with an old count of free places.            |

A tells of the last seat in a section; B tells the same event in other words, with no word of A's; C is the last seat on a flight; D, a meeting room's seats; E, a cache's old count.

The first way to search them compares characters. **Keyword search** (also called "lexical search") keeps the rows whose text holds the words of the search:

``` sql
SELECT letter FROM sentences WHERE text ILIKE '%last seat%';   -- A, C
SELECT letter FROM sentences WHERE text ILIKE '%seat%';        -- A, C, D
```

`text ILIKE '%last seat%'` keeps the rows whose text holds the characters `last seat` in that order, in any case: `%` stands for any run of characters, none included, and `_` for any one character. `LIKE` is the same test minding the case: `LIKE '%Last seat%'` keeps no sentence. The first search keeps A and C. The second keeps A, C and D: D's "seats" holds the characters `seat`. A search finds its characters inside longer words too: `'%lock%'` keeps a text that says "block". B, the same event as A, is kept by neither search: it says it in other words. And each row is kept or not, yes or no; a keyword search never says how close a text comes.

Run Step 1 of the lab now; predict its (a) first. It reads the 24 pages into a table `pages`, one row a page, with its lesson and title from the index, joined on the file's name (`parse_filename` gives the file's name without its folder). It compares characters and bytes on Lessons 1 and 8, and defines `keyword`, a search by `ILIKE` with a parameter:

``` python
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

``` text
Lesson 1: 25,921 characters, 25,923 bytes, ['MIDDLE DOT', 'MIDDLE DOT']
Lesson 8: 30,652 characters, 30,654 bytes, ['MIDDLE DOT', 'MIDDLE DOT']
last seat:  [3, 7, 8, 17, 19, 21, 22, 23, 24]
final seat: []
```

Lessons 1 and 8 each take 2 bytes more than their characters. The cell lists the characters that are not ASCII: on these two pages, only two middle dots (`·`), and a middle dot takes two bytes in UTF-8, one more than an ASCII character. Nine lessons hold "last seat", the course's story of two students and one place. Not one holds "final seat": a page that tells the same story in other words is not found by those words.

## 2. Texts as vectors

### A text becomes 384 numbers

The second way to search needs each text turned into numbers. An **embedding model** turns a text into a vector, a fixed number of entries, whatever the text's length; that vector is the text's **embedding**. This lesson's model is sentence-transformers' all-MiniLM-L6-v2. It gives 384 numbers for any text, a vector of length 1, and the same numbers, to rounding, each time it is given the same text. Setup pins the model's revision (`1110a24`, the first seven characters of its revision on Hugging Face), so a later upload of the model cannot move the numbers.

The model was trained on many pairs of texts so that texts of close meaning get vectors that point in close directions. How it was trained is not this course's subject: it is used here, not trained, and its vectors are compared only with vectors made by the same model.

In the lab, `model.encode` takes the five sentences and returns one row a sentence: 5 rows of 384 numbers. Before it computes anything, the model splits a text into **word pieces** (the model card calls them "tokens"): a word it has as a whole stays one piece; another is split into pieces it has, its later pieces marked `##`. "Both enrollments went through" is five pieces:

$$
\texttt{both},\ \texttt{enrollment},\ \texttt{\#\#s},\ \texttt{went},\ \texttt{through}
$$

and the model puts two marks of its own around them, one before and one after. Each piece gets a vector inside the model; the text's vector is the mean of its pieces' vectors, the two marks included, made length 1.

### What the model reads of a page

A model reads a limited number of word pieces. The model card says it in one sentence: "input text longer than 256 word pieces is truncated." A longer text is **cut**, with no error, and its vector is the vector of its start. In words: a model that reads $L$ word pieces at most, its two marks included, reads $L - 2$ pieces of a text. For this model,

$$
256 - 2 = 254 \text{ pieces of text.}
$$

A share read, counted in word pieces, is the pieces read over the text's own pieces, the two marks left out of both; the lab's share of a page counts characters, those read over the page's characters.

Run Step 2 of the lab now; predict its (a) first. Its first cell embeds the five sentences:

``` python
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

``` text
(5, 384) float32
[ 0.036  0.068  0.034 -0.008] ...
lengths: [1. 1. 1. 1. 1.]
['both', 'enrollment', '##s', 'went', 'through']
```

The shape is 5 sentences by 384 numbers, each a 4-byte `float32`. The cell prints the first four of A's 384 numbers. Every length is 1 (`axis=1` takes each row's length). The last line is the word pieces of the section above. The second cell measures what the model reads of each page. The tokenizer's `offset_mapping` gives where each piece starts and ends in the text, so the end of the last piece read is the number of characters read:

``` python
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

``` text
Lesson 8: 30,652 characters, 8,344 word pieces
the model reads 874 characters, up to: '; (b) why two enrollments that'
the same vector: True
24 pages: 22,287 of 838,596 characters read (2.7%)
stops inside the learning objectives: 24 of 24 pages
the most of one page read: 3.8%, Lesson 3
```

Lesson 8 has 30,652 characters, 8,344 word pieces; the model reads its first 874 characters and stops in the middle of a learning objective. The vector of the whole page and the vector of those 874 characters are the same vector: the rest of the page changes nothing in it. Over the 24 pages, the model reads 22,287 of 838,596 characters, 2.7%. On every one of the 24 pages the reading stops inside the learning objectives, so no page's Why this matters is read. The most read of one page is 3.8%, of Lesson 3. Each page's vector stands for its title and the start of its objectives. Splitting a text into parts the model reads whole is Lesson 26's.

## 3. How close two vectors are

### The cosine of two vectors

Two vectors of close meaning point in close directions, so the measure compares directions and leaves the lengths out. The **cosine similarity** of two vectors, neither of length 0, is the cosine of the angle between them: 1 when they point the same way, whatever their lengths; 0 when they are perpendicular; $-1$ when they point opposite ways. It is computed as the inner product of the two vectors (the sum of the products of their entries; also called the "dot product"), divided by the product of their lengths (the length is also called the "norm").

For vectors $\mathbf{a}$ and $\mathbf{b}$ of $d$ numbers ($d = 384$ for the model):

$$
\mathbf{a} \cdot \mathbf{b} = \sum_{i=1}^{d} a_i b_i,
\qquad
\|\mathbf{a}\| = \sqrt{\mathbf{a} \cdot \mathbf{a}},
\qquad
\cos(\mathbf{a}, \mathbf{b}) = \dfrac{\mathbf{a} \cdot \mathbf{b}}{\|\mathbf{a}\|\,\|\mathbf{b}\|},
$$

a number from $-1$ to $1$. When $\|\mathbf{a}\| = \|\mathbf{b}\| = 1$, the division is by 1, and $\cos(\mathbf{a}, \mathbf{b}) = \mathbf{a} \cdot \mathbf{b}$.

Five vectors of two numbers show it by hand: $\mathbf{a} = (4, 3)$; $\mathbf{b} = (3, 4)$, a turned a little; $\mathbf{c} = (-3, 4)$, a turned a quarter; $\mathbf{d} = (8, 6)$, a doubled; $\mathbf{e} = (-4, -3)$, a reversed.

*Figure: Five vectors: b turned a little from a, c a quarter turn, d twice a, e opposite a.*

The orange arrow d lies over a's blue line and goes twice as far: the same direction, another length. b leans a little away from a, c stands at a right angle to it, and e points back.

Every vector but d has length 5, since $4^2 + 3^2 = 25$; d has length 10. For a and b:

$$
\begin{aligned}
\mathbf{a} \cdot \mathbf{b} &= 4 \cdot 3 + 3 \cdot 4 = 12 + 12 = 24\\[6pt]
\|\mathbf{a}\| &= \sqrt{4^2 + 3^2} = \sqrt{25} = 5\\[6pt]
\|\mathbf{b}\| &= \sqrt{3^2 + 4^2} = \sqrt{25} = 5\\[12pt]
\cos(\mathbf{a}, \mathbf{b}) &= \dfrac{\mathbf{a} \cdot \mathbf{b}}{\|\mathbf{a}\|\,\|\mathbf{b}\|} = \dfrac{24}{5 \cdot 5} = \dfrac{24}{25} = 0.96
\end{aligned}
$$

The other pairs, the same way:

$$
\begin{aligned}
\cos(\mathbf{a}, \mathbf{c}) &= \dfrac{4 \cdot (-3) + 3 \cdot 4}{5 \cdot 5} = \dfrac{0}{25} = 0\\[12pt]
\cos(\mathbf{a}, \mathbf{d}) &= \dfrac{4 \cdot 8 + 3 \cdot 6}{5 \cdot 10} = \dfrac{50}{50} = 1\\[12pt]
\cos(\mathbf{a}, \mathbf{e}) &= \dfrac{4 \cdot (-4) + 3 \cdot (-3)}{5 \cdot 5} = \dfrac{-25}{25} = -1\\[12pt]
\cos(\mathbf{b}, \mathbf{c}) &= \dfrac{3 \cdot (-3) + 4 \cdot 4}{5 \cdot 5} = \dfrac{7}{25} = 0.28
\end{aligned}
$$

| Pair | Inner product | Lengths  | Cosine |
|------|---------------|----------|--------|
| a, b | 24            | 5 and 5  | 0.96   |
| a, c | 0             | 5 and 5  | 0      |
| a, d | 50            | 5 and 10 | 1      |
| a, e | $-25$         | 5 and 5  | $-1$   |
| b, c | 7             | 5 and 5  | 0.28   |

d is a doubled, and its cosine with a is 1: the length does not count, only the direction. Divide a by its length and its direction stays, with length 1:

$$
\begin{aligned}
\frac{\mathbf{a}}{\|\mathbf{a}\|} &= \left(\frac{4}{5}, \frac{3}{5}\right) = (0.8, 0.6)\\[12pt]
\left\|\frac{\mathbf{a}}{\|\mathbf{a}\|}\right\| &= \sqrt{0.8^2 + 0.6^2} = \sqrt{0.64 + 0.36} = 1
\end{aligned}
$$

**The inner product is the cosine only for vectors of length 1**

The model's vectors have length 1, so their inner product is their cosine. For other vectors, divide by the lengths: a and d have inner product 50 and cosine 1.

### A matrix of similarities

Run Step 3 of the lab now; predict its (a) first. It computes the toy's cosines in NumPy, then compares the five sentences, each with every other:

``` python
def cosine(a, b):
    """The cosine similarity of two vectors."""
    return float(a @ b / (np.linalg.norm(a) * np.linalg.norm(b)))

a, b = np.array([4.0, 3.0]), np.array([3.0, 4.0])
print(round(cosine(a, b), 2), round(cosine(a, 2 * a), 2), round(cosine(a, -a), 2))
A, B = vectors[0], vectors[1]                   # the first two sentences
print(round(cosine(A, B), 3), round(float(A @ B), 3))
print(np.round(vectors @ vectors.T, 2))
```

``` text
0.96 1.0 -1.0
0.411 0.411
[[ 1.    0.41  0.36  0.23 -0.01]
 [ 0.41  1.    0.3   0.11  0.22]
 [ 0.36  0.3   1.    0.24  0.13]
 [ 0.23  0.11  0.24  1.    0.08]
 [-0.01  0.22  0.13  0.08  1.  ]]
```

The first line is section 3's toy again: a and b, 0.96; a and twice a, 1; a and its opposite, $-1$. The second line compares sentences A and B two ways, by `cosine` and by the inner product alone: both 0.411, since the model's vectors have length 1. `vectors @ vectors.T` takes the inner product of each row with every row: row and column $i$ are the $i$-th sentence, A to E. Its diagonal is 1, each sentence against itself, and it reads the same across as down.

Read row A. B comes first, at 0.41, though it shares no word with A; C comes next, at 0.36, though it shares the words "the last seat" with A; then D at 0.23, and E at $-0.01$, just under 0. Texts of close meaning get a high similarity even with no word in common, and shared words alone do not put a text first: B, sharing no word, ranks above C.

The same Step then draws the 24 pages' matrix as a heatmap, one square a pair of lessons, its colour the similarity. The brighter blocks lie near the diagonal. The cell also prints the heatmap's lowest value, 0.1: every pair of the course's pages has a similarity above 0.

## 4. Vectors in a database

### A search by meaning, in NumPy and in DuckDB

A **search by meaning** (also called "semantic search") embeds the question with the same model and orders the texts by the similarity of their vectors to the question's vector, highest first. Every text gets a score, so the answer is a ranking, never a yes or no. With the 24 pages' vectors as the rows of an array `page_vectors`, all of length 1, the similarities to a question's vector `q` are one product, `page_vectors @ q`.

The same vectors can live in the table, beside each page's text and metadata: a column `embedding FLOAT[384]`, an array of 384 four-byte numbers, filled row by row. A vector takes 1,536 bytes. In SQL, `array_cosine_similarity(embedding, ?::FLOAT[384])` gives each row's similarity to the question's vector, passed as the parameter `?` like the words of `keyword`. `x::T` is DuckDB's short form of `CAST(x AS T)`, the cast earlier lessons wrote: `?::FLOAT[384]` makes the parameter, the question's vector from Python, an array of the column's type. In the cell below, `::DOUBLE` turns the similarity, a `FLOAT`, into a `DOUBLE` before `round`: a `FLOAT` holds 0.556 only approximately, and rounded as one it would reach Python as 0.5559999942779541.

Run Step 4 of the lab now; predict its (a) first. It searches the pages by meaning in NumPy and in DuckDB, then by keyword, for the same question. In `nearest`, `np.argsort(-scores, kind="stable")[:k]` gives the places of the k highest scores, two equal ones in lesson order:

``` python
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

``` text
numpy:   [(13, 0.556), (12, 0.386), (9, 0.264)]
duckdb:  [(13, 0.556), (12, 0.386), (9, 0.264)]
keyword: []
the last seat: [(13, 0.174), (17, 0.13)]
'last seat' read in: [17]; past the cut in the other 8
putconn: [23] [(22, 0.126)]
the lsat seat: 0.6 []
```

For the question "rank rows inside each group", by meaning, NumPy and DuckDB give the same three lessons, in the same order, with the same values to three decimals: first Lesson 13, on window functions and rankings, at 0.556. By keyword, nothing: no page holds those characters in that order.

The next two lines are the hook's miss. Asked for "the last seat", the search by meaning ranks Lesson 13 first at 0.174 and Lesson 17 second at 0.13, and Lesson 13 is not one of the nine pages that hold the words. Of those nine, only Lesson 17 holds them within the part the model reads; the other 8 hold them past the cut, where no vector sees them. Lesson 17's are read, and still it ranks second: words read are not enough to rank first. The `putconn` and typo lines come back in section 4's last part and in Three more things.

### What to keep beside a vector

A stored vector is a value made from other data and kept beside it, like the copies of Lesson 5 and the cached answer of Lesson 21: when its text changes, nothing changes the vector with it. Two more columns say what each vector was made from:

- `model`: the model's name and the first seven characters of its revision, `1110a24`;
- `text_md5`: `md5(text)`, a hash of the text embedded, 32 characters (not Lesson 21's Redis hash, a value with fields). The same text gives the same 32 characters every time; an edited text, in practice, other ones.

Compared with the model in use and with `md5(text)` now, they find the rows to embed again, without embedding every row.

Run Step 5 of the lab now; predict its (a) first. It fills the two columns, adds a sentence at the end of Lesson 21's text (`||` joins two texts), and looks for the changed rows:

``` python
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

``` text
changed since embedded: [(21,)]
vector changed: False
```

The added sentence changes Lesson 21's text, so its hash no longer matches the stored one, and `WHERE md5(text) <> text_md5` flags that row and no other. Embedded again, the changed text gives the same vector as before: the sentence lies past the cut, and the vector never stood for that part of the page. An edit the model reads can move a vector; Step 5 (b) measures one. The test on `model` is Step 5 (c)'s, and another model's vectors are in Three more things.

### Keyword or meaning, by the search

Neither search wins everywhere. Three searches from this page, side by side:

| Search | Keyword finds | Meaning ranks | Choose |
|----|----|----|----|
| sentence A, over the five sentences | `ILIKE '%last seat%'`: A and C, yes or no | after A, B (0.41) above C (0.36) | keyword when those words must appear; meaning when the event is wanted |
| "rank rows inside each group", over the pages | nothing | Lesson 13 first | meaning |
| the identifier `putconn`, over the pages | Lesson 23, the one page holding it | Lesson 22 first: wrong | keyword |

The choice is made for each search, by what the users type and what must be found: keyword search for exact identifiers and for words that must appear; search by meaning for questions in the users' own words; both when the users write either. Exercise 2 of the lab asks it for four searches over the course's pages.

## Three more things

**1. Vectors of two models are not comparable.** Another small model, sentence-transformers/paraphrase-MiniLM-L3-v2 (revision `4ca7077`), also gives 384 numbers. Compare each of the five sentences' vectors from that model with the same sentence's vector from this lesson's model: the similarities run from only 0.28 to 0.36, where one model gives a sentence 1 against itself. Within the other model, A and B score 0.4. A `FLOAT[384]` column takes the vectors of both, with no error. Only the stored `model` column says which is which.

**2. A vector is smaller than a long text, and holds less of it.** A vector takes 1,536 bytes; the 24 pages' vectors, 36,864 bytes; the 24 texts, 838,648 bytes. These 24 vectors are smaller than their texts, though sentence A's 56 bytes are fewer than its vector's 1,536. Of a long page, the vector never held more than the start. No function in this lesson gives a text back from its vector: keep the text beside it.

**3. A typo.** Step 4's last line compares "the last seat" with "the lsat seat": 0.6, higher than the 0.41 of A and B, the same event in other words. The typo as keywords, `keyword("lsat seat")`, finds no page.

## Common errors

Errors 1 and 2 mistake what a vector holds, error 3 mistakes the similarity, errors 4 and 5 mistake the search.

1.  **A page's vector taken for the whole page.** Lesson 8's vector is the vector of its first 874 characters; a question answered further down the page does not reach it. *Fix:* embed a text that fits within the model's 254 pieces of text.

2.  **Another model's vectors compared with these.** Their numbers fit the same `FLOAT[384]` column, and their similarities mean nothing. *Fix:* one model for the stored vectors and the question; store the model with the vectors and compare only rows of the model in use.

3.  **The inner product used as the cosine on vectors not of length 1.** a and d have inner product 50 and cosine 1. *Fix:* divide by the product of the lengths, or use `cosine` or `array_cosine_similarity`.

4.  **`LIKE` for `ILIKE`, or `'word%'` for `'%word%'`.** `LIKE '%Last seat%'` keeps no sentence, since A and C write "last" in lowercase; `ILIKE 'last seat%'` keeps only a text that starts with those characters. *Fix:* `ILIKE`, with `%` on both sides.

5.  **Vectors kept with no hash of their text.** A changed text is then found only by embedding every row and comparing. *Fix:* store `md5(text)` with each vector, and compare it with `md5(text)` now.

## A frequent question

**Is a similarity of 0.5 high?** There is no fixed scale. In this lesson's measures, A and B, the same event, score 0.41, and A and E, unrelated, score $-0.01$, just under 0. Step 4's question finds its lesson, Lesson 13, at 0.556, and the next ones at 0.386 (Lesson 12) and 0.264 (Lesson 9). "The last seat" ranks a wrong lesson first at 0.174, lower still. Compare similarities from one model, for one question: the order matters more than the number. A threshold, a score under which a result is dropped, is chosen on measured questions; Lesson 29 does it.

A better keyword search exists: DuckDB's full-text search extension, `fts`, ranks the texts by the words they share with the question (its score is called BM25). It is still a search by words.

## Exercises

- In the lab, after its five steps, two tasks: *six questions, two searches* (Exercise 1 of the lab), where you put six questions to both searches over the pages and say where each fails; and *four searches for the course's pages* (Exercise 2 of the lab), where you choose a search for each use.
- In the exercises with solutions, with no model to run:
  - *Text in a table*: Exercise 1 on the exercise page, characters, bytes and vectors, and Exercise 2 on the exercise page, searching a help desk's messages in SQL.
  - *How close two vectors are*: Exercise 3 on the exercise page, cosines by hand, and Exercise 4 on the exercise page, stored vectors, in SQL.
  - *What a vector stands for*: Exercise 5 on the exercise page, what the model reads, and Exercise 6 on the exercise page, true or false.
  - *Keyword or meaning*: Exercise 7 on the exercise page, CityLine, a town's service requests.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Unstructured data, BLOB** | texts and files kept in a table | no columns inside; a whole text as `VARCHAR`, a binary value as `BLOB`, beside its metadata; `read_text('glob')` and `read_blob('glob')`: one row a file (`filename`, `content`, `size` in bytes, `last_modified`); `length` counts characters, the bytes are more when a character takes more than one |
| **Keyword search** | words that must appear | `text ILIKE '%words%'`: those characters in that order, in any case, inside longer words too; `LIKE` minds the case; yes or no, never how close; misses other words |
| **Embedding, embedding model** | a text turned into numbers | all-MiniLM-L6-v2: 384 numbers for any text, length 1, the same each time to rounding; close meanings, close directions; compared only with the same model's vectors |
| **Word piece, the model's limit** | what a vector stands for | 256 pieces at most, two marks included; a longer text cut with no error, its vector that of its first 254 pieces: a course page's title and the start of its objectives, at most 3.8% |
| **Cosine similarity** | how close two vectors are | inner product over the product of the lengths: 1 the same way, 0 perpendicular, $-1$ opposite; for length 1, the inner product |
| **Search by meaning** | questions in other words | the question embedded by the same model, the texts ranked by similarity: a ranking, never yes or no; can miss an identifier, or words its vectors never read |
| **Vectors in a table** | keeping vectors with their texts | a NumPy array, one row a text, or `FLOAT[384]`; `array_cosine_similarity(embedding,?::FLOAT[384])` ranks as `page_vectors@q`; 1,536 bytes a vector |
| **What to store beside a vector** | finding the rows to embed again | the model with its revision and `md5(text)`, compared with the model in use and `md5(text)` now; an edit past the cut leaves the vector as it was |
| **Choosing keyword or meaning** | each search a use needs | keyword for exact identifiers and words that must appear, meaning for the users' own words, both when they write either |

## Key points

- A table keeps a text or a binary value whole, as one value beside its metadata; `ILIKE '%words%'` keeps the rows whose text holds those characters in that order, in any case, inside longer words too, and misses a text that says the same in other words.
- An embedding model turns a text into a vector of a fixed number of entries; the cosine similarity of two vectors, their inner product over the product of their lengths, runs from -1 to 1, and texts of close meaning get a high one even with no word in common; for vectors of length 1 it is their inner product.
- The model reads at most 256 word pieces, its two marks included; a longer text is cut with no error, so its vector stands only for its start: for each course page, its title and the start of its objectives, at most 3.8% of its characters; an edit past the cut leaves the vector as it was.
- Choose per search: keywords for exact identifiers and words that must appear, meaning for questions in the users' own words, both when they write either; store the model and the text's hash beside each vector, and embed again when either changes.

## Where to go deeper

Optional: what the exercises need is on this page.

- **The model's card, sentence-transformers/all-MiniLM-L6-v2:** what the model was trained on, its 384 numbers and its limit of 256 word pieces, from its authors.
- **Sentence Transformers, Pretrained Models:** the library's models side by side, all-MiniLM-L6-v2 among them, with their sizes and scores.
- **DuckDB 1.3, Array Functions:** `array_cosine_similarity`, the inner product and the other functions on fixed-size arrays such as `FLOAT[384]`.
- **DuckDB 1.3, Directly Reading Files:** `read_text` and `read_blob`, their columns and their globs.
