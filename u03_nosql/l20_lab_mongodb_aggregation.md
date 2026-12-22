---
title: "Lab: Advanced Document Querying: Inside the Shop's Orders, Stage by Stage"
unit: "III"
lesson: 20
type: lab
runtime: colab
tags: [MongoDB, pymongo, dot notation, elemMatch, "null", exists, pipeline, unwind, group]
difficulty: intermediate
duration: "80 mins"
---

# Lab: Advanced Document Querying: Inside the Shop's Orders, Stage by Stage

**Goal:** ask questions inside the shop's orders, of their lines and of a field some orders lack, first with filters
and then with pipelines written stage by stage; check each answer against DuckDB's SQL on the same data, or against an answer already checked. This lab
goes with the concept page
[Advanced Document Querying: Inside the Shop's Orders, Stage by Stage](l20_concept_mongodb_aggregation.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. The Setup installs MongoDB, starts its server and loads the shop's orders as documents; Step 1 reaches into the lines with dot notation, Step 2 tells `null` from a field that is not there, Step 3 runs a first pipeline, Step 4 groups, and Step 5 moves a `$match` before and after `$unwind`; the two exercises of *Your Turn* ask questions of your own, then choose between two pipelines. In class: the Setup and Steps 1 to 5; afterwards: the two exercises of *Your Turn*. Each Step runs a given cell: predict its part (a) first, in a text cell, then run it, then write your part in a new cell.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u03_nosql/l20_lab_mongodb_aggregation.ipynb)

**Start here:** run the Setup first, at the start of class: it installs MongoDB, starts the server and loads the
shop's files in about a minute. Nothing in this lab changes the collection after the Setup; Step 5 uses a stage
Step 4 defines, so run the Steps in order. The server ends with the Colab session; to start over, run the Setup
again: it drops the database `shop`.

## Setup

The first cell is Lesson 19's install: MongoDB's server from its own package source, and pymongo, the client. The
second starts the server on this machine and connects to it, as in Lesson 19.

```python
KEY = "https://www.mongodb.org/static/pgp/server-8.0.asc"
GPG = "/usr/share/keyrings/mongodb-server-8.0.gpg"
REPO = "https://repo.mongodb.org/apt/ubuntu noble/mongodb-org/8.0 multiverse"
LIST = "/etc/apt/sources.list.d/mongodb-8.0.list"
!curl -fsSL {KEY} | gpg --dearmor --yes -o {GPG}
!echo "deb [ signed-by={GPG} ] {REPO}" > {LIST}
!apt-get update -qq > /dev/null 2>&1
!apt-get install -y -qq mongodb-org-server=8.0.40 > /dev/null 2>&1
%pip install -q pymongo==4.20.3
```

```python
import json
import subprocess
import time
from pathlib import Path

import duckdb
import requests
from pymongo import MongoClient

subprocess.run(["pkill", "-x", "mongod"])          # Setup run again: start over
time.sleep(2)
Path("/tmp/mongo").mkdir(exist_ok=True)
server = subprocess.Popen(
    ["mongod", "--dbpath", "/tmp/mongo", "--port", "27017",
     "--bind_ip", "localhost", "--logpath", "/tmp/mongo.log"],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)   # it writes its log
URI = "mongodb://localhost:27017"
client = MongoClient(URI, serverSelectionTimeoutMS=20000)
print("MongoDB", client.server_info()["version"], "answers at", URI)
client.drop_database("shop")                       # Setup run again: start over
orders = client.shop.orders
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
MongoDB 8.0.40 answers at mongodb://localhost:27017
~~~
</details>

The server answers, and the collection `shop.orders` is empty until the next cell fills it.
<!-- #endregion -->

The next cell reads Lesson 6's three files into DuckDB and makes the orders into Lesson 19's documents: one document
an order, `_id` the order's number, the date `ordered_on` as text, `customer_id`, and `lines`, an array with one
embedded document for each line (`product`, `category`, `quantity`, `price_paid`). DuckDB keeps the tables and one
more, `lines`: a row for each line, with its product and category, for the SQL beside each answer.

**A fiction, here:** the guests' orders (no customer) of 2025 lose the field `customer_id`, as an app that leaves out
an empty field would write them. The shop has 1,574 guests' orders: 968 of them, up to 2024, hold `null` in
`customer_id`, and 606, of 2025, have no `customer_id` at all. In DuckDB all 1,574 stay `NULL`.

```python
FOLDER = Path("../u01_relational/data/shop")        # in the course's folder
URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u01_relational/data/shop"     # on Colab: the course's site
con = duckdb.connect()                              # a database in memory
for name in ["products", "orders", "order_items"]:
    path = FOLDER / f"{name}.csv"
    if not path.exists():
        reply = requests.get(f"{URL}/{name}.csv", timeout=60)
        reply.raise_for_status()
        path = Path(f"/tmp/{name}.csv")
        path.write_bytes(reply.content)
    con.read_csv(str(path)).create(name)            # a table, its types guessed
