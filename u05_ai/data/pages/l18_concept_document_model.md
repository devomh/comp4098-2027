# Lesson 18: Documents and Nested JSON in DuckDB: Embed, Reference, Schema-on-Read

## Learning objectives

By the end of this lesson you will be able to:

- **Model** a one-to-many relationship as documents: (a) write by hand a parent's JSON document from its rows, its children as an array of embedded documents; (b) build such documents from tables in DuckDB, with `list({...} ORDER BY ...)` grouped by the parent's key, and predict how many documents and how many elements it gives. *(Apply)*
- **Query** nested documents in DuckDB: (a) read a field of an embedded document, an array's element by its position counted from 1, and the array's length; (b) turn an array's elements into rows with `unnest`, then filter, group and count them, and get what the tables' join would give. *(Apply)*
- **Explain** schema-on-write and schema-on-read by where a field that is missing, renamed or of another type is caught: at the write, by a table's definition, which converts each value to its column's type once or refuses the row (a missing value under `NOT NULL`, a text that is no number); or by the reader, where it reads as `NULL`, is left out of the guessed schema, or is typed `JSON`; and diagnose a wrong or refused answer by it. *(Analyze)*
- **Choose** to embed or to reference each entity related to a document, and documents or tables for a job, and justify the choice by how the data is read and written: read together, owned by one document and bounded; or shared and changing (each embedded copy to update), or growing without bound. *(Evaluate)*

> **Where this sits:** the second lesson of Module 3. Lesson 17 kept one database on three servers; this lesson looks at what such a database stores, documents, and reads them in DuckDB. Lesson 19 stores them in MongoDB.

> **Practice:** Lab --- Documents and nested JSON in DuckDB · · Exercises with solutions

> **In class and afterwards.** Start the lab's Setup at the class's opening: it reads the shop's tables in a few seconds. The class goes through Why this matters and sections 1 to 4, with the lab's Steps 1 to 5. Before each quoted Step, a line asks you to run it, and says whether to predict its (a) first. This page quotes whole the cells it needs. For afterwards: **Three more things**, the common errors and the frequent question; the lab's two exercises; and the exercise page.

Lesson 17 kept copies of one database on three servers and asked what a read answers when they disagree; this lesson asks what such a database keeps in each record, when the record is a whole JSON object rather than a row.

## Why this matters

**One order, one read; one name, many copies.** In the shop's tables, an order with its lines and its products' names is a chain of joins: `orders` to `order_items` to `products` (Lesson 6). Lesson 1 read JSON from a web API and flattened it into rows; here the JSON object itself is what is stored. Stored as one document, an order with its lines is one read. But there is a price:

**"In the shop's tables the name Acrylic paint is written once. Stored as documents, one an order, it is written in thousands."** In Step 4 of the lab, 4,626 documents hold the name Acrylic paint, and 1 row of `products` holds it.

So what goes inside the document, and what is a key to something outside it? How is a value read deep inside a document? And who notices when a document comes with a field spelled differently? Section 1 builds documents from tables, section 2 reads inside them, section 3 decides what to embed, and section 4 asks who checks a document's shape.

## 1. An order as one document

### A document

A **document** is one JSON object stored and read as a unit. It is a set of **fields**, each a name and a value. A value is a string, a number, `true` or `false`, `null`, an **embedded document** (an object inside the document) or an **array** (values in order, often embedded documents). Lesson 1 met objects and called an array a list. Each document names its own fields, so two documents of one file may have different fields.

Here are four orders of a small shop as documents, the file `toy_orders.json`. The file holds one document a line; here each is laid out over a few lines so it can be read.

