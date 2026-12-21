---
title: "Lab: Documents and Nested JSON in DuckDB: Embed, Reference, Schema-on-Read"
unit: "III"
lesson: 18
type: lab
tags: [documents, JSON, nested data, read_json, unnest, STRUCT, LIST, embed, reference, schema-on-read, schema-on-write, SQL, duckdb, shop]
difficulty: intermediate
duration: "80 mins"
---

# Lab: Documents and Nested JSON in DuckDB: Embed, Reference, Schema-on-Read

**Goal:** turn the shop's orders into JSON documents, one an order with its lines inside it, read fields and positions
inside them, turn their arrays back into rows, count what the documents copy, and watch a renamed field slip past the
reader of a file and be refused by a table. This lab goes with the concept page
[Documents and Nested JSON in DuckDB: Embed, Reference, Schema-on-Read](l18_concept_document_model.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom: each Step reads the files the Steps before it wrote. Step 1 builds the documents and writes them to a file, Step 2 reads fields and positions, Step 3 turns each line into a row, Step 4 counts what the documents copy, and Step 5 renames a field. The two exercises of *Your Turn* judge a customer's orders as one document and read Lesson 1's earthquake file as documents. In class: the Setup and Steps 1 to 5; afterwards: the two exercises of *Your Turn*. A cell that creates a table runs once: to repeat it, restart the session (*Runtime, Restart session*) and run the lab from the top.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u03_nosql/l18_lab_document_model.ipynb)

## Setup

As in Lessons 9 to 17, the SQL runs from Python: `con.sql(...)` sends a query to DuckDB, and the program keeps using its
result. The cell below is Lesson 12's Setup with four of the shop's tables (Lesson 6) and `import json`: it loads
`customers`, `products`, `orders` and `order_items` into a DuckDB database in memory. Nothing to install: Colab has
DuckDB and requests. The lab writes its files in `/tmp`.

```python
import json
from pathlib import Path

import duckdb
import requests

FOLDER = Path("../u01_relational/data/shop")        # in the course's folder
URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u01_relational/data/shop"     # on Colab: the course's site
con = duckdb.connect()                              # a database in memory
for name in ["customers", "products", "orders", "order_items"]:
    path = FOLDER / f"{name}.csv"
    if not path.exists():
        reply = requests.get(f"{URL}/{name}.csv", timeout=60)
        reply.raise_for_status()
        path = Path(f"/tmp/{name}.csv")
        path.write_bytes(reply.content)
    con.read_csv(str(path)).create(name)            # a table, its types guessed
    n = con.sql(f"SELECT count(*) FROM {name}").fetchone()[0]
    print(f"{name:12} {n:6,} rows")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
customers     3,000 rows
products        120 rows
orders       25,500 rows
order_items  55,846 rows
~~~
</details>

The four tables, as schema lines, as Lesson 6 printed them:

~~~text
customers(customer_id PK, name, town FK -> towns, joined_on)
products(product_id PK, name, category FK -> categories, price, added_on)
orders(order_id PK, customer_id FK -> customers, ordered_on)
order_items(order_id PK FK -> orders, line PK,
  product_id FK -> products, quantity, price_paid)
~~~

An order's lines are rows of `order_items`, each with the order's key; a guest's order has `NULL` in `customer_id`;
`price_paid` is the price on the order's day, and `price` in `products` is today's.
<!-- #endregion -->

## Step 1: The shop's orders as documents

The tables keep an order in several places: its row of `orders`, its rows of `order_items`, and the rows of `products`
they point to. A document keeps it in one place. The cell below builds one document for each order: its plain fields,
`order_id`, `ordered_on` and `customer_id`, and an array `lines` with an embedded document for each of its rows of
`order_items`, the product's name and category copied from `products`. The customer is not embedded: `customer_id`
stays a key. Every order of the shop has at least one line (Lesson 6), so the inner joins keep every order. `COPY`
then writes the documents to `/tmp/orders.json`, one document a line, in date order (`ORDER BY ordered_on, order_id`).
The cell prints how many documents and how many elements of `lines` the file holds, then the first document, through
Python's `json`.

**(a)** Before you run the cell, predict in a text cell: how many documents, and how many elements in all the `lines`
arrays? Lesson 6's counts are in the Setup's output.

```python
con.sql("""
    CREATE TABLE docs AS
    SELECT o.order_id, o.ordered_on, o.customer_id,
           list({'product': p.name, 'category': p.category,
                 'quantity': i.quantity, 'price_paid': i.price_paid}
                ORDER BY i.line) AS lines
    FROM orders AS o
    JOIN order_items AS i ON i.order_id = o.order_id
    JOIN products AS p ON p.product_id = i.product_id
    GROUP BY o.order_id, o.ordered_on, o.customer_id""")
con.sql("""COPY (SELECT * FROM docs ORDER BY ordered_on, order_id)
           TO '/tmp/orders.json'""")