con.sql("""
    CREATE TABLE lines AS                           -- a row a line, for SQL
    SELECT i.order_id, i.line, p.name AS product, p.category,
           i.quantity, i.price_paid
    FROM order_items AS i
    JOIN products AS p ON p.product_id = i.product_id""")
con.sql("""
    COPY (SELECT o.order_id, o.ordered_on, o.customer_id,
                 list({'product': l.product, 'category': l.category,
                       'quantity': l.quantity, 'price_paid': l.price_paid}
                      ORDER BY l.line) AS lines
          FROM orders AS o
          JOIN lines AS l ON l.order_id = o.order_id
          GROUP BY o.order_id, o.ordered_on, o.customer_id
          ORDER BY o.order_id)
    TO '/tmp/orders.json'""")
texts = Path("/tmp/orders.json").read_text().splitlines()
docs = [json.loads(text) for text in texts]
for doc in docs:
    doc["_id"] = doc.pop("order_id")               # the order's key (Lesson 19)
    if doc["customer_id"] is None and doc["ordered_on"] >= "2025-01-01":
        del doc["customer_id"]                     # 2025's app leaves it out
orders.insert_many(docs)
print(f"{orders.count_documents({}):,} orders in shop.orders")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
25,500 orders in shop.orders
~~~
</details>

Every order of Lesson 6's files is now one document in `shop.orders`. From here on, the lab only reads: no cell
inserts, updates or deletes.
<!-- #endregion -->

## Step 1: Into the lines

A filter can name a field inside the documents with dot notation: `"lines.category"` is the field `category` in each
element of the array `lines`, and `"lines.0.category"` is the `category` of the element at position 0, the first
line. The cell prints order 1's categories, then asks four questions, each counted by MongoDB and by DuckDB on the
table `lines`.

**(a)** Before you run the cell, predict in the text cell below: in which row do the two counts differ, and why?

```python
doc = orders.find_one({"_id": 1})
print("order 1's lines:", [line["category"] for line in doc["lines"]])
QUESTIONS = [
    ("a line of Paper", {"lines.category": "Paper"},
     "category = 'Paper'"),
    ("first line Paper", {"lines.0.category": "Paper"},
     "category = 'Paper' AND line = 1"),
    ("Paper, 5 units or more",
     {"lines.category": "Paper", "lines.quantity": {"$gte": 5}},
     "category = 'Paper' AND quantity >= 5"),
    ("the same, $elemMatch",
     {"lines": {"$elemMatch": {"category": "Paper", "quantity": {"$gte": 5}}}},
     "category = 'Paper' AND quantity >= 5"),
]
print(f"{'question':24} {'MongoDB':>8} {'DuckDB':>8}")
for label, query, where in QUESTIONS:
    mongo = orders.count_documents(query)
    duck = con.sql("SELECT count(DISTINCT order_id) FROM lines "
                   f"WHERE {where}").fetchone()[0]
    print(f"{label:24} {mongo:8,} {duck:8,}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
order 1's lines: ['Sketchbooks', 'Sketchbooks', 'Brushes', 'Backpacks']
question                  MongoDB   DuckDB
a line of Paper             5,574    5,574
first line Paper            2,796    2,796
Paper, 5 units or more        921      523
the same, $elemMatch          523      523
~~~
</details>

The counts differ in the third row only. Its two conditions are separate fields of the filter, so MongoDB asks
each of them of some line, not necessarily the same one: an order with a line of Paper and another line of 5 units
counts. DuckDB's `WHERE` asks both of one row of `lines`, one line. `$elemMatch` asks both of one element, and its
count, 523, is DuckDB's. The second row counts from 0 in MongoDB and from 1 in the column `line`: position 0 is the
first line.
<!-- #endregion -->

### Your part: a line of 10 units, a second line

**(b)** In a new cell, count the orders with a line of 10 units, and the orders whose second line is Calculators,
each beside DuckDB's count. Complete the marked lines and uncomment the cell.

```python
# for label, query, where in [
#     ("a line of 10 units", {____: 10},                  # <- complete
#      "quantity = 10"),
#     ("second line Calculators", {____: "Calculators"},  # <- complete
#      "category = 'Calculators' AND line = 2"),
# ]:
#     mongo = orders.count_documents(query)
#     duck = con.sql("SELECT count(DISTINCT order_id) FROM lines "
#                    f"WHERE {where}").fetchone()[0]
#     print(f"{label:24} {mongo:8,} {duck:8,}")
```

**(c)** In a new cell, write the SQL that counts what the third row's MongoDB filter counted, and run it in DuckDB.

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(a)** The third row, as the reading after the output says: two conditions, each met by some line, not by one.

**(b)** The second line is at position 1.

~~~python
for label, query, where in [
    ("a line of 10 units", {"lines.quantity": 10},
     "quantity = 10"),
    ("second line Calculators", {"lines.1.category": "Calculators"},
     "category = 'Calculators' AND line = 2"),
]:
    mongo = orders.count_documents(query)
    duck = con.sql("SELECT count(DISTINCT order_id) FROM lines "
                   f"WHERE {where}").fetchone()[0]
    print(f"{label:24} {mongo:8,} {duck:8,}")
~~~

~~~text
a line of 10 units            145      145
second line Calculators     1,610    1,610
~~~

**(c)** One condition for each of two lines: read `lines` twice, under two aliases (Lesson 11), joined on the order.

~~~python
two = con.sql("""
    SELECT count(DISTINCT a.order_id)
    FROM lines AS a JOIN lines AS b ON b.order_id = a.order_id
    WHERE a.category = 'Paper' AND b.quantity >= 5""").fetchone()[0]
print(two, "orders")
~~~

~~~text
921 orders
~~~

The count is MongoDB's 921: the filter with two separate conditions is this SQL, one row of `lines` for each
condition.
</details>
<!-- #endregion -->

## Step 2: null, or no field

Since the Setup, a guest's order holds `null` in `customer_id` up to 2024 and has no `customer_id` at all in 2025. The
cell counts four filters on `customer_id`, then DuckDB's `IS NULL`, and prints two orders without their lines
(`{"lines": 0}` leaves that field out).

**(a)** Before you run the cell, predict its four counts from the Setup's numbers: 25,500 orders, 1,574 guests'
orders, 968 holding `null` and 606 with no field.

```python
FILTERS = [("None", {"customer_id": None}),
           ("$exists: False", {"customer_id": {"$exists": False}}),
           ("$exists: True", {"customer_id": {"$exists": True}}),
           ("$gt: 0", {"customer_id": {"$gt": 0}})]
