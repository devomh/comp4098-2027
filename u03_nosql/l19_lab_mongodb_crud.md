---
title: "Lab: MongoDB Essentials: The Shop's Orders, Found, Changed and Deleted"
unit: "III"
lesson: 19
type: lab
runtime: colab
tags: [MongoDB, pymongo, CRUD, document, collection, filter, sort, update, delete, upsert]
difficulty: intermediate
duration: "80 mins"
---

# Lab: MongoDB Essentials: The Shop's Orders, Found, Changed and Deleted

**Goal:** put the shop's orders, as Lesson 18's documents, in a MongoDB collection; find them with filters and check
each count against SQL's `WHERE` on the same data; then change and delete them, and read what each call reports.
This lab goes with the concept page
[MongoDB Essentials: The Shop's Orders, Found, Changed and Deleted](l19_concept_mongodb_crud.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. The Setup installs MongoDB, starts its server and makes the shop's orders into documents; Step 1 inserts them, Step 2 finds them with filters, Step 3 chooses their fields, order and number, Step 4 updates them and Step 5 deletes some; the two exercises of *Your Turn* ask questions and make changes of your own, then run a load twice. In class: the Setup and Steps 1 to 5; afterwards: the two exercises of *Your Turn*. Each Step runs a given cell: predict its part (a) first, in a text cell, then run it, then write your part in a new cell.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u03_nosql/l19_lab_mongodb_crud.ipynb)

**Start here:** run the Setup first, at the start of class: it installs MongoDB, starts the server and loads the
shop's files in about a minute. Each Step starts from the collection the one before left, so run the Steps in order.
The server ends with the Colab session; to start over, run the Setup again: it drops the database `shop`.

## Setup

The first cell installs MongoDB's server, version 8.0.40, from MongoDB's own apt repository, and pymongo, its client
for Python, as Lesson 17's lab did. It runs once; Colab starts from nothing each time it opens.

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