texts = Path("/tmp/orders.json").read_text().splitlines()
elements = sum(len(json.loads(text)["lines"]) for text in texts)
print(f"{len(texts):,} documents, one a line; {elements:,} lines in all")
print("the first:")
print(json.dumps(json.loads(texts[0]), indent=2))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
25,500 documents, one a line; 55,846 lines in all
the first:
{
  "order_id": 1,
  "ordered_on": "2023-01-01",
  "customer_id": 958,
  "lines": [
    {
      "product": "Sketchbook, premium",
      "category": "Sketchbooks",
      "quantity": 1,
      "price_paid": 15.99
    },
    {
      "product": "Colored pencils",
      "category": "Sketchbooks",
      "quantity": 1,
      "price_paid": 9.99
    },
    {
      "product": "Flat brush, premium",
      "category": "Brushes",
      "quantity": 1,
      "price_paid": 23.99
    },
    {
      "product": "Lunch box, premium",
      "category": "Backpacks",
      "quantity": 1,
      "price_paid": 54.99
    }
  ]
}
~~~
</details>

**(a)** 25,500 documents, one for each row of `orders`, and 55,846 elements, one for each row of `order_items`: the
documents hold the tables' orders and lines, nothing lost and nothing added. The first document is order 1, with four
lines. An element has no `order_id`: its place in the document says whose line it is. It has no `line` number either:
its position in the array is the line's, since `list(... ORDER BY i.line)` keeps the lines in order. The product's
`product` and `category` are copies of a row of `products`; `quantity` and `price_paid` belong to the line.
<!-- #endregion -->

### Your part: order 2 by hand, and the guests

**(b)** The cell below prints order 2's row of `orders`, then its lines joined to `products`. In a text cell, write
order 2's document by hand, laid out as the first one above. Then uncomment and complete the next cell, which prints the
document `COPY` wrote for it, and compare. Which element of `texts` is it?

```python
for order_id, customer_id, ordered_on in con.sql("""
    SELECT order_id, customer_id, ordered_on
    FROM orders
    WHERE order_id = 2""").fetchall():
    print("orders:", order_id, customer_id, ordered_on)
print("its lines (line, product_id, name, category, quantity, price_paid):")
for line, product_id, name, category, quantity, price_paid in con.sql("""
    SELECT i.line, i.product_id, p.name, p.category, i.quantity, i.price_paid
    FROM order_items AS i
    JOIN products AS p ON p.product_id = i.product_id
    WHERE i.order_id = 2
    ORDER BY i.line""").fetchall():
    print(f"{line}, {product_id}, {name}, {category}, {quantity}, {price_paid}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
orders: 2 2786 2023-01-01
its lines (line, product_id, name, category, quantity, price_paid):
1, 25, Pencil case, Backpacks, 2, 35.99
~~~
</details>
<!-- #endregion -->

```python
# print(json.dumps(json.loads(texts[____]), indent=2))
```

**(c)** In Python, from `texts`: how many documents have `customer_id` null? Why those?

```python
# print(sum(1 for text in texts if json.loads(text)["customer_id"] ____ None))
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(b)** Order 2 is the file's second line, `texts[1]`: Python counts from 0, and orders 1 and 2 share their date, so
`order_id` puts order 1 first.

~~~python
print(json.dumps(json.loads(texts[1]), indent=2))
~~~

~~~text
{
  "order_id": 2,
  "ordered_on": "2023-01-01",
  "customer_id": 2786,
  "lines": [
    {
      "product": "Pencil case",
      "category": "Backpacks",
      "quantity": 2,
      "price_paid": 35.99
    }
  ]
}
~~~

The plain fields come from the row of `orders`; the one line becomes one element, with `product_id` replaced by the
product's name and category, and `line` and `order_id` left out. Order 2 has one line, so `lines` holds one element:
still an array.

**(c)**

~~~python
print(sum(1 for text in texts if json.loads(text)["customer_id"] is None))
~~~

~~~text
1574
~~~

1,574 documents: the guests' orders (Lesson 6). Their `customer_id` is `NULL` in `orders`, `COPY` wrote it as JSON's
`null`, and `json.loads` reads `null` as Python's `None`. The field is there, with no value.
</details>
<!-- #endregion -->

## Step 2: Fields and positions