``` json
{"order_id": 1, "ordered_on": "2025-08-04",
 "customer": {"customer_id": 1, "name": "Rosa Medina", "town": "Humacao"},
 "lines": [{"product": "Gel pen", "quantity": 3, "price_paid": 2.75},
           {"product": "Notebook", "quantity": 2, "price_paid": 3.99}]}
{"order_id": 2, "ordered_on": "2025-08-04",
 "lines": [{"product": "Gel pen", "quantity": 10, "price_paid": 2.75}]}
{"order_id": 3, "ordered_on": "2025-08-05",
 "customer": {"customer_id": 2, "name": "Pedro Colon", "town": "Caguas"},
 "lines": [{"product": "Notebook", "quantity": 1, "price_paid": 4.25},
           {"product": "Gel pen", "quantity": 2, "price_paid": 2.75},
           {"product": "Backpack", "quantity": 1, "price_paid": 39.99}]}
{"order_id": 4, "ordered_on": "2025-08-09",
 "customer": {"customer_id": 1, "name": "Rosa Medina", "town": "Humacao"},
 "lines": []}
```

Order 1 names its parts. `order_id` and `ordered_on` are fields with a number and a string. `customer` is an embedded document, with fields of its own, `customer_id` among them. `lines` is an array, and each of its elements is an embedded document: one line of the order. The four documents do not all have the same fields: order 2, a guest's, has no `customer` field, and order 4, cancelled, has `"lines": []`, an empty array.

### From rows to a document

The same four orders, as tables:

`customers`

| customer_id | name        | town    |
|-------------|-------------|---------|
| 1           | Rosa Medina | Humacao |
| 2           | Pedro Colon | Caguas  |