for label, query in FILTERS:
    print(f"{label:15} {orders.count_documents(query):7,}")
guests = con.sql("SELECT count(*) FROM orders WHERE customer_id IS NULL")
print(f"{'DuckDB IS NULL':15} {guests.fetchone()[0]:7,}")
print(orders.find_one({"_id": 14}, {"lines": 0}))
print(orders.find_one({"_id": 15545}, {"lines": 0}))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
None              1,574
$exists: False      606
$exists: True    24,894
$gt: 0           23,926
DuckDB IS NULL    1,574
{'_id': 14, 'ordered_on': '2023-01-01', 'customer_id': None}
{'_id': 15545, 'ordered_on': '2025-01-02'}
~~~
</details>

`None` finds every guest's order, the 968 holding `null` and the 606 with no field, which is DuckDB's `IS NULL`: SQL
has one `NULL` for both. `$exists: False` finds only the 606 with no field, and `$exists: True` the other 24,894,
the 968 holding `null` among them. `$gt: 0` skips both kinds of guest's order and counts 23,926. Order 14, of 2023,
prints `'customer_id': None`, a stored `null`; order 15545, of 2025, prints no `customer_id`.
<!-- #endregion -->

### Your part: 2024's guests

**(b)** In a new cell, count 2024's guests' orders with `None` and with `{"$exists": False}`, beside DuckDB's
`IS NULL`. Complete the marked lines and uncomment the cell.

```python
# for label, missing in [("None", ____),                  # <- complete
#                        ("$exists: False", ____)]:       # <- complete
#     query = {"ordered_on": {"$gte": "2024-01-01", "$lt": "2025-01-01"},
#              "customer_id": missing}
#     print(f"{label:15} {orders.count_documents(query):7,}")
# guests = con.sql("""
#     SELECT count(*) FROM orders WHERE customer_id IS NULL
#     AND ordered_on >= '2024-01-01' AND ordered_on < '2025-01-01'""")
# print(f"{'DuckDB IS NULL':15} {guests.fetchone()[0]:7,}")
```

**(c)** In the text cell: why does `$gt: 0` count fewer orders than `$exists: True`?

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(a)** The cell's output: 1,574, 606, 24,894 and 23,926.

**(b)**

~~~python
for label, missing in [("None", None),
                       ("$exists: False", {"$exists": False})]:
    query = {"ordered_on": {"$gte": "2024-01-01", "$lt": "2025-01-01"},
             "customer_id": missing}
    print(f"{label:15} {orders.count_documents(query):7,}")
guests = con.sql("""
    SELECT count(*) FROM orders WHERE customer_id IS NULL
    AND ordered_on >= '2024-01-01' AND ordered_on < '2025-01-01'""")
print(f"{'DuckDB IS NULL':15} {guests.fetchone()[0]:7,}")
~~~

~~~text
None                528
$exists: False        0
DuckDB IS NULL      528
~~~

In 2024 every guest's order holds `null`, so `$exists: False` finds none; `None` finds all 528, as `IS NULL` does.

**(c)** `$exists: True` counts the orders that hold the field, the 968 holding `null` among them; `$gt` with a number
skips a `null`. The difference, 24,894 - 23,926 = 968, is those orders. `{"$ne": None}` would skip them too, but
`$ne` with a number would keep them.
</details>
<!-- #endregion -->

## Step 3: A first pipeline