`read_json` reads the file back as rows: each document a row, each of its fields a column, `lines` a column whose value
is an array. It guesses the file's schema from the documents themselves (more in
[section 4 of the concept page](l18_concept_document_model.qmd#c4-guess)). Inside a row, `lines[1]` is the first
element of the array, and `lines[1].product` that element's field `product`; `len(lines)` is the number of elements.
The cell lists the longest orders and their first product.

```python
longest = con.sql("""
    SELECT order_id, len(lines) AS n_lines,
           lines[1].product AS first_product
    FROM read_json('/tmp/orders.json')
    ORDER BY n_lines DESC, order_id
    LIMIT 3""").fetchall()
for order_id, n_lines, first_product in longest:
    print(f"{order_id:6}  {n_lines}  {first_product}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
    61  5  Copy paper
    95  5  Binder
   115  5  Acrylic paint
~~~
</details>

Orders 61, 95 and 115 have five lines each, the most of any order here (part (b) counts them all), and order 61's
first line is Copy paper. `lines[1]` is the first element: SQL counts an array's positions from 1.
<!-- #endregion -->

### Your part: positions 0 and 6, the last line, and the lengths

**(a)** In a text cell, predict order 61's `lines[0].product` and `lines[6].product`. Then uncomment and complete the
cell, which also asks for its last product, `lines[len(lines)].product`, and check your prediction.

```python
# print(con.sql("""
#     SELECT lines[0].product AS line_0, lines[____].product,
#            lines[len(lines)].product AS last_product
#     FROM read_json('/tmp/orders.json')
#     WHERE order_id = 61""").fetchone())
```

**(b)** How many documents have each length? Group by `len(lines)`.

```python
# for n_lines, documents in con.sql("""
#     SELECT len(lines) AS n_lines, count(*) AS documents
#     FROM read_json('/tmp/orders.json')
#     GROUP BY ____
#     ORDER BY n_lines""").fetchall():
#     print(f"{n_lines}  {documents:6,}")
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
print(con.sql("""
    SELECT lines[0].product AS line_0, lines[6].product,
           lines[len(lines)].product AS last_product
    FROM read_json('/tmp/orders.json')
    WHERE order_id = 61""").fetchone())
~~~

~~~text
(None, None, 'Acrylic paint')
~~~

Positions count from 1, so position 0 holds no element; order 61 has five lines, so position 6 holds none either.
DuckDB answers `NULL` for both, shown as `None` in Python, and raises no error. Its last product, at position
`len(lines)`, which is 5, is Acrylic paint. In Python, `doc["lines"][0]` would be the first line: the same array,
counted from 0.

**(b)**

~~~python
for n_lines, documents in con.sql("""
    SELECT len(lines) AS n_lines, count(*) AS documents
    FROM read_json('/tmp/orders.json')
    GROUP BY n_lines
    ORDER BY n_lines""").fetchall():
    print(f"{n_lines}  {documents:6,}")
~~~

~~~text
1   9,068
2   7,608
3   5,007
4   2,544
5   1,273
~~~

The five counts add up to 25,500, every document. No document has 0 lines and none more than 5; the more lines, the
fewer the documents.
</details>
<!-- #endregion -->

## Step 3: Each line a row

To group or filter an order's lines, take them out of the array first. `unnest(lines)` in a `SELECT` gives a row for
each element, the document's other columns repeated in each; done in a CTE (Lesson 14), its rows can then be grouped as
in Lesson 12. The cell sums the units of each category from the documents and, beside them, from the tables' join of
`order_items` with `products`.

```python
by_docs = con.sql("""
    WITH items AS (
        SELECT order_id, unnest(lines) AS l
        FROM read_json('/tmp/orders.json')
    )
    SELECT l.category, sum(l.quantity) AS units
    FROM items
    GROUP BY l.category
    ORDER BY units DESC
    LIMIT 4""").fetchall()
by_tables = dict(con.sql("""
    SELECT p.category, sum(i.quantity)
    FROM order_items AS i
    JOIN products AS p ON p.product_id = i.product_id
    GROUP BY p.category""").fetchall())
print("category           documents  tables")
for category, units in by_docs:
    print(f"{category:18} {units:9,} {by_tables[category]:7,}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
category           documents  tables
Pens and pencils      14,162  14,162
Paint                 13,319  13,319
Sketchbooks           13,286  13,286
Paper                 13,031  13,031
~~~
</details>

The four categories with the most units, and the same units from the documents as from the tables. Each row of `items`
is one element of an array, an order's line with its `order_id` beside it: the rows the tables' join gives.
<!-- #endregion -->

### Your part: the rows of items, revenue, and the guests' units

**(a)** In a text cell, predict how many rows `items` has, and how many different `order_id` it holds. Then uncomment
and complete the cell, and check.

```python
# print(con.sql("""
#     WITH items AS (
#         SELECT order_id, unnest(lines) AS l
#         FROM read_json('/tmp/orders.json')
#     )
#     SELECT count(*), count(DISTINCT ____)
#     FROM items""").fetchone())
```

**(b)** Each year's revenue, `quantity` times `price_paid`, rounded to two decimals: first from the documents (complete
the cell), then from the tables (write the query yourself, Lesson 12's).

```python
# for year, revenue in con.sql("""
#     WITH items AS (
#         SELECT ordered_on, unnest(lines) AS l
#         FROM read_json('/tmp/orders.json')
#     )
#     SELECT year(ordered_on) AS year, round(sum(l.quantity * l.____), 2)
#     FROM items
#     GROUP BY year
#     ORDER BY year""").fetchall():
#     print(f"{year}  {revenue:12,.2f}")
```

**(c)** How many units are in the guests' documents? The CTE must keep `customer_id` beside each element.

```python
# print(con.sql("""
#     WITH items AS (
#         SELECT customer_id, unnest(lines) AS l
#         FROM read_json('/tmp/orders.json')
#     )
#     SELECT sum(l.quantity) AS units
#     FROM items
#     WHERE ____""").fetchone())
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
print(con.sql("""
    WITH items AS (
        SELECT order_id, unnest(lines) AS l
        FROM read_json('/tmp/orders.json')
    )
    SELECT count(*), count(DISTINCT order_id)
    FROM items""").fetchone())
~~~

~~~text
(55846, 25500)
~~~

55,846 rows, one for each element, as many as the rows of `order_items`; 25,500 orders among them, every document,
since every document has at least one line. A document with an empty array would give no row, as an inner join drops
an order with no line (Lesson 11): to count documents, count `DISTINCT order_id`, not rows.

**(b)**

~~~python
for year, revenue in con.sql("""
    WITH items AS (
        SELECT ordered_on, unnest(lines) AS l
        FROM read_json('/tmp/orders.json')
    )
    SELECT year(ordered_on) AS year, round(sum(l.quantity * l.price_paid), 2)
    FROM items
    GROUP BY year
    ORDER BY year""").fetchall():
    print(f"{year}  {revenue:12,.2f}")
print("from the tables:")
for year, revenue in con.sql("""
    SELECT year(o.ordered_on) AS year, round(sum(i.quantity * i.price_paid), 2)
    FROM orders AS o
    JOIN order_items AS i ON i.order_id = o.order_id
    GROUP BY year
    ORDER BY year""").fetchall():
    print(f"{year}  {revenue:12,.2f}")
~~~

~~~text
2023    486,942.86
2024    581,827.75
2025    715,192.79
from the tables:
2023    486,942.86
2024    581,827.75
2025    715,192.79
~~~

The same three totals from both: the documents copied each line's `quantity` and `price_paid` as the tables hold them.

**(c)**

~~~python
print(con.sql("""
    WITH items AS (
        SELECT customer_id, unnest(lines) AS l
        FROM read_json('/tmp/orders.json')
    )
    SELECT sum(l.quantity) AS units
    FROM items
    WHERE customer_id IS NULL""").fetchone())
~~~

~~~text
(6485,)
~~~

6,485 units in the 1,574 guests' documents. `unnest` repeats `customer_id`, `NULL` here, in each of a document's
rows, so the filter keeps all of a guest's lines.
</details>
<!-- #endregion -->

## Step 4: What the documents copy

Each element copies a product's name. The cell counts, for each product, the documents that hold its name,
`count(DISTINCT order_id)` (here equal to its lines: no order of the shop has the same product on two lines, Lesson 6),
and, beside it, the rows of `products` that hold that name (`product_rows`), for the three names in the most documents.

```python
copies = con.sql("""
    WITH items AS (
        SELECT order_id, unnest(lines) AS l
        FROM read_json('/tmp/orders.json')
    ),
    counted AS (
        SELECT l.product, count(DISTINCT order_id) AS documents
        FROM items
        GROUP BY l.product
    )
    SELECT c.product, c.documents, count(*) AS product_rows
    FROM counted AS c
    JOIN products AS p ON p.name = c.product
    GROUP BY c.product, c.documents
    ORDER BY c.documents DESC
    LIMIT 3""").fetchall()
print("product              documents  rows of products")
for product, documents, product_rows in copies:
    print(f"{product:20} {documents:9,}  {product_rows}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
product              documents  rows of products
Acrylic paint            4,626  1
Copy paper               3,625  1
Sketchbook, premium      2,880  1
~~~
</details>

The name Acrylic paint is stored once in the tables and 4,626 times in the documents: each is a copy (Lesson 5). If the
shop renamed the product, the tables would change one row; the documents, every one of the 4,626 that hold it, or
they would disagree with each other.
<!-- #endregion -->

### Your part: a rename, the prices paid, and the categories

**(a)** The shop renames Gel pen. Run the cell's query filtered on `l.product = 'Gel pen'` (complete it): how many
documents change, and how many rows of the tables?

```python
# print(con.sql("""
#     WITH items AS (
#         SELECT order_id, unnest(lines) AS l
#         FROM read_json('/tmp/orders.json')
#     ),
#     counted AS (
#         SELECT l.product, count(DISTINCT order_id) AS documents
#         FROM items
#         WHERE ____
#         GROUP BY l.product
#     )
#     SELECT c.product, c.documents, count(*) AS product_rows
#     FROM counted AS c
#     JOIN products AS p ON p.name = c.product
#     GROUP BY c.product, c.documents""").fetchall())
```

**(b)** Each element also holds `price_paid`. Join `items` to `products` on the name; it is safe here, since no two
products share a name, as this cell shows:

```python
print(con.sql("SELECT count(*), count(DISTINCT name) FROM products").fetchone())
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
(120, 120)
~~~
</details>
<!-- #endregion -->

How many lines have a `price_paid` other than today's `price`, and of how many products? Should a change of price
update them?

```python
# print(con.sql("""
#     WITH items AS (
#         SELECT order_id, unnest(lines) AS l
#         FROM read_json('/tmp/orders.json')
#     )
#     SELECT count(*), count(DISTINCT p.product_id)
#     FROM items
#     JOIN products AS p ON p.name = l.product
#     WHERE ____""").fetchone())
```

**(c)** Which category is in the most documents, and in how many? Count `DISTINCT order_id` now: order 1 holds two
Sketchbooks. Then, in a text cell: should a document copy the category, or reference the product?

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
print(con.sql("""
    WITH items AS (
        SELECT order_id, unnest(lines) AS l
        FROM read_json('/tmp/orders.json')
    ),
    counted AS (
        SELECT l.product, count(DISTINCT order_id) AS documents
        FROM items
        WHERE l.product = 'Gel pen'
        GROUP BY l.product
    )
    SELECT c.product, c.documents, count(*) AS product_rows
    FROM counted AS c
    JOIN products AS p ON p.name = c.product
    GROUP BY c.product, c.documents""").fetchall())
~~~

~~~text
[('Gel pen', 216, 1)]
~~~

216 documents to rewrite, against 1 row of `products`.

**(b)**

~~~python
print(con.sql("""
    WITH items AS (
        SELECT order_id, unnest(lines) AS l
        FROM read_json('/tmp/orders.json')
    )
    SELECT count(*), count(DISTINCT p.product_id)
    FROM items
    JOIN products AS p ON p.name = l.product
    WHERE l.price_paid <> p.price""").fetchone())
~~~

~~~text
(11397, 40)
~~~

11,397 lines, of 40 products: Lesson 6's products whose price was raised after those orders. A change of price should
not update them. `price_paid` is not a copy of `price`: it is a value recorded with the order, the price of its day,
and it stays as it was, in the documents as in `order_items`.

**(c)**

~~~python
print(con.sql("""
    WITH items AS (
        SELECT order_id, unnest(lines) AS l
        FROM read_json('/tmp/orders.json')
    )
    SELECT l.category, count(DISTINCT order_id) AS documents
    FROM items
    GROUP BY l.category
    ORDER BY documents DESC, l.category
    LIMIT 1""").fetchall())
~~~

~~~text
[('Sketchbooks', 7364)]
~~~

Sketchbooks, in 7,364 documents. Either choice can be defended. A copy is read in every order, and a category rarely
changes, but a change costs those 7,364 documents. `product_id` in each element, with a join to `products`, keeps one
copy, but costs a join on every read.
</details>
<!-- #endregion -->

## Step 5: A field renamed

From 2025-12-01, say, the app that writes the orders has a new version, which writes each line's quantity as `qty`, not
`quantity`. The orders are real; the new version is a fiction. The cell rewrites December 2025's documents as that
version would and saves them as `/tmp/orders_new.json`: the file accepts them, as a file accepts any text. The tables
keep the truth. `read_json` guesses this file's schema from its first 20,480 documents (its default `sample_size`), and
`read_json(..., sample_size = -1)` makes it read them all. The cell sums each year's units from the new file and from
the tables.

```python
rewritten = []
for text in Path("/tmp/orders.json").read_text().splitlines():
    doc = json.loads(text)                          # a document: a dict
    if doc["ordered_on"] >= "2025-12-01":           # the app's new version
        for line in doc["lines"]:
            line["qty"] = line.pop("quantity")
    rewritten.append(json.dumps(doc))
Path("/tmp/orders_new.json").write_text("\n".join(rewritten) + "\n")
by_year = con.sql("""
    WITH items AS (
        SELECT ordered_on, unnest(lines) AS l
        FROM read_json('/tmp/orders_new.json')
    )
    SELECT year(ordered_on) AS year, sum(l.quantity) AS units
    FROM items
    GROUP BY year
    ORDER BY year""").fetchall()
in_tables = dict(con.sql("""
    SELECT year(o.ordered_on), sum(i.quantity)
    FROM orders AS o
    JOIN order_items AS i ON i.order_id = o.order_id
    GROUP BY year(o.ordered_on)""").fetchall())
print("year  documents  tables")
for year, units in by_year:
    print(f"{year}  {units:9,}  {in_tables[year]:6,}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
year  documents  tables
2023     29,087  29,087
2024     35,019  35,019
2025     36,317  41,086
~~~
</details>

2023 and 2024 agree; 2025's documents give 36,317 units, 4,769 fewer than the tables' 41,086, and nothing said so:
no error, only a smaller number.
<!-- #endregion -->

### Your part: which documents, why, and where a table would have stopped it

**(a)** Run and explain: which documents make 2025's difference? Complete the first cell, which counts, for each month
from October 2025, `l.quantity` and the rows; the second prints the type `read_json` gave `lines` (`DESCRIBE`,
Lesson 10).

```python
# for month, with_quantity, rows in con.sql("""
#     WITH items AS (
#         SELECT ordered_on, unnest(lines) AS l
#         FROM read_json('/tmp/orders_new.json')
#     )
#     SELECT month(ordered_on) AS month, count(____), count(*)
#     FROM items
#     WHERE year(ordered_on) = 2025 AND month(ordered_on) >= 10
#     GROUP BY month
#     ORDER BY month""").fetchall():
#     print(month, with_quantity, rows)
```

```python
# for column in con.sql("""
#     DESCRIBE SELECT lines
#     FROM read_json('/tmp/orders_new.json')""").fetchall():
#     print(column[0], column[1])
```

**(b)** Ask for both names, `sum(coalesce(l.quantity, l.qty))` (Lesson 12's `coalesce`): what does DuckDB answer, and
why? A refused statement would stop the notebook, so the cell catches DuckDB's error and prints its first line. Then
find December's first document: the file is in date order (Step 1's `COPY` sorted by `ordered_on`), so it is
`count(*) + 1` of the documents before 2025-12-01.

```python
# try:
#     con.sql("""
#         WITH items AS (
#             SELECT ordered_on, unnest(lines) AS l
#             FROM read_json('/tmp/orders_new.json')
#         )
#         SELECT sum(coalesce(l.quantity, l.____)) AS units
#         FROM items
#         WHERE year(ordered_on) = 2025""")
# except duckdb.Error as error:
#     print(str(error).splitlines()[0])
# print(con.sql("""
#     SELECT count(*) + 1
#     FROM read_json('/tmp/orders_new.json')
#     WHERE ordered_on < ____""").fetchone())
```

**(c)** Read every document: run the cell first with `l.quantity` alone in place of the `coalesce`, then as written.
2025's units each time, and why?

```python
# print(con.sql("""
#     WITH items AS (
#         SELECT ordered_on, unnest(lines) AS l
#         FROM read_json('/tmp/orders_new.json', sample_size = -1)
#     )
#     SELECT sum(coalesce(l.quantity, l.qty)) AS units
#     FROM items
#     WHERE year(ordered_on) = 2025""").fetchone())
```

**(d)** A table checks at the write. Create
`lines(order_id INTEGER NOT NULL, product VARCHAR NOT NULL, quantity INTEGER NOT NULL)` and fill it from the new file
(read as `read_json` guesses it). What happens, and when would the app have learned of its rename?

```python
# con.sql("""
#     CREATE TABLE lines (order_id INTEGER NOT NULL,
#                         product VARCHAR NOT NULL,
#                         quantity INTEGER NOT NULL)""")
# try:
#     con.sql("""
#         INSERT INTO lines
#         WITH items AS (
#             SELECT order_id, unnest(lines) AS l
#             FROM read_json('/tmp/orders_new.json')
#         )
#         SELECT order_id, l.product, l.____
#         FROM items""")
# except duckdb.Error as error:
#     print(str(error).splitlines()[0])
# print(con.sql("SELECT count(*) FROM lines").fetchone())
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
for month, with_quantity, rows in con.sql("""
    WITH items AS (
        SELECT ordered_on, unnest(lines) AS l
        FROM read_json('/tmp/orders_new.json')
    )
    SELECT month(ordered_on) AS month, count(l.quantity), count(*)
    FROM items
    WHERE year(ordered_on) = 2025 AND month(ordered_on) >= 10
    GROUP BY month
    ORDER BY month""").fetchall():
    print(month, with_quantity, rows)
for column in con.sql("""
    DESCRIBE SELECT lines
    FROM read_json('/tmp/orders_new.json')""").fetchall():
    print(column[0], column[1])
~~~

~~~text
10 1449 1449
11 1705 1705
12 0 2587
lines STRUCT(product VARCHAR, category VARCHAR, quantity BIGINT, price_paid DOUBLE)[]
~~~

December's 2,587 lines: all of them read `quantity` as `NULL`, and `count(l.quantity)` and `sum` skip a `NULL`.
`read_json` guessed the schema from the file's first 20,480 documents, which hold `quantity` and no `qty`: the type of
`lines` is a list of structs with `quantity` and no `qty`. A December element lacks `quantity`, so it reads `NULL` there,
and its `qty` is not read at all.

**(b)**

~~~python
try:
    con.sql("""
        WITH items AS (
            SELECT ordered_on, unnest(lines) AS l
            FROM read_json('/tmp/orders_new.json')
        )
        SELECT sum(coalesce(l.quantity, l.qty)) AS units
        FROM items
        WHERE year(ordered_on) = 2025""")
except duckdb.Error as error:
    print(str(error).splitlines()[0])
print(con.sql("""
    SELECT count(*) + 1
    FROM read_json('/tmp/orders_new.json')
    WHERE ordered_on < '2025-12-01'""").fetchone())
~~~

~~~text
Binder Error: Could not find key "qty" in struct
(24307,)
~~~

The statement is refused: `qty` is not in the guessed schema, so there is no field `qty` to ask for. December's first
document is document 24,307, past the 20,480 of the sample: the guess never saw a `qty`.

**(c)**

~~~python
print(con.sql("""
    WITH items AS (
        SELECT ordered_on, unnest(lines) AS l
        FROM read_json('/tmp/orders_new.json', sample_size = -1)
    )
    SELECT sum(l.quantity) AS units
    FROM items
    WHERE year(ordered_on) = 2025""").fetchone())
print(con.sql("""
    WITH items AS (
        SELECT ordered_on, unnest(lines) AS l
        FROM read_json('/tmp/orders_new.json', sample_size = -1)
    )
    SELECT sum(coalesce(l.quantity, l.qty)) AS units
    FROM items
    WHERE year(ordered_on) = 2025""").fetchone())
~~~

~~~text
(36317,)
(41086,)
~~~

36,317 first: reading every document puts `qty` in the schema beside `quantity`, but `l.quantity` still skips
December, whose elements have no `quantity`. 41,086, the tables' total, once the query names both: reading all of the
file alone fixes no rename; the reader has to know of it.

**(d)**

~~~python
con.sql("""
    CREATE TABLE lines (order_id INTEGER NOT NULL,
                        product VARCHAR NOT NULL,
                        quantity INTEGER NOT NULL)""")
try:
    con.sql("""
        INSERT INTO lines
        WITH items AS (
            SELECT order_id, unnest(lines) AS l
            FROM read_json('/tmp/orders_new.json')
        )
        SELECT order_id, l.product, l.quantity
        FROM items""")
except duckdb.Error as error:
    print(str(error).splitlines()[0])
print(con.sql("SELECT count(*) FROM lines").fetchone())
~~~

~~~text
Constraint Error: NOT NULL constraint failed: lines.quantity
(0,)
~~~

The table refuses the statement, and none of its rows is written: `lines` still has 0 rows. With a table, the app
would have learned at its first write in December, the day of the rename, not at the end of the year from a total
that came out low.
</details>
<!-- #endregion -->

## Your Turn

Each exercise reads the files that Steps 1 to 5 wrote: run them first. Neither exercise needs the other.

### Exercise 1: A customer's orders in her document?

A colleague proposes one document per customer, with all her orders in it. Answer from `/tmp/orders.json` and the
tables.

**(a)** Of the customers (not the guests), find the one with the most orders: her `customer_id`, her orders and her
lines. Then her orders so far at the end of 2023, of 2024 and of 2025; the customers with no order at all; and the
shop's orders in each year.

**(b)** Delivery reads one order at a time; the account page shows a customer's last five orders. Choose one: every
order in her document; `customer_id` in each order, as in Step 1; or that, and a copy of her last five orders in her
document. Justify your choice with (a).

**(c)** A school's reading lists: a few books for each class, read only with the class. The same choice, for the books
in a class's document.

**Hint:** group the documents by `customer_id`, and look at the first row before you trust it.

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** Grouped by `customer_id` alone, the first row is not a customer:

~~~python
for customer_id, documents, n_lines in con.sql("""
    SELECT customer_id, count(*) AS documents, sum(len(lines)) AS n_lines
    FROM read_json('/tmp/orders.json')
    GROUP BY customer_id
    ORDER BY documents DESC, customer_id
    LIMIT 2""").fetchall():
    print(customer_id, documents, n_lines)
~~~

~~~text
None 1574 3419
159 61 125
~~~

The `NULL` group holds the 1,574 guests' orders: Lesson 12's group of no customer, not a customer. Leave it out:

~~~python
for customer_id, documents, n_lines in con.sql("""
    SELECT customer_id, count(*) AS documents, sum(len(lines)) AS n_lines
    FROM read_json('/tmp/orders.json')
    WHERE customer_id IS NOT NULL
    GROUP BY customer_id
    ORDER BY documents DESC, customer_id
    LIMIT 2""").fetchall():
    print(customer_id, documents, n_lines)
for year, documents in con.sql("""
    SELECT year(ordered_on) AS year, count(*) AS documents
    FROM read_json('/tmp/orders.json')
    WHERE customer_id = 159
    GROUP BY year
    ORDER BY year""").fetchall():
    print(year, documents)
print(con.sql("""
    SELECT count(*)
    FROM customers AS c
    LEFT JOIN orders AS o ON o.customer_id = c.customer_id
    WHERE o.order_id IS NULL""").fetchone())
for year, documents in con.sql("""
    SELECT year(ordered_on) AS year, count(*) AS documents
    FROM read_json('/tmp/orders.json')
    GROUP BY year
    ORDER BY year""").fetchall():
    print(year, documents)
~~~

~~~text
159 61 125
452 58 137
2023 30
2024 15
2025 16
(558,)
2023 7000
2024 8500
2025 10000
~~~

Customer 159, with 61 orders and 125 lines; the next has 58, so there is no tie. Her orders so far: 30 at the end of
2023, 45 at the end of 2024, 61 at the end of 2025. 558 customers have no order. The shop's orders: 7,000 in 2023,
8,500 in 2024, 10,000 in 2025.

**(b)** `customer_id` in each order, as in Step 1, with at most the copy of her last five. Her array of every order
only grows: from 30 to 61 in two years, and with no end while she buys. And delivery reads an order alone, so it would
read her whole document for one order. Each order, with her key, is read on its own and stays the size of one order.
The copy of five is bounded, and the account page reads it with her document; but it is a copy, to rewrite at each new
order, and the page could as well ask for her five most recent orders by `customer_id`.

**(c)** Embed: a class's few books are bounded, owned by the class's list, and read together with the class.
</details>
<!-- #endregion -->

### Exercise 2: Lesson 1's file as documents

Lesson 1 saved the USGS catalog of 2020's earthquakes in Puerto Rico's region as a GeoJSON file. The cell below sets
`GEO`, the file's path: the course's copy, or, on Colab, a copy downloaded to `/tmp`, as in Lesson 14's Setup.

```python
GEO = Path("../u01_relational/data/quakes_2020.geojson")  # the course's folder
if not GEO.exists():                                      # on Colab: the site
    reply = requests.get(
        "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u01_relational/data/quakes_2020.geojson", timeout=60)
    reply.raise_for_status()
    GEO = Path("/tmp/quakes_2020.geojson")
    GEO.write_bytes(reply.content)
```

Write each query with `read_json('{GEO}')` inside an f-string.

**(a)** How many rows does `read_json` of the file give, and what is `len(features)`? Why?

**(b)** In a CTE `f`, `unnest(features) AS e`: the three strongest earthquakes, with `e.id`, `e.properties.mag` and the
depth, `e.geometry.coordinates[3]` (GeoJSON's order: longitude, latitude, depth in km); ties broken by `e.id`.

**(c)** How many features have `felt` null, of how many? Then create
`quakes(id VARCHAR PRIMARY KEY, mag DOUBLE NOT NULL, felt INTEGER NOT NULL)` and fill it from all the features. What
happens, and is `NOT NULL` right for `felt`?

```python
# TODO: your code here
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
print(con.sql(f"""
    SELECT count(*), sum(len(features))
    FROM read_json('{GEO}')""").fetchone())
~~~

~~~text
(1, 7088)
~~~

One row: the file is one document, a FeatureCollection, and its array `features` holds the 7,088 earthquakes. A
document is a row, whatever it holds inside.

**(b)**

~~~python
for id_, mag, depth in con.sql(f"""
    WITH f AS (
        SELECT unnest(features) AS e
        FROM read_json('{GEO}')
    )
    SELECT e.id, e.properties.mag AS mag, e.geometry.coordinates[3] AS depth
    FROM f
    ORDER BY mag DESC, e.id
    LIMIT 3""").fetchall():
    print(id_, mag, depth)
~~~

~~~text
pr2020007007 6.4 6.0
pr2020011010 5.9 5.0
pr2020006006 5.8 6.0
~~~

The magnitude 6.4 first, then 5.9 and 5.8. The depth is the third coordinate, position 3 counted from 1.

**(c)**

~~~python
print(con.sql(f"""
    WITH f AS (
        SELECT unnest(features) AS e
        FROM read_json('{GEO}')
    )
    SELECT count(*) - count(e.properties.felt), count(*)
    FROM f""").fetchone())
con.sql("""
    CREATE TABLE quakes (id VARCHAR PRIMARY KEY,
                         mag DOUBLE NOT NULL,
                         felt INTEGER NOT NULL)""")
try:
    con.sql(f"""
        INSERT INTO quakes
        WITH f AS (
            SELECT unnest(features) AS e
            FROM read_json('{GEO}')
        )
        SELECT e.id, e.properties.mag, e.properties.felt
        FROM f""")
except duckdb.Error as error:
    print(str(error).splitlines()[0])
print(con.sql("SELECT count(*) FROM quakes").fetchone())
~~~

~~~text
(5445, 7088)
Constraint Error: NOT NULL constraint failed: quakes.felt
(0,)
~~~

5,445 of the 7,088 features have `felt` null. The file holds them all; the table refuses the statement at the write,
and `quakes` keeps no row. A null `felt` means that nobody reported feeling the earthquake (Lesson 14): it is the data,
not an error, so `NOT NULL` is wrong for `felt`; it is right for `id` and `mag`.
</details>
<!-- #endregion -->

## Summary

- A document is one JSON object: an order's plain fields, and its lines as an array of embedded documents. In DuckDB,
  `list({...} ORDER BY ...)` with `GROUP BY` builds one for each order, and `COPY ... TO 'file.json'` writes them one
  a line (Step 1).
- `read_json` reads the documents as rows; `s.field` reads a field, `l[i]` an element by its position, counted from 1,
  and `len(l)` the number of elements; a position with no element gives `NULL` (Step 2).
- `unnest` in a CTE turns each element into a row, the rows of the tables' join: the documents gave the same units and
  revenue as the tables (Step 3).
- A product's name embedded in each order is a copy in every document that holds it: 216 documents for one rename of
  Gel pen. The price paid is no copy, but a value of its day (Step 4).
- Schema-on-read: the file accepted the rename, and `read_json`'s guess read December's quantities as `NULL`, with no
  error. Schema-on-write: the table `lines` refused the same rows at the write (Step 5).
- Embed what is bounded, owned and read together; reference what is shared, changing or growing without bound
  (Exercise 1).
- Lesson 19 keeps such documents in a database built for them.