The next cell starts one server, `mongod`: a program with its own folder for its data, `/tmp/mongo`, listening on its
own port, 27017, in the background. The client, `MongoClient`, reaches it through `URI`, the connection string. With
MongoDB Atlas, a server in the cloud, only that string changes and the rest of the code stays as it is
([section 1 of the concept page](l19_concept_mongodb_crud.qmd#c1-connect)). `client.shop.orders` names the database
`shop` and its collection `orders`; neither exists until the first insert makes it.

```python
import json
import subprocess
import time
from pathlib import Path

import duckdb
import requests
from pymongo import MongoClient
from pymongo.errors import DuplicateKeyError

subprocess.run(["pkill", "-x", "mongod"])          # Setup run again: start over
time.sleep(2)
Path("/tmp/mongo").mkdir(exist_ok=True)
server = subprocess.Popen(
    ["mongod", "--dbpath", "/tmp/mongo", "--port", "27017",
     "--bind_ip", "localhost", "--logpath", "/tmp/mongo.log"],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)   # it writes its log
URI = "mongodb://localhost:27017"                  # Atlas: "mongodb+srv://..."
client = MongoClient(URI, serverSelectionTimeoutMS=20000)
print("MongoDB", client.server_info()["version"], "answers at", URI)
client.drop_database("shop")                       # Setup run again: start over
orders = client.shop.orders                        # made by its first insert
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
MongoDB 8.0.40 answers at mongodb://localhost:27017
~~~
</details>
<!-- #endregion -->

The last cell of the Setup reads Lesson 6's three files of the shop into DuckDB's tables, as in Lesson 18, and writes
each order with its lines as one JSON document, one line each, to `/tmp/orders.json`: Lesson 18's documents. The
tables stay in DuckDB, so the counts MongoDB gives below can be checked with SQL on the same data.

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
    COPY (SELECT o.order_id, o.ordered_on, o.customer_id,
                 list({'product': p.name, 'category': p.category,
                       'quantity': i.quantity, 'price_paid': i.price_paid}
                      ORDER BY i.line) AS lines
          FROM orders AS o
          JOIN order_items AS i ON i.order_id = o.order_id
          JOIN products AS p ON p.product_id = i.product_id
          GROUP BY o.order_id, o.ordered_on, o.customer_id
          ORDER BY o.order_id)
    TO '/tmp/orders.json'""")
texts = Path("/tmp/orders.json").read_text().splitlines()
print(f"{len(texts):,} documents in /tmp/orders.json, as in Lesson 18")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
25,500 documents in /tmp/orders.json, as in Lesson 18
~~~
</details>

Each document has the fields `order_id`, `ordered_on`, `customer_id` and `lines`. The date is text, as the file holds
it, `"2025-08-01"`. A guest's order has no customer: its `customer_id` holds JSON's `null`, which Python shows as
`None`.
<!-- #endregion -->

## Step 1: The orders in a collection

The cell reads the file's documents into Python dictionaries and gives each one the order's number as its `_id`,
MongoDB's key; then it inserts them all into `orders` and reads order 1 back. Next it inserts order 25500, which is
already there, a second time. Last, it inserts the file twice into another collection, `copies`, as it is, with
`order_id` a field and no `_id`.

**(a) Predict first,** in a text cell: how many documents will `orders` hold? Which field of order 1 comes first?
Which insert is refused? How many documents will `copies` hold?

```python
docs = [json.loads(text) for text in texts]
for doc in docs:
    doc["_id"] = doc.pop("order_id")            # the order's key, MongoDB's key
result = orders.insert_many(docs)
print(f"{len(result.inserted_ids):,} inserted; "
      f"{orders.count_documents({}):,} in the collection")
doc = orders.find_one({"_id": 1})
print("fields:", list(doc))
print(doc["_id"], doc["ordered_on"], doc["customer_id"], len(doc["lines"]), "lines")
try:
    orders.insert_one({"_id": 25500, "ordered_on": "2025-12-31"})
except DuplicateKeyError as error:
    print("refused:", str(error).split(" index:")[0])
copies = client.shop.copies
copies.insert_many(json.loads(text) for text in texts)   # no _id: one is made
copies.insert_many(json.loads(text) for text in texts)   # the same file again
print(f"copies: {copies.count_documents({}):,} documents,",
      copies.count_documents({"order_id": 1}), "with order_id 1, _id a",
      type(copies.find_one()["_id"]).__name__)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
25,500 inserted; 25,500 in the collection
fields: ['_id', 'ordered_on', 'customer_id', 'lines']
1 2023-01-01 958 4 lines
refused: E11000 duplicate key error collection: shop.orders
copies: 51,000 documents, 2 with order_id 1, _id a ObjectId
~~~
</details>

All 25,500 orders are in `orders`, one document each. The cell added `_id` last to each dictionary, yet order 1 comes
back with `_id` first: MongoDB keeps the key in front. The second insert of order 25500 is refused, because an `_id`
is unique in its collection and MongoDB checks it at each insert. `copies` holds 51,000 documents, the file twice:
there, order 1 is two documents, each with an `_id` of its own, an `ObjectId`.
<!-- #endregion -->

### Your part: a key you give

**(b)** In a new cell: insert into `copies` the document
`{"_id": 25501, "ordered_on": "2025-12-31", "customer_id": None, "lines": []}`, then try the same insert again, and
print `copies.count_documents({})`. Complete the marked line and uncomment the cell.

```python
# new = {"_id": 25501, "ordered_on": "2025-12-31",
#        "customer_id": None, "lines": []}
# for attempt in [1, 2]:
#     try:
#         copies.insert_one(____)                  # <- complete
#         print(attempt, "accepted")
#     except DuplicateKeyError:
#         print(attempt, "refused")
# print(copies.count_documents({}))
```

**(c)** In a text cell: why did `copies` take the same file twice, when `orders` refused order 25500 the second
time?

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(a)** The cell's output: all 25,500 documents in `orders`, `_id` first, the insert of order 25500 refused, and
51,000 documents in `copies`, the file twice.

**(b)**

~~~python
new = {"_id": 25501, "ordered_on": "2025-12-31",
       "customer_id": None, "lines": []}
for attempt in [1, 2]:
    try:
        copies.insert_one(new)
        print(attempt, "accepted")
    except DuplicateKeyError:
        print(attempt, "refused")
print(copies.count_documents({}))
~~~

~~~text
1 accepted
2 refused
51001
~~~

The first insert is accepted, the second refused, and `copies` holds one document more. An `_id` you give is checked
in `copies` too, as in `orders`: the key is unique in every collection.

**(c)** The file's documents have no `_id`, so pymongo gave each new dictionary a new `ObjectId` before sending it.
Read twice, the file made two sets of new dictionaries, so two different keys for each order. `order_id` is a field
like any other, not the key: nothing checks that it is unique.
</details>
<!-- #endregion -->

## Step 2: Filters, counted twice

A filter is a document: `{"customer_id": 958}` takes the documents whose `customer_id` equals 958. The cell asks six
questions, each written twice, as a filter for MongoDB and as SQL's `WHERE` for DuckDB, on the tables the Setup read.
It prints both counts side by side.

**(a) Predict first,** in a text cell: in which row will the two counts differ, and why?

```python
QUESTIONS = [
    ("customer 958", {"customer_id": 958}, "customer_id = 958"),
    ("customer '958' (text)", {"customer_id": "958"}, "customer_id = '958'"),
    ("guests", {"customer_id": None}, "customer_id IS NULL"),
    ("August 2025",
     {"ordered_on": {"$gte": "2025-08-01", "$lt": "2025-09-01"}},
     "ordered_on >= '2025-08-01' AND ordered_on < '2025-09-01'"),
    ("958 in 2025",
     {"customer_id": 958, "ordered_on": {"$gte": "2025-01-01"}},
     "customer_id = 958 AND ordered_on >= '2025-01-01'"),
    ("958 or 2786",
     {"$or": [{"customer_id": 958}, {"customer_id": 2786}]},
     "customer_id = 958 OR customer_id = 2786"),
]
print(f"{'question':22} {'MongoDB':>8} {'DuckDB':>8}")
for label, query, where in QUESTIONS:
    mongo = orders.count_documents(query)
    duck = con.sql(f"SELECT count(*) FROM orders WHERE {where}").fetchone()[0]
    print(f"{label:22} {mongo:8,} {duck:8,}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
question                MongoDB   DuckDB
customer 958                 49       49
customer '958' (text)         0       49
guests                    1,574    1,574
August 2025               1,593    1,593
958 in 2025                  13       13
958 or 2786                  81       81
~~~
</details>

Five rows agree; the text `'958'` does not. Customer 958's `customer_id` is stored as the number 958, and MongoDB
does not convert the filter's text `"958"` to a number: it matches no document, and no error says so. DuckDB converts the text `'958'` to the column's type, a number (Lesson 7), and finds the 49 orders.
`None` in a filter matches JSON's `null`, as `IS NULL` does. Two fields in one filter must both hold, as `AND` does,
and `$or` takes either. The August range is half-open, `[2025-08-01, 2025-09-01)`, on dates stored as text: written
year first, they sort as text in date order.
<!-- #endregion -->

### Your part: two more questions

**(b)** In a new cell, ask two more questions, each as a filter and as `WHERE`, counted by the same loop: the orders
of customers 75, 444 or 501 (`$in` with a list; SQL's `IN`, Lesson 8), and the orders from 2025-12-24 on that are not
guests' (`$ne`; SQL's `IS NOT NULL`). Complete the marked lines and uncomment the cell.

```python
# more = [
#     ("75, 444 or 501", {"customer_id": ____},                       # <- complete
#      "customer_id IN (75, 444, 501)"),
#     ("not guests, 12-24 on",
#      {"ordered_on": {"$gte": "2025-12-24"}, "customer_id": ____},   # <- complete
#      "ordered_on >= '2025-12-24' AND customer_id IS NOT NULL"),
# ]
# for label, query, where in more:
#     mongo = orders.count_documents(query)
#     duck = con.sql(f"SELECT count(*) FROM orders WHERE {where}").fetchone()[0]
#     print(f"{label:22} {mongo:8,} {duck:8,}")
```

**(c)** In a text cell: change the text row's filter so that both of its counts agree. A web form sends a number typed in
it as text: what must happen to a customer number typed in a form before it reaches a filter?

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(a)** The row of the text `'958'`: MongoDB finds 0 orders, DuckDB 49. The stored value is a number and the filter's
is text, so MongoDB matches nothing; DuckDB converts the text to the column's type.

**(b)**

~~~python
more = [
    ("75, 444 or 501", {"customer_id": {"$in": [75, 444, 501]}},
     "customer_id IN (75, 444, 501)"),
    ("not guests, 12-24 on",
     {"ordered_on": {"$gte": "2025-12-24"}, "customer_id": {"$ne": None}},
     "ordered_on >= '2025-12-24' AND customer_id IS NOT NULL"),
]
for label, query, where in more:
    mongo = orders.count_documents(query)
    duck = con.sql(f"SELECT count(*) FROM orders WHERE {where}").fetchone()[0]
    print(f"{label:22} {mongo:8,} {duck:8,}")
~~~

~~~text
75, 444 or 501               17       17
not guests, 12-24 on        284      284
~~~

Both questions give the same count in MongoDB and in DuckDB.

**(c)** `{"customer_id": 958}`, the number. A value from a form must be converted to the stored type first,
`int(value)`, or the filter finds nothing and no error says so.
</details>
<!-- #endregion -->

## Step 3: Fields, order, limit

`find` takes a second document that names the fields returned: `{"ordered_on": 1}` returns `ordered_on` and `_id`,
which comes unless it is excluded. The cell lists customer 501's orders that way, sorted by the date and then by
`_id`. Then it finds the last day with an order and counts that day's orders, and lists the last three orders, the
date and `_id` both descending.

**(a) Predict first,** in a text cell: customer 501 ordered twice on 2023-11-20. In what order do those two orders
come, and why? And why could a limit of three, sorted on the date alone, not be trusted for the last three orders?

```python
by_date = [("ordered_on", 1), ("_id", 1)]           # the date, then the key
for doc in orders.find({"customer_id": 501}, {"ordered_on": 1}).sort(by_date):
    print(doc)
last = orders.find_one({}, sort=[("ordered_on", -1)])["ordered_on"]
print(last, "holds", orders.count_documents({"ordered_on": last}), "orders")
latest = orders.find({}, {"_id": 1}).sort([("ordered_on", -1), ("_id", -1)])
print("the last three:", [doc["_id"] for doc in latest.limit(3)])
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
{'_id': 3433, 'ordered_on': '2023-07-25'}
{'_id': 6013, 'ordered_on': '2023-11-20'}
{'_id': 6017, 'ordered_on': '2023-11-20'}
{'_id': 6999, 'ordered_on': '2023-12-31'}
{'_id': 8762, 'ordered_on': '2024-03-19'}
{'_id': 17848, 'ordered_on': '2025-04-05'}
{'_id': 24525, 'ordered_on': '2025-12-06'}
2025-12-31 holds 27 orders
the last three: [25500, 25499, 25498]
~~~
</details>

Each order comes back with `_id` and its date only, without `lines`. The two orders of 2023-11-20 have the same date,
so the date cannot order them: `_id`, the sort's second field, puts 6013 before 6017. The last day, 2025-12-31,
holds 27 orders. Sorted on the date alone, those 27 are equal in every sorted field, and MongoDB promises no order
among them: a limit of three would take three of them, not a stated three. With `_id` as the last field, which no two
documents share, the last three are always 25500, 25499 and 25498.
<!-- #endregion -->

### Your part: August's largest customer numbers

**(b)** In a new cell: the five orders of August 2025 with the largest `customer_id`, one line each with `_id`,
`customer_id` and `ordered_on`, and no `lines`, by `customer_id` descending and then by `_id`. Complete the marked
line and uncomment the cell.

```python
# aug = {"ordered_on": {"$gte": "2025-08-01", "$lt": "2025-09-01"}}
# top = orders.find(aug, {"customer_id": 1, "ordered_on": 1}).sort(
#     ____).limit(5)                               # <- complete
# for doc in top:
#     print(doc["_id"], doc["customer_id"], doc["ordered_on"])
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(a)** 6013, then 6017: the date ties them, and `_id`, the tiebreaker, decides. The last day holds 27 orders; sorted
on the date alone, MongoDB promises no order among them, so the three a limit keeps could change from one run to
another.

**(b)**

~~~python
aug = {"ordered_on": {"$gte": "2025-08-01", "$lt": "2025-09-01"}}
top = orders.find(aug, {"customer_id": 1, "ordered_on": 1}).sort(
    [("customer_id", -1), ("_id", 1)]).limit(5)
for doc in top:
    print(doc["_id"], doc["customer_id"], doc["ordered_on"])
~~~

~~~text
21677 2998 2025-08-22
21943 2995 2025-08-27
21016 2988 2025-08-09
21680 2981 2025-08-22
21787 2981 2025-08-24
~~~

Two of the five are customer 2981's; `_id` puts 21680 before 21787.
</details>
<!-- #endregion -->

## Step 4: Updates and what they report

An update takes a filter and a change, a document of operators: `{"$set": {"status": "shipped"}}` gives the field
`status` that value. The result counts the documents the filter matched and those the change modified. The cell marks
order 25500 shipped, twice; marks 2023's orders archived with `update_one`, then with `update_many`; sends an update
with no `$set`; and last sends the same document to `replace_one` for order 25499.

**(a) Predict first,** in a text cell: each line's matched and modified counts, as a number where you can know it,
and otherwise as a relation ("all of 2023's orders"), with the reason.

```python
def counts(what, result):
    print(f"{what:12} matched {result.matched_count:5,}"
          f"   modified {result.modified_count:5,}")

shipped = {"$set": {"status": "shipped"}}
counts("set once", orders.update_one({"_id": 25500}, shipped))
counts("set again", orders.update_one({"_id": 25500}, shipped))
y2023 = {"ordered_on": {"$lt": "2024-01-01"}}
archived = {"$set": {"archived": True}}
counts("update_one", orders.update_one(y2023, archived))
counts("update_many", orders.update_many(y2023, archived))
try:
    orders.update_one({"_id": 25499}, {"status": "shipped"})   # no $set
except ValueError as error:
    print("refused:", error)
orders.replace_one({"_id": 25499}, {"status": "shipped"})
print(orders.find_one({"_id": 25499}))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
set once     matched     1   modified     1
set again    matched     1   modified     0
update_one   matched     1   modified     1
update_many  matched 7,000   modified 6,999
refused: update only works with $ operators
{'_id': 25499, 'status': 'shipped'}
~~~
</details>

The second "set" matches order 25500 but modifies nothing: its status is already `"shipped"`. Of the 7,000 orders of
2023, `update_one` changed one, and which one is not promised; `update_many` then matched all 7,000 and modified
6,999, every one but the order `update_one` had already archived. The update with no operator is refused by
pymongo. `replace_one` does what that update did not: it puts the document in place of order 25499,
and keeps only its `_id`.
<!-- #endregion -->

### Your part: a gift, marked twice

**(b)** In a new cell: mark customer 958's orders of 2025 `"gift": True` with `update_many`, run the change twice and
print both results' counts with `counts`. Complete the marked line and uncomment the cell.

```python
# gift = {"customer_id": 958, "ordered_on": {"$gte": "2025-01-01"}}
# for attempt in [1, 2]:
#     counts("gift", orders.update_many(gift, ____))   # <- complete
```

**(c)** In a text cell: what did order 25499 lose, and which call should have been written to mark it shipped?

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(a)** The cell's output: matched 1 and modified 1, then matched 1 and modified 0; `update_one` matched 1 and
modified 1; `update_many` matched all of 2023's orders, 7,000, and modified one fewer, 6,999, since `update_one` had archived one; the update with no
`$set` refused.

**(b)**

~~~python
gift = {"customer_id": 958, "ordered_on": {"$gte": "2025-01-01"}}
for attempt in [1, 2]:
    counts("gift", orders.update_many(gift, {"$set": {"gift": True}}))
~~~

~~~text
gift         matched    13   modified    13
gift         matched    13   modified     0
~~~

Both runs match customer 958's 13 orders of 2025, as in Step 2; the second modifies none, since each already holds
`"gift": True`.

**(c)** Its date, its customer and its lines: only `_id` and `status` are left. The call to write was
`update_one({"_id": 25499}, {"$set": {"status": "shipped"}})`, which changes one field and keeps the others.
</details>
<!-- #endregion -->

## Step 5: Deleting

`delete_one` and `delete_many` take a filter, remove the documents it matches, and report how many in
`deleted_count`. The cell deletes order 25499, the one Step 4 replaced, twice; then the orders of 2023's first week,
those before 2023-01-08.

**(a) Predict first,** in a text cell: each `deleted_count`, and how many documents are left in `orders`, as a
number where you can know it, and otherwise as a relation ("the orders before 2023-01-08", "25,500 less those
deleted").

```python
print("delete_one:", orders.delete_one({"_id": 25499}).deleted_count)
print("again:     ", orders.delete_one({"_id": 25499}).deleted_count)
week1 = {"ordered_on": {"$lt": "2023-01-08"}}
print("first week:", orders.delete_many(week1).deleted_count)
print(f"{orders.count_documents({}):,} left")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
delete_one: 1
again:      0
first week: 181
25,318 left
~~~
</details>

The second delete finds no order 25499 and deletes nothing, with no error: a filter that matches nothing changes
nothing. The first week's 181 orders are gone, and of the 25,500 orders, 25,318 are left.
<!-- #endregion -->

### Your part: a day the shop was closed

**(b)** Suppose, as a fiction, that the shop was closed on 2025-12-25. In a new cell: delete that day's
orders and print the count; check it against DuckDB's count of that day on the tables; then count that day's
documents left. Complete the marked line and uncomment the cell.

```python
# day = {"ordered_on": "2025-12-25"}
# print("deleted:", orders.delete_many(____).deleted_count)        # <- complete
# print("DuckDB, on the tables:", con.sql(
#     "SELECT count(*) FROM orders WHERE ordered_on = '2025-12-25'").fetchone()[0])
# print("left that day:", orders.count_documents(day))
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(a)** 1, then 0 with no error; 181 for the first week, the orders before 2023-01-08; 25,318 documents left,
25,500 less 1 less 181.

**(b)**

~~~python
day = {"ordered_on": "2025-12-25"}
print("deleted:", orders.delete_many(day).deleted_count)
print("DuckDB, on the tables:", con.sql(
    "SELECT count(*) FROM orders WHERE ordered_on = '2025-12-25'").fetchone()[0])
print("left that day:", orders.count_documents(day))
~~~

~~~text
deleted: 49
DuckDB, on the tables: 49
left that day: 0
~~~

The deleted count equals DuckDB's count of that day, and no order of 2025-12-25 is left.
</details>
<!-- #endregion -->

## Your Turn

### Exercise 1: Questions and changes of your own

Work on `orders` as Step 5 left it, whether you ran Step 5's (b) or not: neither customer 958 nor customer 2786
ordered on 2025-12-25, and the five orders of (b) below come before that day. Write one cell for each part.

**(a)** Customer 2786's orders in 2024: write the filter `in2024`, count the orders, and check the count with DuckDB.

**(b)** The guests' first five orders from December 2025 on (filter `guests`, sorted result `first`): `_id` and the
date only, by date and then `_id`.

**(c)** Mark customer 958's orders `"vip": True` (the result in `result`) and print the matched and modified counts.

**(d)** Delete customer 2786's orders up to 2023-12-31 (filter `before`, with `$lte`); print the deleted count and
how many orders of 2786 are left. Then, in a text cell: why does (d) delete one order fewer than DuckDB finds on the
tables?

```python
# TODO: (a) in2024, counted, and the count checked with DuckDB
```

```python
# TODO: (b) guests and first
```

```python
# TODO: (c) result, matched and modified
```

```python
# TODO: (d) before, deleted, and the orders of 2786 left
```

<!-- #region -->
<details><summary>Solution</summary>

**(a)**

~~~python
in2024 = {"customer_id": 2786,
          "ordered_on": {"$gte": "2024-01-01", "$lt": "2025-01-01"}}
print("MongoDB:", orders.count_documents(in2024))
print("DuckDB:", con.sql(
    "SELECT count(*) FROM orders WHERE customer_id = 2786 "
    "AND ordered_on >= '2024-01-01' AND ordered_on < '2025-01-01'").fetchone()[0])
~~~

~~~text
MongoDB: 9
DuckDB: 9
~~~

**(b)**

~~~python
guests = {"customer_id": None, "ordered_on": {"$gte": "2025-12-01"}}
first = orders.find(guests, {"ordered_on": 1}).sort([("ordered_on", 1), ("_id", 1)])
for doc in first.limit(5):
    print(doc)
~~~

~~~text
{'_id': 24308, 'ordered_on': '2025-12-01'}
{'_id': 24309, 'ordered_on': '2025-12-01'}
{'_id': 24317, 'ordered_on': '2025-12-01'}
{'_id': 24318, 'ordered_on': '2025-12-01'}
{'_id': 24331, 'ordered_on': '2025-12-01'}
~~~

All five are of 2025-12-01, so `_id` alone orders them.

**(c)**

~~~python
result = orders.update_many({"customer_id": 958}, {"$set": {"vip": True}})
print("matched", result.matched_count, "modified", result.modified_count)
~~~

~~~text
matched 48 modified 48
~~~

Customer 958 had 49 orders in Step 2; order 1, of 2023-01-01, went with the first week in Step 5.

**(d)**

~~~python
before = {"customer_id": 2786, "ordered_on": {"$lte": "2023-12-31"}}
print("deleted", orders.delete_many(before).deleted_count)
print("left", orders.count_documents({"customer_id": 2786}))
print("DuckDB, on the tables:", con.sql(
    "SELECT count(*) FROM orders WHERE customer_id = 2786 "
    "AND ordered_on <= '2023-12-31'").fetchone()[0])
~~~

~~~text
deleted 15
left 16
DuckDB, on the tables: 16
~~~

The tables hold 16 orders of customer 2786 up to 2023, and the collection had 15 of them: one was in 2023's first
week, deleted in Step 5. DuckDB's tables were never changed.
</details>
<!-- #endregion -->

### Exercise 2: A load run twice

A job loads a file of orders each night; sometimes it fails and is run again. The given cell defines `december`,
which reads December 2025's orders from the file as new dictionaries at each call. With `keyed=True` it makes the
order's number the `_id` and puts it first, as MongoDB keeps it: a replacement whose fields come in another order
than the stored document's counts as modified, though no value changed. Run the cell, then load December three ways,
in three new collections of `shop`, and run each load twice, printing the count after each run:

**(a)** `made.insert_many(december(keyed=False))`, into `made`;

**(b)** `keyed.insert_many(december(keyed=True))`, into `keyed`, catching `BulkWriteError` and printing
`error.details["nInserted"]`, how many documents it inserted before the refusal;

**(c)** into `loaded`, one `replace_one({"_id": doc["_id"]}, doc, upsert=True)` for each document, with the matched,
modified and upserted counts summed over the run; then a third run, after adding 1 to the quantity of the first line
of the first document.

Then, in a text cell, judge which load suits each job, and why:

1. the nightly file of the day's orders, sent again after a failure;
2. the same file, sent again after the shop corrected one order in it;
3. a log of page views, which have no number of their own.

```python
from pymongo.errors import BulkWriteError

def december(keyed):
    """December 2025's orders from the file, new dictionaries each call."""
    found = [json.loads(text) for text in texts]
    found = [doc for doc in found if doc["ordered_on"] >= "2025-12-01"]
    if keyed:                                   # _id first, as MongoDB keeps it
        found = [{"_id": doc.pop("order_id"), **doc} for doc in found]
    return found
```

```python
# TODO: (a) made, (b) keyed and (c) loaded, each run twice; (c) a third time
```

<!-- #region -->
<details><summary>Solution</summary>

~~~python
made = client.shop["made"]                         # as client.shop.made
for run in [1, 2]:
    made.insert_many(december(keyed=False))
    print("(a) run", run, made.count_documents({}))
keyed = client.shop["keyed"]
for run in [1, 2]:
    try:
        keyed.insert_many(december(keyed=True))
    except BulkWriteError as error:
        print("(b) run", run, "refused after", error.details["nInserted"])
    print("(b) run", run, keyed.count_documents({}))
loaded = client.shop["loaded"]
for run in [1, 2, 3]:
    docs = december(keyed=True)
    if run == 3:
        docs[0]["lines"][0]["quantity"] += 1       # the shop corrected one line
    matched = modified = inserted = 0
    for doc in docs:
        result = loaded.replace_one({"_id": doc["_id"]}, doc, upsert=True)
        matched += result.matched_count
        modified += result.modified_count
        inserted += result.upserted_id is not None
    print("(c) run", run, "matched", matched, "modified", modified,
          "upserted", inserted, "in loaded", loaded.count_documents({}))
~~~

~~~text
(a) run 1 1194
(a) run 2 2388
(b) run 1 1194
(b) run 2 refused after 0
(b) run 2 1194
(c) run 1 matched 0 modified 0 upserted 1194 in loaded 1194
(c) run 2 matched 1194 modified 0 upserted 0 in loaded 1194
(c) run 3 matched 1194 modified 1 upserted 0 in loaded 1194
~~~

**(a)** stores December's 1,194 orders twice: each new dictionary got a new `ObjectId`. **(b)** is refused at its
first document on the second run, inserts 0, and keeps the 1,194. **(c)** inserts the 1,194 on the first run; the
second matches each of them and modifies none; the third modifies only the corrected order.

1. Load (c), with the order's number as `_id`. Not (b): had the failed run stored the file's first 597 documents, the
   resend would be refused at its first document and insert none of the 597 after them. Those orders would be
   missing, behind the same error a harmless resend gives.
2. Load (c): a resend changes nothing and a correction is taken, while (b) refuses the corrected order.
3. Load (a): a page view has no key of its own, so an `ObjectId` is the key; a resend would store the log twice, so
   the job must not send it again.
</details>
<!-- #endregion -->

## Summary

- MongoDB is a database server; pymongo's `MongoClient(URI)` reaches it, and with Atlas only the connection string
  changes. A database holds collections, a collection holds documents, and every document has a key, `_id`.
- An `_id` already in the collection is refused. A dictionary inserted without one gets a new `ObjectId`, so the same
  data read twice into new dictionaries becomes two documents: give `_id` the data's own key when it has one.
- A filter is a document. A text matches no document whose field holds a number, with no error, where SQL
  converts it: convert a value to the stored type before it reaches a filter.
- `find(filter, fields)` chooses the fields returned, `.sort([...])` orders the documents and `.limit(n)` keeps the
  first n; end a sort with `_id`, or documents equal in every sorted field come in an order MongoDB does not promise.
- `update_one` and `update_many` take a change of operators (`$set`, `$inc`) and report matched and modified;
  `replace_one` keeps the old `_id` and the new document's fields, nothing else; `delete_one` and `delete_many` report `deleted_count`.
- For a load that may run twice, `replace_one` with `upsert=True`, filtered on the data's own `_id`, makes a second
  run change nothing and a correction take effect.
- More practice by hand: [Exercise 1 of the exercise page](l19_exercises_mongodb_crud.qmd#exercise-1-basic) to
  [Exercise 7 of the exercise page](l19_exercises_mongodb_crud.qmd#exercise-7-advanced). Lesson 20 reads inside a document: the
  fields of an order's `lines`, and fields some documents lack.