`orders.aggregate([...])` runs a pipeline: a list of stages, each a dictionary with one operator, each taking the
documents the stage before it gave. The cell takes the orders of the last day, 2025-12-31, with a `$match` (a filter,
as in `find`), then gives each line its own document with `$unwind`, and prints the first. With no `$sort`, MongoDB promises no
order (Lesson 19); here the documents come back in the order they were inserted, by order number. Last, the cell
computes each line's value with `$project` and keeps the three largest with `$sort` and `$limit`.

**(a)** Before you run the cell, predict: how many documents does `$unwind` give, and what does `lines` hold in each?

```python
last_day = {"$match": {"ordered_on": "2025-12-31"}}
print(len(list(orders.aggregate([last_day]))), "orders on 2025-12-31")
unwound = list(orders.aggregate([last_day, {"$unwind": "$lines"}]))
lines_sql = con.sql("""
    SELECT count(*) FROM orders AS o JOIN lines AS l ON l.order_id = o.order_id
    WHERE o.ordered_on = '2025-12-31'""").fetchone()[0]
print(len(unwound), "documents after $unwind;", lines_sql, "lines in DuckDB")
first = unwound[0]
print(first["_id"], type(first["lines"]).__name__, first["lines"]["product"])
top = [last_day,
       {"$unwind": "$lines"},
       {"$project": {"_id": 0, "order": "$_id", "product": "$lines.product",
                     "value": {"$multiply": ["$lines.quantity",
                                             "$lines.price_paid"]}}},
       {"$sort": {"value": -1, "order": 1}},
       {"$limit": 3}]
for doc in orders.aggregate(top):
    print(doc["order"], f"{doc['product']:26} {doc['value']:7.2f}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
27 orders on 2025-12-31
59 documents after $unwind; 59 lines in DuckDB
25474 dict Scientific calculator, premium
25482 Solar calculator, premium   133.99
25476 Basic calculator, premium   114.99
25495 Backpack                     85.78
~~~
</details>

The 27 orders become 59 documents, one for each line of the day, as many as the rows of DuckDB's join of the orders
with their lines. In each, `lines` holds one embedded document, a `dict`, not an array: the element took the
array's place, and the order's other fields are repeated. The last pipeline's `$project` renames `_id` to `order` and
computes `value`, quantity times price paid, and `$sort` orders by `value`, then by `order` for equal values.
<!-- #endregion -->

### Your part: Christmas Eve's larger lines

**(b)** In a new cell, write a pipeline for the lines of 2025-12-24 with 4 units or more: one document each with
`order`, `product`, `quantity` and a computed `value`, quantity times price paid with `$multiply` as in the cell
above, by quantity descending, then by order. Count the same lines with DuckDB. Complete the marked lines and
uncomment the cell.

```python
# pipeline = [{"$match": {"ordered_on": "2025-12-24"}},
#             {"$unwind": "$lines"},
#             {"$match": {____: {"$gte": 4}}},                         # <- complete
#             {"$project": {"_id": 0, "order": "$_id",
#                           "product": "$lines.product",
#                           "quantity": "$lines.quantity",
#                           "value": ____}},                           # <- complete
#             {"$sort": {"quantity": -1, "order": 1}}]
# for doc in orders.aggregate(pipeline):
#     print(doc["order"], f"{doc['product']:26} {doc['quantity']}",
#           f"{doc['value']:6.2f}")
# lines_sql = con.sql("""
#     SELECT count(*) FROM orders AS o JOIN lines AS l ON l.order_id = o.order_id
#     WHERE o.ordered_on = '2025-12-24' AND l.quantity >= 4""").fetchone()[0]
# print(lines_sql, "lines in DuckDB")
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(a)** As many documents as the day's lines, 59, and in each `lines` holds one embedded document.

**(b)** The `$match` on the quantity comes after `$unwind`, where `"lines.quantity"` is one line's; `value` is
computed by `$multiply`, as in the cell's `top`.

~~~python
pipeline = [{"$match": {"ordered_on": "2025-12-24"}},
            {"$unwind": "$lines"},
            {"$match": {"lines.quantity": {"$gte": 4}}},
            {"$project": {"_id": 0, "order": "$_id",
                          "product": "$lines.product",
                          "quantity": "$lines.quantity",
                          "value": {"$multiply": ["$lines.quantity",
                                                  "$lines.price_paid"]}}},
            {"$sort": {"quantity": -1, "order": 1}}]
for doc in orders.aggregate(pipeline):
    print(doc["order"], f"{doc['product']:26} {doc['quantity']}",
          f"{doc['value']:6.2f}")
lines_sql = con.sql("""
    SELECT count(*) FROM orders AS o JOIN lines AS l ON l.order_id = o.order_id
    WHERE o.ordered_on = '2025-12-24' AND l.quantity >= 4""").fetchone()[0]
print(lines_sql, "lines in DuckDB")
~~~

~~~text
25225 Sheet protectors           6  29.94
25217 Copy paper                 5 109.95
25218 Ballpoint pen              5  24.95
25203 Paint palette, premium     4  56.12
25211 Copy paper                 4  87.96
5 lines in DuckDB
~~~

