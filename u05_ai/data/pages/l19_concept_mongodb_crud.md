# Lesson 19: MongoDB Essentials: The Shop's Orders, Found, Changed and Deleted

## Learning objectives

By the end of this lesson you will be able to:

- **Query** a MongoDB collection from Python with pymongo: (a) write a filter as a document (a field's value, `$gt`, `$gte`, `$lt`, `$lte`, `$ne`, `$in`, several fields at once, `$or`) and count or list the documents it matches, checked against SQL's `WHERE` on the same data; (b) choose the fields returned, sort with a tiebreaker and limit the result. *(Apply)*
- **Change** a collection with pymongo and predict what each call reports: (a) insert documents with `insert_one` and `insert_many`, the `_id` given or made by pymongo, and say which inserts are refused; (b) update with `$set` and `$inc` through `update_one` and `update_many`, and delete with `delete_one` and `delete_many`, giving the matched, modified and deleted counts. *(Apply)*
- **Diagnose** a MongoDB query or change that gives a wrong answer or a refusal by its cause: a filter's value of another type than the stored one (no match, no error), a sort without a tiebreaker, `update_one` where several documents match, a whole document given to an update (refused) or to `replace_one` (the other fields lost), the same data inserted twice under made `_id`s. *(Analyze)*
- **Choose,** for a job that writes documents, each document's `_id` (a key from the data, or an `ObjectId` made by pymongo) and the operation (`insert_one` or `insert_many`, `update_one` or `update_many` with `$set` or `$inc`, `replace_one` with `upsert=True`), and justify the choice by what a second run of the job, a corrected document or a filter matching several documents would do. *(Evaluate)*

> **Where this sits:** the third lesson of Module 3. Lesson 18 read the shop's orders as documents in a file, with DuckDB; this lesson keeps them in MongoDB, where a program finds, changes and deletes them. Lesson 20 reads inside them.

> **Practice:** Lab --- MongoDB essentials · · Exercises with solutions

> **In class and afterwards.** Start the lab's Setup at the class's opening: in about a minute it installs MongoDB, starts the server and builds the shop's documents. The class goes through Why this matters and sections 1 to 4, with the lab's Steps 1 to 5. Before each quoted Step, a line asks you to run it and to predict its (a) first. This page quotes whole the cells it needs. For afterwards: **Three more things**, the common errors and the frequent question; the lab's two exercises; and the exercise page.

## Why this matters

**958, the number or the text.** Customer 958 has placed orders with the shop. Ask MongoDB for them with 958 the number: it finds them all, 49 orders. Ask with `"958"`, the text a web form sends: it finds 0, and says nothing. In Step 2 of the lab, DuckDB, asked the same two questions on the shop's tables, counts 49 both times.

Lesson 18 queried the orders in a file with DuckDB. A server keeps them so that clients can find, change and delete them in place. What MongoDB matches depends on what the code sends, and no rule checks a field's type there unless the collection is given rules (Lesson 18). So four questions. How does a client reach the server? What does a filter match? What does a change report? And what key keeps an order from going in twice? Section 1 connects and inserts, section 2 finds, section 3 changes and deletes, and section 4 chooses the key and the operation for a job.

## 1. MongoDB from Python

### A server, a client, a collection

MongoDB is a database server, as PostgreSQL is (Lesson 7): a program that keeps the data and answers the clients that connect to it. It stores documents (Lesson 18). A **database** holds **collections**, and a **collection** holds documents as a table holds rows, with no columns declared: each document names its own **fields**.

| PostgreSQL (Lesson 7) | MongoDB    |
|-----------------------|------------|
| server                | server     |
| database              | database   |
| table                 | collection |
| row                   | document   |

A client reaches the server through a **connection string**, which says where the server is. From Python the client is pymongo's `MongoClient(connection_string)`, and a document is a Python dictionary. `client.shop.orders` names the database `shop` and its collection `orders`; neither needs creating, since MongoDB makes them at the first insert. Setup, which you started at the opening, holds this cell: it starts the server on the Colab machine and connects to it.

``` python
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

``` text
MongoDB 8.0.40 answers at mongodb://localhost:27017
```

`mongod` is the server, started as a process of the Colab machine; `URI` is the connection string, `mongodb://localhost:27017`: the server on the same machine, at port 27017. `client` is the connection, and `orders` the collection the next steps fill. The server ends with the Colab session.

**MongoDB Atlas** is MongoDB's managed service: MongoDB runs the server in its cloud, and you reach it from anywhere. With Atlas, the connection string is the one Atlas gives you, of the form

``` python
URI = "mongodb+srv://USER:PASSWORD@CLUSTER.mongodb.net/"
```

with the capitals replaced by your user, password and cluster. Everything else in the code stays the same. How to set up Atlas is in Three more things.

### `_id`, the key

Every document has a field `_id`, its **key**: unique in its collection, checked at each insert, and the first field when the document comes back. A document inserted with an `_id` already in the collection is refused: `insert_one` raises `DuplicateKeyError`, and `insert_many` raises `BulkWriteError`. A dictionary inserted without `_id` gets one from pymongo, the client: a new `ObjectId`, a value pymongo makes for that document, and also adds to that dictionary.

Here is the toy this page traces by hand: five sections of a small university, in the collection `sections` of a database `toy`. Section 85's capacity is the text `"30"`, as a web form saved it; section 84 has one seat left, the last seat of Lesson 8 and Lesson 17.

**The toy: five sections in toy.sections**

``` python
sections = client.toy.sections
sections.insert_many([
    {"_id": 81, "course": "COMP3201", "term": "2026-01", "capacity": 13, "seats_left": 0},
    {"_id": 82, "course": "COMP3201", "term": "2026-08", "capacity": 13, "seats_left": 2},
    {"_id": 83, "course": "MATE3171", "term": "2026-08", "capacity": 30, "seats_left": 0},
    {"_id": 84, "course": "COMP3201", "term": "2026-08", "capacity": 13, "seats_left": 1},
    {"_id": 85, "course": "MATE3172", "term": "2026-08", "capacity": "30", "seats_left": 5},
])
```

Each part of this page starts from these five documents, except where it says it continues a sequence.

A new section, COMP4098 in term 2027-01, is inserted three times. The first time with `"_id": 84`, then twice with no `_id`. Each call writes its dictionary out, so each call sends a new dictionary:

``` python
try:
    sections.insert_one({"_id": 84, "course": "COMP4098", "term": "2027-01",
                         "capacity": 25, "seats_left": 25})
except DuplicateKeyError:
    print("refused")
sections.insert_one(
    {"course": "COMP4098", "term": "2027-01", "capacity": 25, "seats_left": 25})
sections.insert_one(
    {"course": "COMP4098", "term": "2027-01", "capacity": 25, "seats_left": 25})
```

| Call | What MongoDB does |
|----|----|
| `insert_one` with `"_id": 84` | refused: `DuplicateKeyError`, section 84 is already there |
| `insert_one`, no `_id` | inserted, its `_id` an `ObjectId` made by pymongo |
| `insert_one`, no `_id`, again | inserted, under another new `ObjectId` |

The collection now holds 7 documents, and 2 of them are the same COMP4098 section. Nothing refused the second copy: its `_id` was new, and `_id` is the only key MongoDB checks here. The data's own key, the section's number, as `_id` stopped the first call; made keys let the same data in twice.

`insert_many` inserts its list in the list's order and, by default, stops at the first refused document: the documents before it stay in the collection, and the ones after it are not inserted.

Run Step 1 of the lab now; predict its (a) first. `texts` holds the shop's 25,500 orders as JSON text, one a line of the file Setup wrote. The cell gives each order its number as `_id`, then tries an order number already there, then inserts the same file twice, with no `_id`, into another collection, `copies`:

``` python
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

``` text
25,500 inserted; 25,500 in the collection
fields: ['_id', 'ordered_on', 'customer_id', 'lines']
1 2023-01-01 958 4 lines
refused: E11000 duplicate key error collection: shop.orders
copies: 51,000 documents, 2 with order_id 1, _id a ObjectId
```

All 25,500 orders went in, each under its own number. Order 1 comes back with `_id` first, though the code set it last. Order 25500 was already there, so the second insert of it was refused; MongoDB's message starts with E11000, its code for a duplicate key. In `copies`, every order is there twice, 51,000 documents, and order 1 is two documents: pymongo gave each new dictionary its own `ObjectId`, and nothing else in those documents is a key.

## 2. Finding documents

### A filter is a document

A **filter** is a document that says which documents to take: it lists what they must hold.

- `{"field": value}` takes the documents whose field holds that value.
- Several fields, `{"f": a, "g": b}`, take the documents that hold all of them, as `AND` does in SQL.
- `{"field": {"$gt": v}}` compares: `$gt` is greater than, `$gte` greater or equal, `$lt` less than, `$lte` less or equal, `$ne` not equal, and `{"$in": [a, b]}` one of the values in the list.
- `{"$or": [filter, filter]}` takes the documents that match either filter.
- `{"field": None}` takes the documents whose field holds `null`, and `{}` takes every document.

Three calls take a filter. `find(filter)` gives the documents one by one, `find_one(filter)` gives one document, or `None` if none matches, and `count_documents(filter)` gives how many match. Here are five filters on the toy:

``` python
in_term = {"term": "2026-08"}
open_in_term = {"term": "2026-08", "seats_left": {"$gt": 0}}
full_or_3172 = {"$or": [{"seats_left": 0}, {"course": "MATE3172"}]}
mate = {"course": {"$in": ["MATE3171", "MATE3172"]}}
every = {}
for doc in sections.find(open_in_term):
    print(doc["_id"])
```

| Filter         | SQL's `WHERE` (Lesson 1)                | `_id`s matched     |
|----------------|-----------------------------------------|--------------------|
| `in_term`      | `term = '2026-08'`                      | 82, 83, 84, 85     |
| `open_in_term` | `term = '2026-08' AND seats_left > 0`   | 82, 84, 85         |
| `full_or_3172` | `seats_left = 0 OR course = 'MATE3172'` | 81, 83, 85         |
| `mate`         | `course IN ('MATE3171', 'MATE3172')`    | 83, 85             |
| `every`        | no `WHERE`                              | 81, 82, 83, 84, 85 |

The four sections of term 2026-08 are 82 to 85. Of them, 82, 84 and 85 have seats left (2, 1 and 5); 83 has none. Sections 81 and 83 hold 0 seats and 85 is MATE3172, so the `$or` takes 81, 83 and 85. The `$in` takes the two MATE courses, and `{}` takes all five. The loop prints 82, 84 and 85, and `sections.count_documents(in_term)` gives 4.

### A value of another type matches nothing

A filter compares its value with the stored value of the same type. Section 85's capacity is the text `"30"`, and three filters on capacity show what that does:

| Filter                       | `_id`s matched |
|------------------------------|----------------|
| `{"capacity": 30}`           | 83             |
| `{"capacity": "30"}`         | 85             |
| `{"capacity": {"$gte": 20}}` | 83             |

The number 30 matches section 83 only, and the text `"30"` section 85 only. `$gte` 20 skips section 85: `$gt`, `$gte`, `$lt` and `$lte` skip a stored value of another type, `null` included, with no error. Numbers compare as numbers whatever their kind: `5.0` matches a stored `5`. No error either when the insert stored a text: MongoDB checks no field's type when a document is written, unless the collection declares rules (Lesson 18). So the filter's value must have the type the documents hold, and nothing tells you when it does not.

Run Step 2 of the lab now; predict its (a) first. It asks six questions twice, in MongoDB on `orders` and in DuckDB on the shop's table `orders`, which Setup loaded into `con`:

``` python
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

``` text
question                MongoDB   DuckDB
customer 958                 49       49
customer '958' (text)         0       49
guests                    1,574    1,574
August 2025               1,593    1,593
958 in 2025                  13       13
958 or 2786                  81       81
```

Every count is DuckDB's but one: the text `'958'`. DuckDB converts the text to the column's type, an integer (Lesson 7), and counts 49; MongoDB does not convert, and counts 0. The guests are the orders whose `customer_id` holds `null`, found with `None` in the filter. August 2025 is a half-open range of dates kept as text, `[2025-08-01, 2025-09-01)`.

### The fields returned, an order, a limit

`find(filter, {"field": 1, ...})` returns only the fields named, and `_id` with them unless the second document says `"_id": 0`. That second document is a **projection**. On the toy, `sections.find({}, {"seats_left": 1})` gives documents such as `{"_id": 81, "seats_left": 0}`, and `sections.find({}, {"_id": 0, "seats_left": 1})` gives `{"seats_left": 0}`.

`.sort([("field", 1), ("_id", 1)])` orders the documents by the first field, ascending (1) or descending (-1), then, among those equal in it, by the next. `.limit(n)` keeps the first n. Without `sort`, MongoDB promises no order, as a query without `ORDER BY` promised none in Lesson 15. And documents equal in every sorted field come in an order MongoDB does not promise either. So a sort ends with a field that no two documents share, `_id`, which decides between them: the tiebreaker of Lesson 13.

``` python
by_seats = [("seats_left", 1), ("_id", 1)]
print([doc["_id"] for doc in sections.find().sort(by_seats)])
print([doc["_id"] for doc in sections.find().sort(by_seats).limit(2)])
```

    [81, 83, 84, 82, 85]
    [81, 83]

Sections 81 and 83 both hold 0 seats left; `_id` puts 81 first. Then 84 (1), 82 (2) and 85 (5). With `.limit(2)`, the first two are 81 and 83. Sorted by `seats_left` alone, the two tied at 0 could come in either order, and a `.limit(1)` could return either one.

Ascending, `null` comes before any number; descending, it comes after every number. The toy holds no `null`; Exercise 6 of the exercise page tries it on the earthquakes.

Run Step 3 of the lab now; predict its (a) first. It lists customer 501's orders by date, finds the last date, and the last three orders:

``` python
by_date = [("ordered_on", 1), ("_id", 1)]           # the date, then the key
for doc in orders.find({"customer_id": 501}, {"ordered_on": 1}).sort(by_date):
    print(doc)
last = orders.find_one({}, sort=[("ordered_on", -1)])["ordered_on"]
print(last, "holds", orders.count_documents({"ordered_on": last}), "orders")
latest = orders.find({}, {"_id": 1}).sort([("ordered_on", -1), ("_id", -1)])
print("the last three:", [doc["_id"] for doc in latest.limit(3)])
```

``` text
{'_id': 3433, 'ordered_on': '2023-07-25'}
{'_id': 6013, 'ordered_on': '2023-11-20'}
{'_id': 6017, 'ordered_on': '2023-11-20'}
{'_id': 6999, 'ordered_on': '2023-12-31'}
{'_id': 8762, 'ordered_on': '2024-03-19'}
{'_id': 17848, 'ordered_on': '2025-04-05'}
{'_id': 24525, 'ordered_on': '2025-12-06'}
2025-12-31 holds 27 orders
the last three: [25500, 25499, 25498]
```

The fields returned are `_id` and `ordered_on`, the one named. Customer 501's orders 6013 and 6017 share 2023-11-20, and `_id` puts 6013 first. The last date, 2025-12-31, holds 27 orders, so the last three by date alone are three of 27; with `_id` descending after the date, they are 25500, 25499 and 25498.

## 3. Changing documents

### `update_one`, `update_many`: matched and modified

`update_one(filter, change)` applies the change to one document the filter matches, and `update_many(filter, change)` to every one. The change is a document of operators. `{"$set": {"field": value}}` gives fields their values, adding a field a document lacks, and `{"$inc": {"field": n}}` adds n to a number. The result counts the documents **matched** (`matched_count`) and those **modified** (`modified_count`). A document set to the value it already holds is matched, not modified.

On the toy, these five calls run one after another:

``` python
take = {"$inc": {"seats_left": -1}}
sections.update_one({"_id": 84, "seats_left": {"$gt": 0}}, take)      # 1
sections.update_one({"_id": 84, "seats_left": {"$gt": 0}}, take)      # 2
opened = {"$set": {"open": True}}
sections.update_many({"term": "2026-08"}, opened)                       # 3
sections.update_many({"term": "2026-08"}, opened)                       # 4
sections.update_one({"term": "2026-08"}, {"$set": {"room": "CN-201"}})  # 5
```

| Call | What it does                  | Matched | Modified |
|------|-------------------------------|---------|----------|
| 1    | takes section 84's last seat  | 1       | 1        |
| 2    | the same again                | 0       | 0        |
| 3    | opens the sections of 2026-08 | 4       | 4        |
| 4    | the same again                | 4       | 0        |
| 5    | gives one of them a room      | 1       | 1        |

Call 1 matches section 84, which has a seat left, and takes it: 1 seat becomes 0. Call 2 finds no seat: `seats_left` is 0, so the filter matches nothing, and nothing changes, with no error. The filter checks the seat and `$inc` takes it in one operation on one document, the conditional `UPDATE` of Lesson 8:

``` sql
UPDATE sections SET seats_left = seats_left - 1
WHERE section_id = 84 AND seats_left > 0;
```

Call 3 adds the field `open`, `True`, to the four sections of 2026-08: 4 matched, 4 modified. Call 4 matches the same four, but each already holds `True`: 4 matched, 0 modified. Call 5 matches four sections, and `update_one` changes one of them; which one is not promised. To change all four, use `update_many`.

Run Step 4 of the lab now; predict its (a) first. Its cell also sends a whole document to an update, the subject of the next part, where it is quoted.

### A whole document: refused, or replaced

An update's change must hold operators. Given a plain document, `update_one({"_id": 85}, {"capacity": 30})`, pymongo refuses it before anything is sent: it raises `ValueError`, `update only works with $ operators`. To fix section 85's capacity, the change is `{"$set": {"capacity": 30}}`.

`replace_one(filter, document)` does take a plain document: it puts the document in place of the one matched, keeping only the old one's `_id`. A field the new document leaves out is lost. On the toy, `replace_one({"_id": 85}, {"capacity": 30})` leaves section 85 as

``` python
{"_id": 85, "capacity": 30}
```

Its course, term and seats left are gone.

With `upsert=True`, a call that matches nothing inserts instead, and the result's `upserted_id` holds the new document's `_id`. That is an **upsert**: an update, or an insert when nothing matches. A call that matches replaces or changes the document as before. Here section 86, not in the toy, is sent twice:

``` python
sections.replace_one({"_id": 86},
                     {"_id": 86, "course": "COMP4098", "term": "2027-01",
                      "capacity": 25, "seats_left": 25},
                     upsert=True)
```

| Run | Matched | Modified | `upserted_id` |
|-----|---------|----------|---------------|
| 1   | 0       | 0        | 86            |
| 2   | 1       | 0        | `None`        |

The first run matches nothing and inserts section 86. The second matches it and replaces it with the same document: matched 1, modified 0, nothing inserted. Filtered on `_id`, with a replacement that holds that `_id`, the same call run twice leaves one document.

`update_one` with `upsert=True` builds the document it inserts from the filter's equalities and the operators. `update_one({"_id": 87}, {"$set": {"course": "COMP4098", "seats_left": 25}}, upsert=True)` matches nothing and inserts

``` python
{"_id": 87, "course": "COMP4098", "seats_left": 25}
```

the filter's `_id` and the `$set`'s fields.

Filtered on another field, an upsert can insert again. This call matches nothing and inserts its document, which holds no `course`, under a new `ObjectId`:

``` python
sections.replace_one({"course": "MATE4031"},
                     {"term": "2027-01", "seats_left": 25},
                     upsert=True)
```

Run again, the filter still matches nothing, so it inserts a second document. `replace_one` does not copy the filter's field into the document it inserts.

An `$inc` on the field the filter reads does the same harm another way. In `counter`, a new collection of the toy's database, this call runs twice:

``` python
counter = client.toy.counter
counter.update_one({"count": 0}, {"$inc": {"count": 1}}, upsert=True)
```

The first run matches nothing, so it inserts a document built from the filter's `"count": 0` and the `$inc`: `{"count": 1}`, under a new `ObjectId`. The second run asks again for `count` 0, but the one document holds 1: the filter matches nothing, and a second `{"count": 1}` is inserted. Either way, the filter does not match what was inserted, and each run inserts again.

Here is Step 4's cell, which you have run. It sets a status on order 25500 twice, archives the orders of 2023 with `update_one`, then with `update_many`, sends a whole document to `update_one`, and replaces order 25499:

``` python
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

``` text
set once     matched     1   modified     1
set again    matched     1   modified     0
update_one   matched     1   modified     1
update_many  matched 7,000   modified 6,999
refused: update only works with $ operators
{'_id': 25499, 'status': 'shipped'}
```

Order 25500 is matched twice and modified once: the second time it already holds `"shipped"`. The orders of 2023 are 7,000, but `update_one` archived one of them, and `update_many` modified the other 6,999. The plain document is refused. `replace_one` leaves order 25499 with its `_id` and `status` only: its date, customer and lines are gone.

### Deleting

`delete_one(filter)` removes one document the filter matches and `delete_many(filter)` every one. The result's `deleted_count` says how many. A filter that matches nothing deletes 0, with no error, and `{}` matches every document. On the toy, one after another:

``` python
print(sections.delete_many({"term": "2026-01"}).deleted_count)
print(sections.delete_many({"term": "2025-08"}).deleted_count)
print(sections.delete_one({"term": "2026-08"}).deleted_count)
print(sections.delete_many({}).deleted_count)
```

| Call                               | Deleted |
|------------------------------------|---------|
| `delete_many({"term": "2026-01"})` | 1       |
| `delete_many({"term": "2025-08"})` | 0       |
| `delete_one({"term": "2026-08"})`  | 1       |
| `delete_many({})`                  | 3       |

Term 2026-01 holds section 81 only. No section is of 2025-08: 0 deleted, and no error. `delete_one` removes one of the four sections of 2026-08, which one not promised. The three left all go with `{}`.

Run Step 5 of the lab now; predict its (a) first. It deletes order 25499 twice, then the first week of orders:

``` python
print("delete_one:", orders.delete_one({"_id": 25499}).deleted_count)
print("again:     ", orders.delete_one({"_id": 25499}).deleted_count)
week1 = {"ordered_on": {"$lt": "2023-01-08"}}
print("first week:", orders.delete_many(week1).deleted_count)
print(f"{orders.count_documents({}):,} left")
```

``` text
delete_one: 1
again:      0
first week: 181
25,318 left
```

Order 25499 goes the first time; the second time nothing matches, and 0 is deleted. The first week, the dates before 2023-01-08, held 181 orders. Of the 25,500 orders, $25{,}500 - 1 - 181 = 25{,}318$ are left.

## 4. Which key, which operation

Choose the key and the operation by what a second run of the job and a correction must do. Give `_id` the data's own key when there is one: a second insert of the same thing is then refused, and a `replace_one` with `upsert=True` filtered on that `_id` makes a second run change nothing and a correction take effect. An `ObjectId` suits records with no key of their own, where each event is a new document; but then a second run of the job stores them twice. Change some fields with `$set`, and send a whole document only where the whole is meant. Use `update_one` where the filter names one document, by its `_id`.

A library has three jobs that write to MongoDB:

| Job | `_id` | Operation | Why |
|----|----|----|----|
| `catalogue`: a weekly file of every book, some records corrected | the ISBN | `replace_one` on the ISBN, `upsert=True` | run twice, one copy of each book; a correction is taken; a book left out of the file stays, since nothing deletes it |
| `entries`: the reading room's door, each entry a time | an `ObjectId` | `insert_one` | an entry has no key of its own; one sent twice is stored twice, so the door must not resend |
| `members`: a member's new email | hers, unchanged | `update_one` on her `_id`, `$set` | `replace_one` with only the email would drop her other fields |

Exercise 2 of the lab measures the first kind of job on the shop. Another field can be made a key too: a unique index makes MongoDB check it at each write, as it checks `_id`.

## Three more things

**(1) Atlas, set up.** From MongoDB's pages on Atlas: you create a free cluster, then a database user with its password, then add the address you connect from to the project's IP access list; Atlas then gives you the `mongodb+srv://` connection string to copy. pymongo installs `dnspython` with itself, which that string needs. The password stays out of the notebook; Lesson 22 shows how.

**(2) A change of many documents.** MongoDB's page "Atomicity and Transactions" says that a write is atomic for one document: `update_many` changes each document as one operation, not the set. Stopped halfway, it leaves some documents changed and the others not.

**(3) Dates as text, and a dictionary inserted again.** `ordered_on` is text, as the file holds it. A date kept as text sorts as a date when written year-month-day with fixed digits, as `"2025-08-01"`: then `"2025-08-31" < "2025-09-01"` holds as text and as dates. Written day-month-year, it does not: `"01-09-2025"` (1 September) comes before `"02-08-2025"` (2 August) as text. MongoDB has a date type, which pymongo makes from Python's `datetime`; a `datetime` in a filter matches no date stored as text (section 2). Because `insert_one` adds the `_id` it made to the dictionary it was given (section 1), that same dictionary inserted again is refused.

## Common errors

1.  **A number sent as text.** `{"customer_id": "958"}` counts 0 orders, with no error. Send the stored type: `{"customer_id": 958}` counts 49 (Why this matters).

2.  **A limit after a sort with ties.** `.sort([("seats_left", 1)]).limit(1)` returns section 81 or section 83, tied at 0. End the sort with `_id`: `.sort([("seats_left", 1), ("_id", 1)])` (section 2).

3.  **`update_one` for all the sections of a term.** `update_one({"term": "2026-08"}, ...)` matches 1 and changes one of four. Use `update_many` (section 3).

4.  **A whole document to an update.** `update_one({"_id": 85}, {"capacity": 30})` is refused; `replace_one` with it loses the course, the term and the seats left. Use `{"$set": {"capacity": 30}}` (section 3).

5.  **`delete_many({})` meant as "delete nothing".** `{}` matches every document, and every one is deleted. To delete nothing, make no call.

6.  **A load run twice with made `_id`s.** Every document is stored twice: Step 1's `copies` held 51,000 documents for 25,500 orders. Give `_id` the data's key (section 1).

## A frequent question

**Is `find` just SQL's `SELECT`?** For one collection, almost. The filter is the `WHERE`, the fields returned are the column list, `sort` and `limit` are `ORDER BY` and `LIMIT`, `update_many` is `UPDATE` and `delete_many` is `DELETE`. Step 2's six questions, each both ways:

| Question | SQL's `WHERE` | pymongo's filter |
|----|----|----|
| customer 958 | `customer_id = 958` | `{"customer_id": 958}` |
| customer '958' (text) | `customer_id = '958'` | `{"customer_id": "958"}` |
| guests | `customer_id IS NULL` | `{"customer_id": None}` |
| August 2025 | `ordered_on >=` `'2025-08-01'` `AND` `ordered_on <` `'2025-09-01'` | `{"ordered_on":` `{"$gte":` `"2025-08-01",` `"$lt":` `"2025-09-01"}}` |
| 958 in 2025 | `customer_id = 958` `AND` `ordered_on >= '2025-01-01'` | `{"customer_id": 958,` `"ordered_on":` `{"$gte": "2025-01-01"}}` |
| 958 or 2786 | `customer_id = 958` `OR` `customer_id = 2786` | `{"$or": [{"customer_id": 958},` `{"customer_id": 2786}]}` |

Two things differ. `find` reads one collection and has no join: an order's document already holds its lines (Lesson 18). And no type is checked or converted: with no rules declared, MongoDB stores what it is sent and compares a filter's value as sent, so the second row counts 49 in DuckDB and 0 in MongoDB. Questions across many documents, such as totals by customer or one row for each line of an order, go through `aggregate` and `$unwind`, in Lesson 20.

## Exercises

- In the lab, after its five steps, two tasks: *questions and changes of your own* (Exercise 1 of the lab), finds and changes you write on the shop's orders, and *a load run twice* (Exercise 2 of the lab), the same file loaded under made keys and under the order's key.
- In the exercises with solutions, all by hand:
  - *Finding documents*: Exercise 1 of the exercise page, which earthquakes match, and Exercise 2 of the exercise page, writing the finds.
  - *Changing documents*: Exercise 3 of the exercise page, what each change reports, and Exercise 4 of the exercise page, rooms and their keys.
  - *What went wrong*: Exercise 5 of the exercise page, four calls that went wrong, and Exercise 6 of the exercise page, true or false.
  - *Which key, which operation*: Exercise 7 of the exercise page, a clinic's appointments.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Database, collection, connection string** | reaching MongoDB from Python | `MongoClient(URI)`; `client.shop.orders` the collection `orders` of the database `shop`, made at the first insert; a document a Python dictionary; for Atlas, only the string changes |
| **`_id`, `ObjectId`** | each insert | the key: unique in its collection, checked at each insert; an `_id` already there is refused; a dictionary without one gets a new `ObjectId` from pymongo |
| **Filter, `find`, `count_documents`** | which documents | `{"field": value}`; several fields, all of them; `$gt`, `$gte`, `$lt`, `$lte`, `$ne`, `$in`; `$or`; `None` matches `null`; `{}` every document |
| **A value's type in a filter** | a filter that matches nothing | the text `"958"` matches no number 958; `$gt` and its kin skip other types, `null` too; no type checked at the write unless the collection declares rules |
| **Projection, sort, limit** | the fields returned, an order | `find(filter, {"field": 1})`, `_id` too unless `"_id": 0`; `.sort([...])` ending with `("_id", 1)`; `.limit(n)`; ascending, `null` first |
| **Update, delete, matched, modified** | changing documents | `update_one`, `update_many` with `$set`, `$inc`; matched and modified, a document already holding the value not modified; `delete_one`, `delete_many`, `deleted_count` |
| **`replace_one`, upsert** | a whole document | an update needs operators; `replace_one` keeps the old `_id` and the new document's fields, nothing else; `upsert=True` inserts when nothing matches |
| **Which `_id`, which operation** | a job that writes | the data's key as `_id`, `replace_one` with `upsert=True`; an `ObjectId` for records with no key; `$set` for some fields |

## Key points

- A filter is a document: `{"field": value}` matches the documents whose field holds that value, several fields must all hold, `{"$gt": v}` and its kin compare, `{"$or": [...]}` takes either, and `{}` matches every document; `.sort([...])` with `_id` last breaks ties, `.limit(n)` keeps the first n.
- `update_one` applies `$set` or `$inc` to one matching document and `update_many` to all of them; the result counts matched and modified documents, and a document already holding the value is matched but not modified; `delete_one` and `delete_many` report what they deleted, 0 when nothing matched; an update needs operators (a plain document is refused), and `replace_one` keeps `_id` and what the new document holds, nothing else.
- A filter's value must have the stored type: the text "958" matches no number 958, and a filter that matches nothing is no error; nor does MongoDB check a field's type at the write, unless the collection declares rules (Lesson 18).
- Give `_id` the data's own key when there is one: a second insert is then refused, and `replace_one` filtered on that `_id` with `upsert=True` makes a second run leave the same documents and a correction take effect (a document left out of a resend stays); pymongo gives each new dictionary without `_id` a new `ObjectId`, so a job that inserts its file again stores everything twice.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **MongoDB's manual:** MongoDB CRUD Operations, inserting, finding, updating and deleting; Query Documents, filters and their operators; Documents, what a document may hold and its `_id`; Atomicity and Transactions, what one write changes at once; and Connection Strings, the `mongodb://` and `mongodb+srv://` forms.
- **PyMongo's documentation:** PyMongo, the client this lesson uses, with its own guides to each operation.
- **Atlas:** Free Cluster, how to create the free cluster of Three more things.