`products` (today's prices)

| product_id | name     | price |
|------------|----------|-------|
| 1          | Gel pen  | 2.75  |
| 2          | Notebook | 4.25  |
| 3          | Backpack | 39.99 |

`orders`

| order_id | customer_id | ordered_on |
|----------|-------------|------------|
| 1        | 1           | 2025-08-04 |
| 2        | NULL        | 2025-08-04 |
| 3        | 2           | 2025-08-05 |
| 4        | 1           | 2025-08-09 |

`order_items`

| order_id | line | product_id | quantity | price_paid |
|----------|------|------------|----------|------------|
| 1        | 1    | 1          | 3        | 2.75       |
| 1        | 2    | 2          | 2        | 3.99       |
| 2        | 1    | 1          | 10       | 2.75       |
| 3        | 1    | 2          | 1        | 4.25       |
| 3        | 2    | 1          | 2        | 2.75       |
| 3        | 3    | 3          | 1        | 39.99      |

`order_items` is the many side of a one-to-many relationship: its `order_id` is a foreign key to `orders` (Lesson 4). In a document, that relationship is nested: an order's rows in `order_items` become the array `lines` of its document, an embedded document for each row. The embedded document leaves `order_id` out: its place, inside order 1's document, says whose line it is.

DuckDB builds the array with `list`, an aggregate like `sum` (Lesson 12): for each group of rows it collects one value a row, in the order its `ORDER BY` gives. Braces make the value an embedded document, `{'name': value, ...}`. In general:

``` sql
SELECT key, list({'f': x, ...} ORDER BY ...) AS a
FROM parent JOIN child ON ...
GROUP BY key
```

On the toy, grouped by the order's key, with each product's name read from `products`:

``` sql
SELECT o.order_id,
       list({'product': p.name, 'quantity': i.quantity,
             'price_paid': i.price_paid} ORDER BY i.line) AS lines
FROM orders AS o
JOIN order_items AS i ON i.order_id = o.order_id
JOIN products AS p ON p.product_id = i.product_id
GROUP BY o.order_id
```

Trace order 1. Its two rows of `order_items` form one group. Line 1 has product 1, which `products` names Gel pen, quantity 3 and price paid 2.75; line 2 has product 2, Notebook, 2 at 3.99. `list` makes each row an embedded document and puts them in the order of `line`. `COPY (query) TO 'file.json'` writes a query's rows to a file, one document a line:

``` sql
COPY (SELECT o.order_id,
             list({'product': p.name, 'quantity': i.quantity,
                   'price_paid': i.price_paid} ORDER BY i.line) AS lines
      FROM orders AS o
      JOIN order_items AS i ON i.order_id = o.order_id
      JOIN products AS p ON p.product_id = i.product_id
      GROUP BY o.order_id
      ORDER BY o.order_id) TO 'built.json'
```

The file `built.json`:

``` json
{"order_id": 1,
 "lines": [{"product": "Gel pen", "quantity": 3, "price_paid": 2.75},
           {"product": "Notebook", "quantity": 2, "price_paid": 3.99}]}
{"order_id": 2,
 "lines": [{"product": "Gel pen", "quantity": 10, "price_paid": 2.75}]}
{"order_id": 3,
 "lines": [{"product": "Notebook", "quantity": 1, "price_paid": 4.25},
           {"product": "Gel pen", "quantity": 2, "price_paid": 2.75},
           {"product": "Backpack", "quantity": 1, "price_paid": 39.99}]}
```

These are the same lines as in `toy_orders.json`. There are three documents, not four: order 4 has no row in `order_items`, so the inner join drops it, it forms no group, and it gets no document. So predict the count before you run such a query: one document for each order that has a line, and one element for each row of `order_items`, here 3 documents and 6 elements. (A `LEFT JOIN` would keep order 4, but not with an empty array: see Common errors.)

Run Step 1 of the lab now; predict its (a) first. It builds the shop's orders as documents, one an order, and writes them to a file:

``` python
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

``` text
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
```

The file holds 25,500 documents, one a line, and 55,846 lines of orders inside them. Order 1's document holds its four lines, each with the product's name and category copied in. The customer is not embedded: the document keeps `customer_id`, a key, and section 3 says why.

## 2. Reading inside a document

### Inside a document: fields and positions

`read_json('file.json')` reads a file of documents as rows: one row a document, a document's fields as columns. A field that some documents have and others lack is still a column, and it reads `NULL` in a document that lacks it (section 4 says which documents the reader looks at). DuckDB gives an embedded document the type `STRUCT`, and an array the type `LIST`, written as the element's type followed by `[]`. `DESCRIBE` shows them (Lesson 10):

``` sql
DESCRIBE SELECT * FROM read_json('toy_orders.json')
```

| column_name | column_type |
|----|----|
| order_id | BIGINT |
| ordered_on | DATE |
| customer | `STRUCT(customer_id BIGINT, "name" VARCHAR, town VARCHAR)` |
| lines | `STRUCT(product VARCHAR, quantity BIGINT, price_paid DOUBLE)[]` |

(Only `DESCRIBE`'s first two columns are shown.) Three ways read inside:

- `s.field` reads a field of an embedded document: `customer.town`;
- `l[i]` reads the element at position `i` of an array, **counted from 1** (Python counts from 0), and gives `NULL` at 0 or past the last element;
- `len(l)` gives the number of elements, 0 for an empty array.

They compose: `lines[1].product` is the product of the first line, and `lines[len(lines)].product` that of the last.

``` sql
SELECT order_id, customer.town, len(lines) AS n_lines,
       lines[1].product AS first_product,
       lines[len(lines)].product AS last_product,
       lines[0] AS line_0
FROM read_json('toy_orders.json')
ORDER BY order_id
```

| order_id | town    | n_lines | first_product | last_product | line_0 |
|----------|---------|---------|---------------|--------------|--------|
| 1        | Humacao | 2       | Gel pen       | Notebook     | NULL   |
| 2        | NULL    | 1       | Gel pen       | Gel pen      | NULL   |
| 3        | Caguas  | 3       | Notebook      | Backpack     | NULL   |
| 4        | Humacao | 0       | NULL          | NULL         | NULL   |

Trace it. Order 1 has 2 lines: `lines[1]` is Gel pen and `lines[2]`, the last, is Notebook. Order 2, the guest's, has no `customer` field, so its town is `NULL`. Order 3's last line is its third, Backpack. Order 4's array is empty: `len` gives 0, and every position reads `NULL`. The column `line_0` is `NULL` on every row: there is no position 0, since DuckDB counts from 1.

Run Step 2 of the lab now; predict its (a), then check it.

``` python
longest = con.sql("""
    SELECT order_id, len(lines) AS n_lines,
           lines[1].product AS first_product
    FROM read_json('/tmp/orders.json')
    ORDER BY n_lines DESC, order_id
    LIMIT 3""").fetchall()
for order_id, n_lines, first_product in longest:
    print(f"{order_id:6}  {n_lines}  {first_product}")
```

``` text
    61  5  Copy paper
    95  5  Binder
   115  5  Acrylic paint
```

The three rows come in the order of `n_lines`, then `order_id`: orders 61, 95 and 115 hold 5 lines each, and `lines[1].product` names the first product of each.

### An array as rows: unnest

`unnest(l)` in a `SELECT` gives a row for each element of the array, and repeats the row's other columns. So the orders' documents, unnested, give the rows of the join of orders with their lines. To filter or group the elements, unnest in a CTE first (Lesson 14), then read the element's fields. In one query, the `WHERE` and the `GROUP BY` cannot reach the elements that `unnest` makes in the `SELECT`: DuckDB refuses `unnest` inside them. In a CTE, each element is a row of its own, which the outer query filters and groups as any other:

``` sql
WITH items AS (SELECT order_id, unnest(lines) AS l
               FROM read_json('toy_orders.json'))
SELECT order_id, l.product, l.quantity
FROM items
ORDER BY order_id, l.product
```

| order_id | product  | quantity |
|----------|----------|----------|
| 1        | Gel pen  | 3        |
| 1        | Notebook | 2        |
| 2        | Gel pen  | 10       |
| 3        | Backpack | 1        |
| 3        | Gel pen  | 2        |
| 3        | Notebook | 1        |

Order 1's two elements give two rows, each with `order_id` 1 repeated; order 3's three give three. Order 4 is gone: its array is empty, so it gives no row, as an inner join drops a row with no partner (Lesson 11). The same holds for a document whose array is `NULL`.

Grouped by product, the elements give each product's units and the number of documents that hold it:

``` sql
WITH items AS (SELECT order_id, unnest(lines) AS l
               FROM read_json('toy_orders.json'))
SELECT l.product, sum(l.quantity) AS units,
       count(DISTINCT order_id) AS documents
FROM items
GROUP BY l.product
ORDER BY units DESC
```

| product  | units | documents |
|----------|-------|-----------|
| Gel pen  | 15    | 3         |
| Notebook | 3     | 2         |
| Backpack | 1     | 1         |

Gel pen is in orders 1, 2 and 3: $3 + 10 + 2 = 15$ units in 3 documents. This is the control: the tables give the same rows, from `order_items` joined to `products` and grouped by name.

``` sql
SELECT p.name AS product, sum(i.quantity) AS units,
       count(DISTINCT i.order_id) AS documents
FROM order_items AS i
JOIN products AS p ON p.product_id = i.product_id
GROUP BY p.name
ORDER BY units DESC
```

Count with care after `unnest`. The toy has 4 documents; `unnest` gives 6 rows, one a line; and `count(DISTINCT order_id)` over those rows gives 3, the documents that have a line. A row after `unnest` is a line, not a document: this is Lesson 11's fan-out, and documents are counted with `DISTINCT`.

Run Step 3 of the lab now; predict its (a), then check it.

``` python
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

``` text
category           documents  tables
Pens and pencils      14,162  14,162
Paint                 13,319  13,319
Sketchbooks           13,286  13,286
Paper                 13,031  13,031
```

For each of the four categories with the most units, the documents' answer equals the tables'. The documents hold every line of `order_items`, and `unnest` gives them back as rows.

## 3. Embed or reference

### What a document copies

To **embed** is to store a related entity's data inside the document; to **reference** is to store its key, which a reader joins to get the rest. What a document embeds from an entity that many documents share is a copy, one in each document that holds it (Lesson 5), and a change must reach all of them, as with Lesson 6's denormalization.

In the toy, the name Gel pen is in 3 documents (orders 1, 2 and 3), and Rosa Medina's name and town are in 2 (orders 1 and 4). In the tables, each is one row: one of `products`, one of `customers`. If Rosa moves, the tables change one row; the documents need two changes, and a program that changes one of them leaves a document with the old town. That is Lesson 5's update anomaly (Lesson 5).

A value recorded with the event is no copy. The Notebook's `price_paid` is 3.99 in order 1 and 4.25 in order 3, and `products.price` is 4.25 today. Order 1's 3.99 is the price of its day (Lesson 6): it is right as it is, and stays as it is when the price changes.

Run Step 4 of the lab now. It counts, for the shop's products named in the most documents, the documents and the rows of `products` that hold each name:

``` python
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

``` text
product              documents  rows of products
Acrylic paint            4,626  1
Copy paper               3,625  1
Sketchbook, premium      2,880  1
```

The name Acrylic paint is in 4,626 documents and in 1 row of `products`. Renaming the product changes one row of the tables, and 4,626 documents: that is the price of copying the product's name.

### Embed or reference

Choose by how the data is read and written. Embed what belongs to one document, is read with it and stays bounded. Reference what many documents share and that changes, what grows without bound, or what is read on its own.

| Entity | Read with the order? | Shared, changing? | Bounded? | Choice |
|----|----|----|----|----|
| an order's lines | yes | no: each belongs to its order | yes, a few | embed |
| the product's name | yes | shared, rarely changed | one name | embed a copy, and count the copies (Step 4); or reference `product_id` and join |
| the customer | no: read alone, on her own page | shared by her orders; her town changes | one customer | reference: `customer_id` |
| a customer's orders, in her document | no: each order is read on its own | her own; it changes with each order | no: one more with each order | reference |

The lab's documents reference the customer by `customer_id`; the toy embeds her, to show the copies. Exercise 1 of the lab tries the last row.

Documents fit an object that is read and written whole, and whose shape may vary from one to the next. Tables fit facts that many rows share and that are asked about in many ways, with rules checked at each write. So Lesson 1's table "Which system for which job" gains a row: an order stored and read whole, its shape varying, goes to documents (Lessons 18 to 20).

## 4. Who checks a document's shape

### Schema on write, schema on read

Run Step 5 of the lab now. It rewrites some of the shop's documents as a new version of an app would; this section and the next say what that does.

**Schema-on-write**: a table's definition, its types and constraints (Lesson 7), is checked when a row is written. Each value is converted to its column's type, once: the text `'2'` written to an `INTEGER` column is stored as the number 2. A statement with a row that breaks the definition, a `NULL` under `NOT NULL` or a text that is no number, is refused. **Schema-on-read**: a file of documents accepts any document, and the reader decides what its fields are and of what type.

The toy's order 5 comes from the app's new version, which writes `qty` for `quantity`:

``` json
{"order_id": 5, "ordered_on": "2025-09-01",
 "customer": {"customer_id": 2, "name": "Pedro Colon", "town": "Caguas"},
 "lines": [{"product": "Gel pen", "qty": 4, "price_paid": 2.75}]}
```

The file took it. Read with the other four, from `toy_orders5.json`, `lines` has the type `STRUCT(product VARCHAR, quantity BIGINT, price_paid DOUBLE, qty BIGINT)[]`: both names, each a field of every element. The units query of section 2, on that file:

``` sql
WITH items AS (SELECT order_id, unnest(lines) AS l
               FROM read_json('toy_orders5.json'))
SELECT l.product, sum(l.quantity) AS units,
       count(DISTINCT order_id) AS documents
FROM items
GROUP BY l.product
ORDER BY units DESC
```

| product  | units | documents |
|----------|-------|-----------|
| Gel pen  | 15    | 4         |
| Notebook | 3     | 2         |
| Backpack | 1     | 1         |

Gel pen's documents are one more, 4, and its units the same, 15: order 5's line has no `quantity`, so `l.quantity` reads `NULL` there, and `sum` skips it (Lesson 12). Four gel pens are missing from the answer, and no error says so. Counting the field against the rows shows it:

``` sql
WITH items AS (SELECT unnest(lines) AS l FROM read_json('toy_orders5.json'))
SELECT count(l.quantity), count(*)
FROM items
```

| count(l.quantity) | count(\*) |
|-------------------|-----------|
| 6                 | 7         |

Seven lines, and only six with a `quantity`. Now load the same lines into a table whose definition says that every line has a quantity:

``` sql
CREATE TABLE lines (order_id INTEGER NOT NULL, product VARCHAR NOT NULL,
                    quantity INTEGER NOT NULL);
INSERT INTO lines
SELECT order_id, l.product, l.quantity
FROM (SELECT order_id, unnest(lines) AS l FROM read_json('toy_orders5.json'))
```

    Constraint Error: NOT NULL constraint failed: lines.quantity

The table refuses it at the write, and nothing is loaded: the `INSERT` is one statement, and it is refused whole. The table's definition caught at the write what the file of documents left for a reader to find.

### The reader's guess

A reader of a JSON file must decide its schema, and `read_json` guesses it from a sample: the file's first documents, 20,480 of them by default, as `read_csv` guesses a CSV file's types (Lesson 10). A field that the sample holds reads `NULL` in a document that lacks it. A field that only later documents hold is not in the guess at all, and asking for it is refused.

The toy's five documents are fewer than the default sample, so the reading above saw all five, and `qty` with them. Make the sample the first four documents only:

``` sql
DESCRIBE SELECT * FROM read_json('toy_orders5.json', sample_size = 4)
```

Its row for `lines`:

| column_name | column_type |
|----|----|
| lines | `STRUCT(product VARCHAR, quantity BIGINT, price_paid DOUBLE)[]` |

No `qty`: the guess never saw it. Asking for it,

``` sql
WITH items AS (SELECT unnest(lines) AS l
               FROM read_json('toy_orders5.json', sample_size = 4))
SELECT sum(l.qty) FROM items
```

is refused:

    Binder Error: Could not find key "qty" in struct

A field that no document has is refused the same way:

``` sql
SELECT customer.email FROM read_json('toy_orders.json')
```

    Binder Error: Could not find key "email" in struct

`read_json('file.json', sample_size = -1)` reads every document for its guess, so a new name enters it. That does not fix a rename: the guess then holds both names, as the reading of all five did above, and the query must still read both, `coalesce(l.quantity, l.qty)` (Lesson 12), which gives a line's quantity under whichever name it has. Before trusting a sum, check each field it reads: `count(x)` against `count(*)`, as above (Lesson 15).

The lab's Step 5 rewrites the shop's documents of December 2025 as the new version would, `qty` for `quantity`, and counts each year's units in the documents and in the tables:

``` python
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

``` text
year  documents  tables
2023     29,087  29,087
2024     35,019  35,019
2025     36,317  41,086
```

2023 and 2024 agree. 2025's units are short in the documents, 36,317 against the tables' 41,086, and no error was raised. Why the reader missed them, and the fix, are Step 5's to find.

## Three more things

1.  **Text where a number was.** The toy's order 6 writes its quantity as a text:

    ``` json
    {"order_id": 6, "ordered_on": "2025-09-02",
     "lines": [{"product": "Notebook", "quantity": "2", "price_paid": 4.25}]}
    ```

    Read with orders 1 to 4 from `toy_orders6.json`, the field `quantity` holds numbers in some documents and a text in one, and the guess makes it `JSON`, a type that keeps the value as it was written. `sum` refuses it:

    ``` sql
    WITH items AS (SELECT unnest(lines) AS l FROM read_json('toy_orders6.json'))
    SELECT sum(l.quantity) FROM items
    ```

    DuckDB answers: Binder Error: No function matches the given name and argument types 'sum(JSON)'. You might need to add explicit type casts. The cast reads every value as a number:

    ``` sql
    WITH items AS (SELECT unnest(lines) AS l FROM read_json('toy_orders6.json'))
    SELECT sum(CAST(l.quantity AS INTEGER)) AS units FROM items
    ```

    | units |
    |-------|
    | 21    |

    The 19 units of orders 1 to 4, and order 6's 2.

2.  **A document in a column, as text.** A column may hold a whole document as JSON text, and `->>` reads a value inside it by a path. Here `VALUES` lists the rows of a small table written in place, and `AS t(doc)` names it and its column:

    ``` sql
    SELECT doc ->> '$.customer.town' AS town
    FROM (VALUES ('{"order_id": 3, "customer": {"customer_id": 2,
                    "name": "Pedro Colon", "town": "Caguas"}}')) AS t(doc)
    ```

    | town   |
    |--------|
    | Caguas |

    These pages read files with `read_json` instead, which gives the fields their own columns and types.

3.  **MongoDB's documents.** MongoDB, Lesson 19's system, keeps documents in *collections*, in a binary form of JSON, BSON, at most 16 mebibytes each (its manual). By default the documents of a collection need not share fields or types; a collection may be given validation rules, and then it refuses a document that breaks them at the write ("Schema Validation", in Where to go deeper).

## Common errors

1.  **"Positions count from 0."** In DuckDB they count from 1: `lines[0]` is `NULL`, as the column `line_0` of section 2 shows on every row. The first element is `lines[1]`.

2.  **"`unnest` keeps every document."** A document with an empty array gives no row: the toy's 4 documents give 6 rows after `unnest`, and `count(DISTINCT order_id)` finds only 3. Order 4 is not there; count it from the documents themselves, before `unnest`.

3.  **"A `LEFT JOIN` gives an order with no line an empty array."** It gives an array of one element, whose fields are all `NULL`:

    ``` sql
    WITH docs AS (SELECT o.order_id,
                         list({'product': p.name, 'quantity': i.quantity,
                               'price_paid': i.price_paid} ORDER BY i.line) AS lines
                  FROM orders AS o
                  LEFT JOIN order_items AS i ON i.order_id = o.order_id
                  LEFT JOIN products AS p ON p.product_id = i.product_id
                  GROUP BY o.order_id)
    SELECT order_id, len(lines) AS n_lines, lines
    FROM docs
    WHERE order_id = 4
    ```

    | order_id | n_lines | lines |
    |----|----|----|
    | 4 | 1 | `[{'product': NULL, 'quantity': NULL, 'price_paid': NULL}]` |

    `len` counts that element as a line. Build with inner joins, as section 1 does, and an order with no line gets no document; with a `LEFT JOIN`, read the one element of `NULL`s as no line.

4.  **"An array's field reads every element's."** An array has no fields: `lines.product` is refused, Binder Error: Cannot extract field 'product' from expression "lines" because it is not a struct, union, map, or json. Take one element, `lines[1].product`, or unnest the array and read `l.product` on each row.

## A frequent question

**Document stores are called "schemaless". Do documents have no schema?** The schema is still there, in the programs that write and read the documents: the reader decides it, and DuckDB guesses it. What the word means is that the store does not check it. Section 4 read the toy's five documents through two guesses: from all five, `lines` held both `quantity` and `qty`; from the first four, only `quantity`, and asking for `qty` was refused. So ask a file of documents three questions before trusting a sum: which fields it has (`DESCRIBE`), of which types, and how many `NULL`s each has (`count(x)` against `count(*)`). MongoDB stores documents in collections, and it can check documents at the write if a collection is given rules (Lesson 19).

## Exercises

- In the lab, after its five steps, two tasks: *a customer's orders in her document?* (Exercise 1 of the lab), embed or reference on the shop's documents, and *Lesson 1's file as documents* (Exercise 2 of the lab), the earthquakes' GeoJSON file read whole.
- In the exercises with solutions:
  - *From rows to documents*: Exercise 1 of the exercise page, a student as a document, and Exercise 2 of the exercise page, building the documents in an SQL box.
  - *Reading inside documents*: Exercise 3 of the exercise page, inside the earthquakes, Exercise 4 of the exercise page, courses from the students' documents, and Exercise 5 of the exercise page, positions by hand.
  - *Schema on read*: Exercise 6 of the exercise page, a feed read on its own terms, and Exercise 7 of the exercise page, true or false.
  - *Embed or reference*: Exercise 8 of the exercise page, a recipe site.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Document, field, embedded document, array** | data kept as JSON objects | one JSON object stored and read as a unit; a value is a string, a number, `true` or `false`, `null`, an embedded document or an array; each document names its own fields |
| **A one-to-many relationship nested** | documents built from tables | an array in the parent's document, an embedded document a child row, its foreign key left out; `list({...} ORDER BY ...)` with `GROUP BY` the parent's key; `COPY (query) TO 'file.json'` |
| **read_json, STRUCT, LIST, position** | reading inside documents | `read_json('file.json')`, a row a document; `s.field`; `l[i]` counted from 1, `NULL` at 0 or past the end; `len(l)`, 0 for an empty array |
| **unnest** | an array's elements as rows | `unnest(l) AS x` in a CTE, then `x.field`; an empty or `NULL` array gives no row; count documents with `count(DISTINCT key)` |
| **Embed, reference** | an entity related to a document | embed what is read with the document, belongs to it and stays bounded, a copy in each document that holds it; reference what is shared and changes or grows, its key, and join; a value recorded with the event is no copy |
| **Documents or tables** | choosing a design | documents for an object read and written whole, its shape varying; tables for facts many rows share, asked in many ways, with rules checked at each write |
| **Schema-on-write, schema-on-read** | who checks a document's shape | a table converts each value or refuses the row at the write; `read_json` guesses from a sample, a missing field `NULL`, an unseen one refused, mixed types `JSON`; check `count(x)` against `count(*)` |

## Key points

- A one-to-many relationship nests as an array in the parent's document, an embedded document for each child row, its values as recorded (the price paid), its foreign key left out; `list({...} ORDER BY ...)` with `GROUP BY` the parent's key builds one document for each parent that has a child row (a `LEFT JOIN` gives the others one element of `NULL`s).
- `s.field` reads a field, `l[i]` an element counted from 1 (`NULL` at 0 or past the end), `len(l)` the number of elements; `unnest(l)` makes each element a row, as a join of the parent with its children would, and a document with an empty array gives no row.
- Schema-on-write checks a row when it is written: each value converted to its column's type, or the row refused if it breaks the table's definition; schema-on-read takes any document, and the reader guesses the schema, by default from the file's first documents: a field the guess holds reads `NULL` where a document lacks it, a field it never saw is not read, and an answer can come out wrong with no error.
- Embed what belongs to one document, is read with it and stays bounded; reference what many documents share and that changes, what grows without bound, or what is read alone: a shared fact, embedded, is a copy in each document that holds it.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **DuckDB 1.3's documentation:** Loading JSON, `read_json` and how it guesses a file's schema, `sample_size` among its options; Struct Data Type, the type of an embedded document; List Type, the type of an array and its positions; and Unnesting, `unnest` and its options.
- **MongoDB's manual,** for Lesson 19: Data Modeling, how documents are designed; Embedded Data Versus References, section 3's choice in MongoDB's words; and Schema Validation, the rules MongoDB can check at the write.