The pipeline gives 5 documents and DuckDB counts 5 lines.
</details>
<!-- #endregion -->

## Step 4: Groups

`$group` gives one document for each distinct value of its `_id`, SQL's `GROUP BY`: `{"$sum": "$lines.quantity"}`
adds a field over a group and `{"$sum": 1}` counts its documents. The cell defines `in2025`, a stage that keeps the
orders of 2025 and that Step 5 uses again, and `value`, a line's quantity times price paid; it groups 2025's lines by
category, beside DuckDB's, and then groups every order by `customer_id`.

**(a)** Before you run the cell, predict: which `customer_id` heads the last three lines, and why is it `None`
although the Setup left the field out in 2025?

```python
in2025 = {"$match": {"ordered_on": {"$gte": "2025-01-01"}}}
value = {"$multiply": ["$lines.quantity", "$lines.price_paid"]}
by_category = [in2025,
               {"$unwind": "$lines"},
               {"$group": {"_id": "$lines.category",
                           "units": {"$sum": "$lines.quantity"},
                           "sales": {"$sum": value}}},
               {"$sort": {"sales": -1}},
               {"$limit": 3}]
print("MongoDB")
for doc in orders.aggregate(by_category):
    print(f"  {doc['_id']:12} {doc['units']:6,} {doc['sales']:11,.2f}")
print("DuckDB")
for row in con.sql("""
        SELECT l.category, sum(l.quantity),
               sum(l.quantity * l.price_paid) AS sales
        FROM orders AS o JOIN lines AS l ON l.order_id = o.order_id
        WHERE o.ordered_on >= '2025-01-01'
        GROUP BY l.category ORDER BY sales DESC LIMIT 3""").fetchall():
    print(f"  {row[0]:12} {row[1]:6,} {row[2]:11,.2f}")
by_customer = [{"$group": {"_id": "$customer_id", "orders": {"$sum": 1}}},
               {"$sort": {"orders": -1, "_id": 1}},
               {"$limit": 3}]
for doc in orders.aggregate(by_customer):
    print(doc)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
MongoDB
  Calculators   2,218  143,506.62
  Paint         5,235  121,733.97
  Paper         5,016  102,748.74
DuckDB
  Calculators   2,218  143,506.62
  Paint         5,235  121,733.97
  Paper         5,016  102,748.74
{'_id': None, 'orders': 1574}
{'_id': 159, 'orders': 61}
{'_id': 452, 'orders': 58}
~~~
</details>

MongoDB's three categories are DuckDB's, with the same units and sales. In the last three lines the largest group
is the guests', `_id` `None`, with 1,574 orders: the 968 holding `null` and the 606 with no field form one group, as
Lesson 12's `NULL` group in SQL. `by_customer` reads every year's orders, since it has no `in2025`.
<!-- #endregion -->

### Your part: the dearest categories

**(b)** In a new cell, find the two categories of 2025 with the highest average price paid a line (`$avg`), printed
to cents with an f-string's `.2f`, beside DuckDB's `avg`. Complete the marked line and uncomment the cell.

```python
# pipeline = [in2025,
#             {"$unwind": "$lines"},
#             {"$group": {"_id": "$lines.category",
#                         "price": {____: "$lines.price_paid"}}},   # <- complete
#             {"$sort": {"price": -1, "_id": 1}},
#             {"$limit": 2}]
# print("MongoDB")
# for doc in orders.aggregate(pipeline):
#     print(f"  {doc['_id']:12} {doc['price']:6.2f}")
# print("DuckDB")
# for row in con.sql("""
#         SELECT l.category, avg(l.price_paid) AS price
#         FROM orders AS o JOIN lines AS l ON l.order_id = o.order_id
#         WHERE o.ordered_on >= '2025-01-01'
#         GROUP BY l.category
#         ORDER BY price DESC, l.category LIMIT 2""").fetchall():
#     print(f"  {row[0]:12} {row[1]:6.2f}")
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(a)** The guests' group, `None`: `null` and a missing `customer_id` fall in one group, as the reading after the
output says.

**(b)**

~~~python
pipeline = [in2025,
            {"$unwind": "$lines"},
            {"$group": {"_id": "$lines.category",
                        "price": {"$avg": "$lines.price_paid"}}},
            {"$sort": {"price": -1, "_id": 1}},
            {"$limit": 2}]
print("MongoDB")
for doc in orders.aggregate(pipeline):
    print(f"  {doc['_id']:12} {doc['price']:6.2f}")
print("DuckDB")
for row in con.sql("""
        SELECT l.category, avg(l.price_paid) AS price
        FROM orders AS o JOIN lines AS l ON l.order_id = o.order_id
        WHERE o.ordered_on >= '2025-01-01'
        GROUP BY l.category
        ORDER BY price DESC, l.category LIMIT 2""").fetchall():
    print(f"  {row[0]:12} {row[1]:6.2f}")
~~~

~~~text
MongoDB
  Calculators   64.70
  Backpacks     34.91
DuckDB
  Calculators   64.70
  Backpacks     34.91
~~~

Both give Calculators, then Backpacks, with the same averages to the cent.
</details>
<!-- #endregion -->

## Step 5: Before or after `$unwind`

Each stage passes on only what it keeps. The cell runs one question, Paper's units and documents in 2025, with the
`$match` on Paper before `$unwind` and after it, then counts the orders of 2025 with a line of Paper. It uses
Step 4's `in2025`. [Section 3 of the concept page](l20_concept_mongodb_aggregation.qmd#c3-keep) traces the same two
pipelines, `before` and `after`, on a toy shop of five orders.

**(a)** Before you run the cell, predict: which pipeline's units equal Step 4's Paper row, and what does "documents"
count in each?

```python
paper = {"$match": {"lines.category": "Paper"}}
total = {"$group": {"_id": None, "units": {"$sum": "$lines.quantity"},
                    "documents": {"$sum": 1}}}
PIPELINES = [
    ("$match, then $unwind", [in2025, paper, {"$unwind": "$lines"}, total]),
    ("$unwind, then $match", [in2025, {"$unwind": "$lines"}, paper, total]),
]
for label, pipeline in PIPELINES:
    doc = list(orders.aggregate(pipeline))[0]
    print(f"{label:21} units {doc['units']:6,}   documents {doc['documents']:6,}")
with_paper = {"ordered_on": {"$gte": "2025-01-01"}, "lines.category": "Paper"}
print("orders of 2025 with Paper:", f"{orders.count_documents(with_paper):,}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
$match, then $unwind  units 11,652   documents  5,944
$unwind, then $match  units  5,016   documents  2,307
orders of 2025 with Paper: 2,163
~~~
</details>

The second pipeline's 5,016 units are Step 4's Paper row. The first `$match` runs on whole orders, so it keeps the
orders with a line of Paper and every one of their lines: `$unwind` then gives all 5,944 lines of those orders,
Paper or not. After `$unwind`, the `$match` keeps the 2,307 lines of Paper. In both, "documents" counts lines, not
orders: there are 2,163 orders of 2025 with Paper, fewer than the 2,307 lines of Paper, so some order holds more
than one.
<!-- #endregion -->

### Your part: orders again

**(b)** In a new cell, keep `$unwind` then `$match`, and count orders, not lines. Count the same orders with
DuckDB. Complete the marked line and uncomment the cell.

```python
# pipeline = [in2025, {"$unwind": "$lines"}, paper,
#             ____,                        # <- complete: one document an order
#             {"$count": "orders"}]
# print(list(orders.aggregate(pipeline))[0])
# duck = con.sql("""
#     SELECT count(DISTINCT o.order_id)
#     FROM orders AS o JOIN lines AS l ON l.order_id = o.order_id
#     WHERE o.ordered_on >= '2025-01-01'
#       AND l.category = 'Paper'""").fetchone()[0]
# print(duck, "orders in DuckDB")
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(a)** The second, `$unwind, then $match`. "documents" counts the lines that reach `total` in both: every line of
the orders with Paper in the first, the lines of Paper in the second.

**(b)** Group by the order's `_id` first: one document for each order with a line of Paper. DuckDB counts the
same orders with `count(DISTINCT ...)`.

~~~python
pipeline = [in2025, {"$unwind": "$lines"}, paper,
            {"$group": {"_id": "$_id"}},
            {"$count": "orders"}]
print(list(orders.aggregate(pipeline))[0])
duck = con.sql("""
    SELECT count(DISTINCT o.order_id)
    FROM orders AS o JOIN lines AS l ON l.order_id = o.order_id
    WHERE o.ordered_on >= '2025-01-01'
      AND l.category = 'Paper'""").fetchone()[0]
print(duck, "orders in DuckDB")
~~~

~~~text
{'orders': 2163}
2163 orders in DuckDB
~~~

The count is the cell's 2,163 orders of 2025 with Paper, and DuckDB's.
</details>
<!-- #endregion -->

## Your Turn

### Exercise 1: Questions of your own

Write one cell for each question, and check each answer with DuckDB on the tables `orders` and `lines`.

- **(a)** The orders of 2025 with a line that is Copy paper and has 3 units or more: write the filter `copy_paper`
  and count the orders.
- **(b)** December 2025's five products by units sold: the pipeline `december`, ties by the product's name.
- **(c)** The `customer_id`s with 18 orders or more in 2025: the pipeline `loyal`, with a `$match` on the groups,
  then `{"$sort": {"orders": -1, "_id": 1}}`. Then: how many customers is that?

**Hint:** in (a) the two conditions are on one line; in (c) look at the first group before you count.

```python
# TODO: (a) copy_paper, counted by MongoDB and by DuckDB
```

```python
# TODO: (b) december, beside DuckDB's five products
```

```python
# TODO: (c) loyal, beside DuckDB's HAVING; then the number of customers
```

<!-- #region -->
<details><summary>Solution</summary>

**(a)** The two conditions must hold for one line, so they go in `$elemMatch`.

~~~python
copy_paper = {"ordered_on": {"$gte": "2025-01-01"},
              "lines": {"$elemMatch": {"product": "Copy paper",
                                       "quantity": {"$gte": 3}}}}
print(f"MongoDB {orders.count_documents(copy_paper)}")
duck = con.sql("""
    SELECT count(DISTINCT o.order_id)
    FROM orders AS o JOIN lines AS l ON l.order_id = o.order_id
    WHERE o.ordered_on >= '2025-01-01'
      AND l.product = 'Copy paper' AND l.quantity >= 3""").fetchone()[0]
print(f"DuckDB  {duck}")
~~~

~~~text
MongoDB 461
DuckDB  461
~~~

**(b)**

~~~python
december = [{"$match": {"ordered_on": {"$gte": "2025-12-01",
                                       "$lt": "2026-01-01"}}},
            {"$unwind": "$lines"},
            {"$group": {"_id": "$lines.product",
                        "units": {"$sum": "$lines.quantity"}}},
            {"$sort": {"units": -1, "_id": 1}},
            {"$limit": 5}]
print("MongoDB")
for doc in orders.aggregate(december):
    print(f"  {doc['_id']:22} {doc['units']:4}")
print("DuckDB")
for row in con.sql("""
        SELECT l.product, sum(l.quantity) AS units
        FROM orders AS o JOIN lines AS l ON l.order_id = o.order_id
        WHERE o.ordered_on >= '2025-12-01' AND o.ordered_on < '2026-01-01'
        GROUP BY l.product ORDER BY units DESC, l.product LIMIT 5""").fetchall():
    print(f"  {row[0]:22} {row[1]:4}")
~~~

~~~text
MongoDB
  Acrylic paint           379
  Copy paper              352
  Highlighter, premium    263
  Sketchbook, premium     215
  Drawing pad             187
DuckDB
  Acrylic paint           379
  Copy paper              352
  Highlighter, premium    263
  Sketchbook, premium     215
  Drawing pad             187
~~~

**(c)** The `$match` after `$group` filters the groups, on their field `orders`, as `HAVING` does.

~~~python
loyal = [in2025,
         {"$group": {"_id": "$customer_id", "orders": {"$sum": 1}}},
         {"$match": {"orders": {"$gte": 18}}},
         {"$sort": {"orders": -1, "_id": 1}}]
print("MongoDB")
for doc in orders.aggregate(loyal):
    print(" ", doc)
print("DuckDB")
for row in con.sql("""
        SELECT customer_id, count(*) AS n FROM orders
        WHERE ordered_on >= '2025-01-01'
        GROUP BY customer_id HAVING count(*) >= 18
        ORDER BY n DESC, customer_id""").fetchall():
    print(" ", row)
~~~

~~~text
MongoDB
  {'_id': None, 'orders': 606}
  {'_id': 2071, 'orders': 20}
  {'_id': 231, 'orders': 19}
  {'_id': 680, 'orders': 18}
  {'_id': 699, 'orders': 18}
  {'_id': 828, 'orders': 18}
  {'_id': 1475, 'orders': 18}
DuckDB
  (None, 606)
  (2071, 20)
  (231, 19)
  (680, 18)
  (699, 18)
  (828, 18)
  (1475, 18)
~~~

The first group is no customer: it is 2025's 606 guests' orders, whose `customer_id` is missing. Leave them out
with a `$match` before the `$group`, and count what remains:

~~~python
pipeline = [in2025,
            {"$match": {"customer_id": {"$ne": None}}},
            {"$group": {"_id": "$customer_id", "orders": {"$sum": 1}}},
            {"$match": {"orders": {"$gte": 18}}}]
print(len(list(orders.aggregate(pipeline))), "customers")
~~~

~~~text
6 customers
~~~
</details>
<!-- #endregion -->

### Exercise 2: Three questions, two pipelines each

The cell below gives `CANDIDATES`: for each of three questions about 2025, two pipelines, A and B. **Q1:** how many
orders included a backpack? **Q2:** how many backpacks were sold? **Q3:** what is the average value of an order that
included a backpack? (An order's value is the sum of its lines' quantity times price paid.)
[Section 4 of the concept page](l20_concept_mongodb_aggregation.qmd#c4-choose) chooses between two such pipelines,
`whole` and `paper_only`, on its toy shop.

For each question: predict, in a text cell, which pipeline answers it and why, by what each stage keeps; run both;
write the question's SQL in DuckDB; say which pipeline agrees with it. Then **(d)**: which candidate answers "the
average spent on backpacks in an order that had them"?

```python
in2025 = {"$match": {"ordered_on": {"$gte": "2025-01-01"}}}
value = {"$multiply": ["$lines.quantity", "$lines.price_paid"]}
unwind = {"$unwind": "$lines"}
bags = {"$match": {"lines.category": "Backpacks"}}
units = {"$group": {"_id": None, "units": {"$sum": "$lines.quantity"}}}
per_order = {"$group": {"_id": "$_id", "value": {"$sum": value}}}
average = {"$group": {"_id": None, "average": {"$avg": "$value"}}}
CANDIDATES = {
    "Q1": {"A": [in2025, bags, {"$count": "orders"}],
           "B": [in2025, unwind, bags, {"$count": "orders"}]},
    "Q2": {"A": [in2025, bags, unwind, units],
           "B": [in2025, unwind, bags, units]},
    "Q3": {"A": [in2025, bags, unwind, per_order, average],
           "B": [in2025, unwind, bags, per_order, average]},
}
```

```python
# TODO: run both pipelines of each question, then each question's SQL
```

<!-- #region -->
*Your predictions and answers, in this text cell:*

**Q1**

**Q2**

**Q3**

**(d)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
for name in ["A", "B"]:
    q1 = list(orders.aggregate(CANDIDATES["Q1"][name]))[0]["orders"]
    q2 = list(orders.aggregate(CANDIDATES["Q2"][name]))[0]["units"]
    q3 = list(orders.aggregate(CANDIDATES["Q3"][name]))[0]["average"]
    print(f"{name:3} Q1 {q1:5,}   Q2 {q2:5,}   Q3 {q3:7.2f}")
q1 = con.sql("""
    SELECT count(DISTINCT o.order_id)
    FROM orders AS o JOIN lines AS l ON l.order_id = o.order_id
    WHERE o.ordered_on >= '2025-01-01'
      AND l.category = 'Backpacks'""").fetchone()[0]
q2 = con.sql("""
    SELECT sum(l.quantity)
    FROM orders AS o JOIN lines AS l ON l.order_id = o.order_id
    WHERE o.ordered_on >= '2025-01-01'
      AND l.category = 'Backpacks'""").fetchone()[0]
q3 = con.sql("""
    WITH bag_orders AS (
        SELECT DISTINCT o.order_id
        FROM orders AS o JOIN lines AS l ON l.order_id = o.order_id
        WHERE o.ordered_on >= '2025-01-01' AND l.category = 'Backpacks'),
    order_values AS (
        SELECT l.order_id, sum(l.quantity * l.price_paid) AS value
        FROM bag_orders AS b JOIN lines AS l ON l.order_id = b.order_id
        GROUP BY l.order_id)
    SELECT avg(value) FROM order_values""").fetchone()[0]
print(f"{'SQL':3} Q1 {q1:5,}   Q2 {q2:5,}   Q3 {q3:7.2f}")
~~~

~~~text
A   Q1 1,561   Q2 7,318   Q3  104.71
B   Q1 1,649   Q2 2,199   Q3   49.28
SQL Q1 1,561   Q2 2,199   Q3  104.71
~~~

- **Q1: A.** Its `$match` keeps whole orders, and `$count` counts them. B's `$count` comes after `$unwind`, so it
  counts lines of backpacks, not orders.
- **Q2: B.** After `$unwind`, its `$match` keeps the lines of backpacks, and their quantities add up to the
  backpacks sold. A's `$match` comes before `$unwind`, so `units` adds every line of the orders with a backpack.
- **Q3: A.** It keeps every line of the orders with a backpack, so `per_order` adds an order's whole value. B keeps
  only the lines of backpacks, so its `per_order` is the value of an order's backpacks.
- **(d)** Q3's B: the average, over the orders with a backpack, of what each spent on backpacks.

In SQL, Q3 needs the orders with a backpack first (the CTE `bag_orders`, `SELECT DISTINCT order_id`), then all their
lines joined back, an order's value grouped, then `avg`: as in A, the filter picks whole orders.
</details>
<!-- #endregion -->

## Summary

- Dot notation reaches inside a document: `"lines.category"` is that field in each element of `lines`, and a filter
  on it matches a document when at least one element meets it; `"lines.0.category"` is the element at position 0,
  the first line, where SQL's `line` counts from 1.
- Two conditions on fields of one array, written as separate fields of a filter, may be met by two different
  elements; `$elemMatch` asks one element to meet them all, as SQL's `WHERE` asks one row of `lines`.
- `{"customer_id": None}` finds the documents holding `null` and those with no such field, SQL's `IS NULL`;
  `$exists: False` only those with no field, `$exists: True` those that hold it, `null` included; `$gt` with a
  number skips both.
- A pipeline runs its stages in the order written, each on what the stage before it gave: `$match` filters,
  `$unwind` gives a document for each element of an array, `$project` keeps, renames and computes fields, `$sort`
  and `$limit` order and cut, `$group` gives a document for each group, `$count` counts what reaches it.
- `$group` puts `null` and a missing field in one group, `_id` `None`, as SQL's `NULL` group; a `$match` after it
  filters the groups, as `HAVING` does.
- A `$match` before `$unwind` keeps whole documents, every element included; after it, only the elements that meet
  it. After `$unwind`, `$count` and `{"$sum": 1}` count elements: group by the document's `_id` first to count
  documents. The question's grain decides which, and SQL on the same data checks it.
- More practice by hand: the seven exercises on the
  [exercise page](l20_exercises_mongodb_aggregation.qmd), each with its solution.
