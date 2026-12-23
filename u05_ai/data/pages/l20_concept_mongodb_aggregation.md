# Lesson 20: Advanced Document Querying: Inside the Shop's Orders, Stage by Stage

## Learning objectives

By the end of this lesson you will be able to:

- **Query** documents that hold arrays and embedded documents from pymongo: (a) reach inside them with dot notation (a field of an embedded document, a field of any element of an array, an element by its position counted from 0) and ask several conditions of one element with `$elemMatch`; (b) find the documents whose field holds `null` or is not there, with `None`, `$exists` and `$ne`, and check each count against SQL's. *(Apply)*
- **Answer** a question with a pipeline written stage by stage beside its SQL, and check it against DuckDB: (a) `$match`, `$unwind`, `$project` with a computed field, `$sort` and `$limit`; (b) `$group` with `$sum` and `$avg`, a `$match` on the groups (SQL's `HAVING`), and `$count`. *(Apply)*
- **Diagnose** a query or a pipeline that gives a wrong answer by its cause: conditions met by different elements, a position counted from 1, a condition on an array of values met by any element, a `$match` before `$unwind` that keeps a document's other elements, elements counted for documents, documents that `$unwind` drops (an empty or missing array), a field's name written without `$`, `null` and a missing field taken for each other. *(Analyze)*
- **Choose,** for a question about documents that hold arrays, the pipeline that answers it (the filter before or after `$unwind`, documents or elements counted, one `$group` or two), and justify the choice by what each stage keeps and by the question's grain, checked against SQL. *(Evaluate)*

> **Where this sits:** the last lesson of Module 3. Lesson 19 kept the shop's orders in MongoDB and found, changed and deleted them by their top-level fields; this lesson reads inside them, into their lines, and answers questions through stages. Module 4 turns to security and data access.

> **Practice:** Lab --- Advanced document querying · · Exercises with solutions

> **In class and afterwards.** Start the lab's Setup at the class's opening: it installs MongoDB, starts the server and loads the shop's orders, as in Lesson 19. The class goes through Why this matters and sections 1 to 4, with the lab's Steps 1 to 5. Before each quoted Step, a line asks you to run it and to predict its (a) first. This page quotes whole the cells it needs. For afterwards: **Three more things**, the common errors and the frequent question; the lab's two exercises; and the exercise page.

## Why this matters

**Paper, five units or more.** How many of the shop's orders hold a line of Paper of 5 units or more? Ask MongoDB with a condition on the lines' category and one on their quantity: it answers 921. Ask DuckDB on the tables: it answers 523. Neither gives an error. In Step 1 of the lab you see both numbers, and another filter, `$elemMatch`, that gives 523.

Lesson 19 kept to top-level fields: `customer_id`, `ordered_on`. A question about the lines reaches inside the order's array, and a question that adds or counts lines goes through stages. Lesson 18 asked such questions of a file, with DuckDB and `unnest`; here MongoDB answers them where the orders are kept. A filter or a pipeline that answers another question than yours runs and returns a number all the same. So three questions. What does a condition on an array match? What does each stage keep? And which answer was asked for? Section 1 reaches inside a document, section 2 builds pipelines, section 3 follows what each stage keeps, and section 4 chooses the pipeline for a question.

## 1. Inside a document

### Dot notation: into the lines

A filter reaches inside a document by naming a path, the names joined by dots. `"field.sub"` is a field of an embedded document: an earthquake's magnitude, stored inside its `properties`, is `"properties.mag"` (Exercise 1 on the exercise page uses it). `"array.field"` is that field in each element of an array, and a condition on it matches a document when **at least one** element meets it. `"array.i.field"` is the field of the element at position $i$, counted from 0:

``` python
{"lines.category": "Paper"}        # some line of the order holds Paper
{"lines.0.category": "Paper"}      # the first line holds Paper
{"lines.quantity": {"$gte": 5}}    # some line has 5 units or more
```

The comparisons of Lesson 19 (`$gt`, `$gte`, `$lt`, `$lte`) work on such a path the same way: some element must meet them. DuckDB's `l[i]` counts from 1 (Lesson 18); MongoDB's positions count from 0, so `"lines.1.category"` is the **second** line's category.

To see it by hand, here is a toy shop: five orders in the collection `orders` of a database `toy`, written as Python dictionaries. Order 3's `customer_id` holds `null`, order 4 has no `customer_id` at all, and order 5's `lines` is empty.

``` python
{"_id": 1, "customer_id": 7, "lines": [
    {"product": "Gel pen", "category": "Pens", "quantity": 6, "price_paid": 2},
    {"product": "Copy paper", "category": "Paper", "quantity": 1, "price_paid": 5}
]}
{"_id": 2, "customer_id": 9, "lines": [
    {"product": "Copy paper", "category": "Paper", "quantity": 5, "price_paid": 5}
]}
{"_id": 3, "customer_id": None, "lines": [
    {"product": "Folder", "category": "Folders", "quantity": 2, "price_paid": 3},
    {"product": "Card stock", "category": "Paper", "quantity": 2, "price_paid": 4.5}
]}
{"_id": 4, "lines": [
    {"product": "Gel pen", "category": "Pens", "quantity": 2, "price_paid": 2}
]}
{"_id": 5, "customer_id": 7, "lines": []}
```

The same toy as two tables, for the SQL beside each answer. `line` numbers an order's lines from 1, as Lesson 18's `lines[1]` did; the `NULL` in `orders` stands for both order 3's `null` and order 4's missing field.

| order_id | customer_id |
|---------:|------------:|
|        1 |           7 |
|        2 |           9 |
|        3 |      `NULL` |
|        4 |      `NULL` |
|        5 |           7 |

| order_id | line | product    | category | quantity | price_paid |
|---------:|-----:|------------|----------|---------:|-----------:|
|        1 |    1 | Gel pen    | Pens     |        6 |       2.00 |
|        1 |    2 | Copy paper | Paper    |        1 |       5.00 |
|        2 |    1 | Copy paper | Paper    |        5 |       5.00 |
|        3 |    1 | Folder     | Folders  |        2 |       3.00 |
|        3 |    2 | Card stock | Paper    |        2 |       4.50 |
|        4 |    1 | Gel pen    | Pens     |        2 |       2.00 |

Four filters on the toy, each with the `_id`s it matches, and beside it the `WHERE` of the same question in SQL, `SELECT DISTINCT order_id FROM lines WHERE ...`:

| Filter | SQL's `WHERE` | `_id`s matched |
|----|----|----|
| `{"lines.category": "Paper"}` | `category = 'Paper'` | 1, 2, 3 |
| `{"lines.0.category": "Paper"}` | `category = 'Paper' AND line = 1` | 2 |
| `{"lines.1.category": "Paper"}` | `category = 'Paper' AND line = 2` | 1, 3 |
| `{"lines.quantity": {"$gte": 5}}` | `quantity >= 5` | 1, 2 |

Order 1 matches the first filter by its second line, Copy paper, and order 3 by its Card stock. Only order 2 has Paper at position 0; orders 1 and 3 have it at position 1. Order 1 meets `$gte` with its 6 Gel pens, order 2 with its 5 units of Copy paper. Order 5, its array empty, matches none of the four: with no element, no element meets the condition.

An array of plain values works the same way: on an earthquake's `"geometry.coordinates"`, a list of three numbers, the filter `{"geometry.coordinates": {"$gt": 15}}` is met when **any** of its values is above 15, whichever of the three it is.

### One line, or two: `$elemMatch`

Two conditions on fields of the same array, written as two fields of a filter, are each met by **some** element, and not necessarily the same one. `$elemMatch` asks one element to meet them all:

``` python
# each condition met by some line
{"lines.category": "Paper", "lines.quantity": {"$gte": 5}}
# one line meets both
{"lines": {"$elemMatch": {"category": "Paper", "quantity": {"$gte": 5}}}}
```

On the toy, the first filter matches orders 1 and 2, the second only order 2. Order 1's Paper line has 1 unit, and its Gel pen line has 6: the first condition is met by one line and the second by the other. Order 2's one line meets both.

SQL's `WHERE` asks one row at a time, so on the `lines` table it is the `$elemMatch` question. The separate form is `lines` read twice, under two names (the aliases of Lesson 11), one row for each condition:

``` sql
-- one line meets both: $elemMatch            -> 2
SELECT DISTINCT order_id FROM lines
WHERE category = 'Paper' AND quantity >= 5;

-- a line for each condition: the separate form -> 1, 2
SELECT DISTINCT a.order_id
FROM lines AS a JOIN lines AS b ON b.order_id = a.order_id
WHERE a.category = 'Paper' AND b.quantity >= 5;
```

The same holds for two conditions on **one** field of an array. `{"lines.quantity": {"$gt": 2, "$lt": 5}}` matches order 1: its 6 units are above 2 and its 1 unit is below 5, two different lines. `{"lines": {"$elemMatch": {"quantity": {"$gt": 2, "$lt": 5}}}}` matches no order of the toy, since no line has 3 or 4 units.

Run Step 1 of the lab now; predict its (a) first.

``` python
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

``` text
order 1's lines: ['Sketchbooks', 'Sketchbooks', 'Brushes', 'Backpacks']
question                  MongoDB   DuckDB
a line of Paper             5,574    5,574
first line Paper            2,796    2,796
Paper, 5 units or more        921      523
the same, $elemMatch          523      523
```

The first two questions agree: one condition, or a condition and a position, asks the same of MongoDB and of the `lines` table. The third row is the hook. The two conditions as separate fields count 921 orders in MongoDB, where DuckDB's one-row `WHERE` counts 523; `$elemMatch` asks MongoDB the one-row question and gets 523, DuckDB's count. The DuckDB position `line = 1` is MongoDB's position 0.

### `null`, or no field at all

A document may lack a field that the others hold: unless the collection is given rules, MongoDB checks no list of fields (Lesson 18). So "no customer" can be stored two ways, a field that holds `null` or a field that is missing, and a filter can tell them apart:

| Filter                                | Matches                   | On the toy |
|---------------------------------------|---------------------------|------------|
| `{"customer_id": None}`               | `null`, and missing       | 3, 4       |
| `{"customer_id": {"$exists": False}}` | missing only              | 4          |
| `{"customer_id": {"$exists": True}}`  | held, `null` included     | 1, 2, 3, 5 |
| `{"customer_id": {"$ne": None}}`      | a value other than `null` | 1, 2, 5    |

A comparison with a number skips both kinds, and `$ne` with a number keeps both:

| Filter                        | On the toy | Orders 3 and 4 |
|-------------------------------|------------|----------------|
| `{"customer_id": {"$gt": 0}}` | 1, 2, 5    | skipped        |
| `{"customer_id": {"$ne": 7}}` | 2, 3, 4    | kept           |

An equality or `$gt`, `$gte`, `$lt`, `$lte` with a number behaves as `$gt` does here; an ascending sort puts both kinds before every number. A projection shows the difference: with `{"customer_id": 1}`, order 3 comes back as `{"_id": 3, "customer_id": None}` and order 4 as `{"_id": 4}`, with no `customer_id` at all. A dotted path follows the same rule: `{"lines.product": None}` would also match a document with no `lines` field, but not one whose `lines` is empty, as order 5's.

SQL has one `NULL` for both: `SELECT order_id FROM orders WHERE customer_id IS NULL` gives 3 and 4, the `None` filter's orders, and no SQL condition tells them apart.

**On the shop,** Setup tells a small fiction: the guests' orders of 2025 lose their `customer_id`, as an app that leaves out an empty field would write them. Of the 1,574 guests' orders, 968 hold `null` and 606 have no field. DuckDB, from the same orders, has 1,574 `NULL`s.

Run Step 2 of the lab now; predict its (a) first.

``` python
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

``` text
None              1,574
$exists: False      606
$exists: True    24,894
$gt: 0           23,926
DuckDB IS NULL    1,574
{'_id': 14, 'ordered_on': '2023-01-01', 'customer_id': None}
{'_id': 15545, 'ordered_on': '2025-01-02'}
```

`None` counts the guests' orders of both kinds, 1,574, as DuckDB's `IS NULL` does. `$exists: False` counts only the 606 with no field; `$exists: True` counts every other order, the 968 that hold `null` among them. `$gt: 0` skips both kinds. The last two lines show one order of each kind, without its lines (the projection `{"lines": 0}` leaves `lines` out): order 14 prints `None`, order 15545 prints no `customer_id`.

## 2. The aggregation pipeline

### A pipeline, stage by stage

A filter picks documents; it cannot add up their lines or count them by customer. For that, MongoDB runs an **aggregation pipeline**: a list of stages, each a dictionary with one operator, each taking the documents the stage before gave and passing on new ones. The last stage's documents come back:

``` python
collection.aggregate([stage, stage, ...])
```

These stages read the collection and change nothing in it. Four of them do what four of SQL's clauses do:

- `$match` takes a filter, as `find` does;
- `$project` keeps, renames or computes fields: `{"order": "$_id"}`, or `{"$multiply": [a, b]}`;
- `$sort` takes a dictionary of fields, each with 1 (ascending) or -1 (descending);
- `$limit` keeps the first $n$.

Inside `$project` (and `$group`, below), a text that starts with `$` is a field's value: `"$_id"` is the document's `_id`, `"$lines.quantity"` the quantity of its lines. Without the `$`, the text is the text itself: `"_id"` is the three letters.

On the toy, the orders of customer 7, each as its number and its lines:

``` python
pipeline = [
    {"$match": {"customer_id": 7}},
    {"$project": {"_id": 0, "order": "$_id", "lines": 1}},
]
toy.orders.aggregate(pipeline)
```

| Stage | SQL | Documents out |
|----|----|----|
| `{"$match": {"customer_id": 7}}` | `WHERE customer_id = 7` | orders 1 and 5, whole |
| `{"$project": {"_id": 0, "order": "$_id", "lines": 1}}` | `SELECT order_id AS "order", ...` | 2: `order` (1, then 5) and `lines`, no `_id` |

Order 1 comes back before order 5, but with no `$sort`, MongoDB promises no order (Lesson 19); here the documents come back in the order they were inserted.

The stages and the SQL each one does, a row each:

| Stage      | SQL                                  | Where on this page       |
|------------|--------------------------------------|--------------------------|
| `$match`   | `WHERE`, and `HAVING` after `$group` | here, and `$group` below |
| `$unwind`  | `unnest`, a join with the elements   | `$unwind` below          |
| `$group`   | `GROUP BY`                           | `$group` below           |
| `$project` | the column list of `SELECT`          | here                     |
| `$sort`    | `ORDER BY`                           | here                     |
| `$limit`   | `LIMIT`                              | here                     |
| `$count`   | `count(*)`                           | section 3                |

One difference matters. SQL's clauses run in a fixed order, not the order they are written in (Lesson 1): `FROM`, `WHERE`, `GROUP BY`, `HAVING`, `SELECT`, `ORDER BY`, `LIMIT`. A pipeline's stages run in the order written, and the same stages in another order may answer another question (section 3).

### `$unwind`: a document for each line

`{"$unwind": "$lines"}` gives one document for each element of `lines`: that element in the array's place, and the document's other fields repeated. It is Lesson 18's `unnest`, and the rows of a join of the orders with their lines. The toy unwound: the first document out is order 1 with its first line in the array's place,

``` python
{"_id": 1, "customer_id": 7,
 "lines": {"product": "Gel pen", "category": "Pens",
           "quantity": 6, "price_paid": 2}}
```

An order whose array is empty, `null` or missing gives no document, as an inner join drops a row with no partner (Lesson 11). The longer form, the `path` form, keeps such a document once, with no `lines` field when the array was empty or missing, as a `LEFT JOIN` keeps a row:

``` python
{"$unwind": "$lines"}
{"$unwind": {"path": "$lines", "preserveNullAndEmptyArrays": True}}
```

| Stage | SQL | Documents out |
|----|----|----|
| `{"$unwind": "$lines"}` | an inner join of `orders` and `lines` | 6: `_id`s 1, 1, 2, 3, 3, 4 |
| `{"$unwind": {"path": "$lines", ...}}` | a `LEFT JOIN` | 7: the same six, and order 5 with no `lines` |

Order 5's empty array gives nothing in the first form, as no row of `lines` joins order 5; the second form keeps it.

**The three most valuable lines.** After `$unwind`, each document holds one line, so `$project` can compute its value, quantity times price paid; `$sort` orders by value, then by order, and `$limit` keeps three:

``` python
top3 = [
    {"$unwind": "$lines"},
    {"$project": {"_id": 0, "order": "$_id", "product": "$lines.product",
                  "value": {"$multiply": ["$lines.quantity",
                                          "$lines.price_paid"]}}},
    {"$sort": {"value": -1, "order": 1}},
    {"$limit": 3},
]
```

The six lines' values are $6 \times 2 = 12$, $1 \times 5 = 5$, $5 \times 5 = 25$, $2 \times 3 = 6$, $2 \times 4.5 = 9$ and $2 \times 2 = 4$, so the three largest are 25, 12 and 9:

| Stage | SQL | Documents out |
|----|----|----|
| `$unwind` | `FROM lines` (each row a line) | 6 |
| `$project` | `SELECT order_id AS "order", product, quantity * price_paid AS value` | 6, each with `order`, `product`, `value` |
| `$sort` | `ORDER BY value DESC, "order"` | the same 6, by value |
| `$limit` | `LIMIT 3` | order 2, Copy paper, 25.00;order 1, Gel pen, 12.00;order 3, Card stock, 9.00 |

``` sql
SELECT order_id AS "order", product, quantity * price_paid AS value
FROM lines
ORDER BY value DESC, "order"
LIMIT 3;
```

Run Step 3 of the lab now; predict its (a) first.

``` python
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

``` text
27 orders on 2025-12-31
59 documents after $unwind; 59 lines in DuckDB
25474 dict Scientific calculator, premium
25482 Solar calculator, premium   133.99
25476 Basic calculator, premium   114.99
25495 Backpack                     85.78
```

The 27 orders of the year's last day hold 59 lines, and `$unwind` gives 59 documents, as DuckDB's join gives 59 rows. The first unwound document's `lines` is a `dict`, one line in the array's place, no longer a list. The last three lines are the day's three most valuable lines, by the same stages as on the toy.

### `$group`: one document a group

`$group` is SQL's `GROUP BY`. It gives one document for each distinct value of its `_id` expression, with that value as its `_id`, and a field for each operator that sums up the group:

``` python
{"$group": {"_id": "$field", "name": {"$sum": "$other_field"}, ...}}
```

Each such operator is an **accumulator**: `{"$sum": 1}` counts the documents, `{"$sum": "$field"}` adds a field, `$avg` averages it, `$min` and `$max` give its least and greatest value. `"_id": None` makes one group of every document that reaches the stage. The documents whose `_id` expression is `null` or missing form one group, `_id` `None`, as SQL's `GROUP BY` puts the `NULL`s in one group (Lesson 12). A `$match` after `$group` filters the groups, on their fields, as `HAVING` does.

**Orders a customer, and lines a customer.** On the toy:

``` python
orders_each = [{"$group": {"_id": "$customer_id", "orders": {"$sum": 1}}}]
lines_each = [{"$unwind": "$lines"},
              {"$group": {"_id": "$customer_id", "lines": {"$sum": 1}}}]
```

|  `_id` | `orders` | `lines` |
|-------:|---------:|--------:|
| `None` |        2 |       3 |
|      7 |        2 |       2 |
|      9 |        1 |       1 |

The `None` group holds orders 3 and 4 together, the `null` and the missing `customer_id`; after `$unwind` it holds their 3 lines, Folder, Card stock and Gel pen. Customer 7's 2 is the same in both columns by chance: orders 1 and 5, then order 1's two lines, order 5's empty array dropped. In SQL:

``` sql
SELECT customer_id, count(*) AS orders FROM orders GROUP BY customer_id;

SELECT o.customer_id, count(*) AS lines
FROM orders AS o JOIN lines AS l ON l.order_id = o.order_id
GROUP BY o.customer_id;
```

**An empty group of values.** `$avg` skips `null` and missing values, and a group that has none averages to `null`, as SQL's `avg` gives `NULL` (Lesson 12); `{"$sum": "$field"}` gives 0 there. Keep order 5 with `preserveNullAndEmptyArrays` and group by `_id`:

``` python
[{"$unwind": {"path": "$lines", "preserveNullAndEmptyArrays": True}},
 {"$group": {"_id": "$_id", "units": {"$sum": "$lines.quantity"},
             "average": {"$avg": "$lines.quantity"}}}]
```

Order 5's document has `units` 0 and `average` `None`: its one document after `$unwind` has no `lines`, so there is no quantity to add or average.

**Sales by category, and a filter on the groups.** After `$unwind`, group the lines by category, with the units, the sales and the highest price paid:

``` python
value = {"$multiply": ["$lines.quantity", "$lines.price_paid"]}
by_category = [{"$unwind": "$lines"},
               {"$group": {"_id": "$lines.category",
                           "units": {"$sum": "$lines.quantity"},
                           "sales": {"$sum": value},
                           "top_price": {"$max": "$lines.price_paid"}}}]
```

| `_id`   |         `units` |                     `sales` | `top_price` |
|---------|----------------:|----------------------------:|------------:|
| Paper   | $1 + 5 + 2 = 8$ | $5 + 25 + 9 = 39$, so 39.00 |        5.00 |
| Pens    |     $6 + 2 = 8$ |     $12 + 4 = 16$, so 16.00 |        2.00 |
| Folders |               2 |                        6.00 |        3.00 |

Then `{"$match": {"sales": {"$gte": 15}}}` after the `$group` keeps Paper and Pens, the groups whose sales reach 15.00: SQL's `HAVING`.

``` sql
SELECT category, sum(quantity) AS units,
       sum(quantity * price_paid) AS sales, max(price_paid) AS top_price
FROM lines
GROUP BY category
HAVING sum(quantity * price_paid) >= 15;
```

Run Step 4 of the lab now; predict its (a) first.

``` python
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

``` text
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
```

The pipeline and the SQL give the same three categories of 2025, with the same units and sales. In `by_customer`, the largest group is `None`: the 1,574 guests' orders, the 968 that hold `null` and the 606 with no field, in one group, as DuckDB's `NULL` group would hold them.

## 3. What each stage keeps

Each stage passes on only what it keeps, and the stages after it see nothing else. A `$match` on an element's field **before** `$unwind` keeps whole documents, so the elements `$unwind` then gives include their other elements. **After** `$unwind`, it keeps the elements that meet it. And after `$unwind`, `{"$sum": 1}` and `$count` count elements, not documents: Lesson 11's fan-out, where a join repeats a row once for each partner.

On the toy, Paper's units, with one total for each pipeline:

``` python
paper = {"$match": {"lines.category": "Paper"}}
total = {"$group": {"_id": None, "units": {"$sum": "$lines.quantity"},
                    "documents": {"$sum": 1}}}
before = [paper, {"$unwind": "$lines"}, total]
after = [{"$unwind": "$lines"}, paper, total]
```

`before`, the `$match` first:

| Stage | SQL | Documents out |
|----|----|----|
| `paper` | a join with the orders that hold Paper | orders 1, 2, 3, whole |
| `$unwind` | each of their lines a row | 5: Gel pen and Copy paper (1), Copy paper (2), Folder and Card stock (3) |
| `total` | `sum(quantity)`, `count(*)` | units $6 + 1 + 5 + 2 + 2 = 16$, documents 5 |

`after`, the `$match` second:

| Stage | SQL | Documents out |
|----|----|----|
| `$unwind` | every line a row | 6, a line each |
| `paper` | `WHERE category = 'Paper'` | 3: Copy paper (1), Copy paper (2), Card stock (3) |
| `total` | `sum(quantity)`, `count(*)` | units $1 + 5 + 2 = 8$, documents 3 |

In SQL, `before` needs the orders that hold Paper first, a CTE (Lesson 14), then every line of those orders, joined back:

``` sql
-- before: every line of the orders that hold Paper   -> 16, 5
WITH paper_orders AS (
    SELECT DISTINCT order_id FROM lines WHERE category = 'Paper')
SELECT sum(l.quantity) AS units, count(*) AS documents
FROM paper_orders AS p JOIN lines AS l ON l.order_id = p.order_id;

-- after: the Paper lines                              -> 8, 3
SELECT sum(quantity) AS units, count(*) AS documents FROM lines
WHERE category = 'Paper';
```

Paper's units are 8. `before` adds order 1's Gel pens and order 3's Folders too, because its `$match` kept those orders whole.

**Counting orders.** The orders with Paper are counted before `$unwind`, by `[paper, {"$count": "orders"}]`: one document, `{"orders": 3}`. `{"$count": "name"}` gives one document holding the count, under the name given. After `$unwind`, group by the document's `_id` first, so that each order is one document again, then count (Step 5's (b) does it on the shop). The toy's `after` has 3 documents, the same as its 3 orders with Paper, **only because no toy order holds two Paper lines**. An order with two would count twice after `$unwind`, and once before.

Run Step 5 of the lab now; predict its (a) first.

``` python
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

``` text
$match, then $unwind  units 11,652   documents  5,944
$unwind, then $match  units  5,016   documents  2,307
orders of 2025 with Paper: 2,163
```

`$unwind, then $match` gives 5,016 units, Step 4's Paper row: the Paper lines of 2025. `$match, then $unwind` adds every line of the orders that hold Paper. Look at the `documents` of `$unwind, then $match`, 2,307, against the orders of 2025 with Paper, 2,163: on the shop they differ, unlike the toy. The 2,307 are Paper lines, and some orders hold more than one; the orders are 2,163.

## 4. Which pipeline answers the question

The question's grain decides, as it did for SQL's aggregates (Lesson 12): whole documents or elements, every element of a document or only those that meet the condition. Filter **before** `$unwind` when the question is about whole documents that hold such an element, the value of an order with Paper. Filter **after** it when the question is about those elements, the units of Paper sold. Count documents before `$unwind`. Filter the groups after `$group`. Then check the answer against SQL on the same data.

The toy's four questions:

| Question | Grain | Pipeline | Answer |
|----|----|----|----|
| How many orders hold Paper? | orders | `$match`, `$count` | 3 |
| *(wrong for it)* | lines | `$unwind`, `$match`, `$count` | 3, by chance: it counts Paper lines |
| How many units of Paper? | Paper lines | `$unwind`, `$match`, `$group` | 8 |
| The average value of an order with Paper? | orders, whole | `$match` before `$unwind`, group by `_id`, then by `None` with `$avg` | 19.00 |
| The average Paper value of such an order? | Paper lines, by order | `$match` after `$unwind`, group by `_id`, then by `None` with `$avg` | 13.00 |

The last two pipelines differ only in where `paper` stands:

``` python
value = {"$multiply": ["$lines.quantity", "$lines.price_paid"]}
per_order = {"$group": {"_id": "$_id", "value": {"$sum": value}}}
average = {"$group": {"_id": None, "average": {"$avg": "$value"}}}
whole = [paper, {"$unwind": "$lines"}, per_order, average]
paper_only = [{"$unwind": "$lines"}, paper, per_order, average]
```

`whole`, the `$match` first:

| Stage | SQL | Documents out |
|----|----|----|
| `paper` | a join with the orders that hold Paper | orders 1, 2, 3, whole |
| `$unwind` | each of their lines a row | 5 lines |
| `per_order` | `GROUP BY order_id`, `sum(quantity * price_paid) AS value` | `{"_id": 1, "value": 17}`,`{"_id": 2, "value": 25}`,`{"_id": 3, "value": 15.0}` |
| `average` | `avg(value)` | one document, `average` 19 |

`paper_only`, the `$match` second:

| Stage | SQL | Documents out |
|----|----|----|
| `$unwind` | every line a row | 6, a line each |
| `paper` | `WHERE category = 'Paper'` | 3 Paper lines |
| `per_order` | `GROUP BY order_id`, `sum(quantity * price_paid) AS value` | `{"_id": 1, "value": 5}`,`{"_id": 2, "value": 25}`,`{"_id": 3, "value": 9.0}` |
| `average` | `avg(value)` | one document, `average` 13 |

`per_order` passes on one document for each order, its `_id` and its `value`. In `whole`, orders 1, 2 and 3 keep all their lines, worth $12 + 5 = 17$, $25$ and $6 + 9 = 15$; in `paper_only`, only their Paper lines, worth 5, 25 and 9. `average` reads that field, `"$value"`, and averages it over the three documents, in one group:

$$
\begin{aligned}
\text{whole} &= \frac{17 + 25 + 15}{3} = \frac{57}{3} = 19\\[6pt]
\text{paper\_only} &= \frac{5 + 25 + 9}{3} = \frac{39}{3} = 13
\end{aligned}
$$

The same `$match`, in the same place, is right for one question and wrong for another; neither pipeline gives an error. In SQL, a CTE gives each order's value, as `per_order` does, and `avg` averages it; the two queries differ in which lines reach the CTE:

``` sql
-- whole: every line of the orders that hold Paper    -> 19.00
WITH paper_orders AS (
    SELECT DISTINCT order_id FROM lines WHERE category = 'Paper'),
order_values AS (
    SELECT l.order_id, sum(l.quantity * l.price_paid) AS value
    FROM paper_orders AS p JOIN lines AS l ON l.order_id = p.order_id
    GROUP BY l.order_id)
SELECT avg(value) AS average FROM order_values;

-- paper_only: the Paper lines alone                  -> 13.00
WITH order_values AS (
    SELECT order_id, sum(quantity * price_paid) AS value
    FROM lines WHERE category = 'Paper'
    GROUP BY order_id)
SELECT avg(value) AS average FROM order_values;
```

Exercise 2 of the lab measures it on the shop.

## Three more things

1.  **A position inside a pipeline.** Dot positions belong to filters. On toy order 1, `{"$project": {"first": "$lines.0.product"}}` gives `[]`, an empty list, not the first line's product: inside an expression, `0` is not read as a position. The expression `{"$arrayElemAt": ["$lines.product", 0]}` gives `"Gel pen"`, the first line's product.
2.  **No document in, no document out.** `$count`, and a `$group` by `None`, over no document give no document: the pipeline returns an empty list. SQL's `count(*)` over no row gives one row holding 0. A program that reads the first document of the result fails on the empty list.
3.  **The place of a `$match`, and other collections.** MongoDB's manual page "Aggregation Pipeline Optimization" says that a `$match` at the beginning of a pipeline can use an index, as a `find` can. Where the `$match` goes is still decided by the question (section 4). The stage `$lookup` follows a reference to another collection (Lesson 18's references), as a join does; this course does not teach it.

## Common errors

Each of these gives a wrong answer, and never a message. Each is shown on the toy.

1.  **Two conditions met by two lines.** Orders with a Paper line of 5 units or more: `{"lines.category": "Paper", "lines.quantity": {"$gte": 5}}` gives orders 1 and 2; order 1's Paper line has 1 unit. Right: `{"lines": {"$elemMatch": {"category": "Paper", "quantity": {"$gte": 5}}}}`, order 2 alone (section 1).
2.  **A position counted from 1.** Orders whose first line is Paper: `{"lines.1.category": "Paper"}` gives orders 1 and 3, whose **second** line is Paper. Right: `{"lines.0.category": "Paper"}`, order 2.
3.  **Missing taken for `null`.** Orders with no customer: `{"customer_id": {"$exists": False}}` gives order 4 alone and misses order 3, whose `customer_id` holds `null`. Right: `{"customer_id": None}`, orders 3 and 4.
4.  **A `$match` before `$unwind` for elements.** Paper's units: `[paper, {"$unwind": "$lines"}, total]` gives 16, every line of the orders with Paper. Right: `[{"$unwind": "$lines"}, paper, total]`, 8 (section 3).
5.  **Elements counted for documents.** Orders a customer: `$unwind`, then `$group` by `"$customer_id"` with `{"$sum": 1}`, gives the `None` group 3, its lines. Right, without `$unwind`: the `None` group has 2 orders. Customers 7 and 9 come out the same either way, 2 and 1, which is why the error is easy to miss.
6.  **Documents that `$unwind` drops.** Units an order: `$unwind`, then `$group` by `"$_id"` with `{"$sum": "$lines.quantity"}`, gives orders 1 to 4 (7, 5, 4 and 2 units) and loses order 5. Right: `{"$unwind": {"path": "$lines", "preserveNullAndEmptyArrays": True}}`, which adds order 5 with 0 units (section 2).
7.  **A field's name without `$`.** `[{"$unwind": "$lines"}, {"$group": {"_id": "lines.category", "n": {"$sum": 1}}}]` gives one group, its `_id` the text `"lines.category"`, with `n` 6: every line in one group named by the text. Right: `"_id": "$lines.category"`, a group for each category.

## A frequent question

**Why not export the documents to DuckDB and write SQL?** One can: Lesson 18 read the shop's orders from a file with DuckDB, which queries a file where it lies (Lesson 10). But the export is a copy, as old as the moment it was taken. The pipeline runs on the server, on the documents as they are now, and returns only its result.

|  | Pipeline | Export and SQL |
|----|----|----|
| Where it runs | on the MongoDB server | in DuckDB, on the client's copy |
| How current | the documents as they are now | as old as the export |
| What reaches the client | the pipeline's result only | every exported document, then the result |

The lab's SQL is that check: DuckDB holds the same orders as tables, and each pipeline's answer is compared with SQL's on the same data. Which one to choose depends on how the data is read and written (Lesson 18): a program that asks often and needs the current orders asks the server; an analysis of a fixed copy can use SQL.

## Exercises

- In the lab, after its five steps, two tasks: *questions of your own* (Exercise 1 of the lab), filters and pipelines you write on the shop's orders, each checked against DuckDB, and *three questions, two pipelines each* (Exercise 2 of the lab), where you choose between two pipelines for each question by what it asks.
- In the exercises with solutions, all by hand:
  - *Inside a document*: Exercise 1 on the exercise page, which earthquakes match, and Exercise 2 on the exercise page, writing the filters for a university's students.
  - *Pipelines*: Exercise 3 on the exercise page, tracing two pipelines, and Exercise 4 on the exercise page, from SQL to a pipeline.
  - *What went wrong*: Exercise 5 on the exercise page, four pipelines that went wrong, and Exercise 6 on the exercise page, true or false.
  - *Which pipeline*: Exercise 7 on the exercise page, a podcast app's listeners.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Dot notation, position** | a field inside a document | `"field.sub"` an embedded document's field; `"array.field"` met when at least one element meets it, an empty array never; `"array.i.field"` the element at position i, from 0 (DuckDB's from 1); an array of values, any value |
| **`$elemMatch`** | several conditions on one array | separate fields of a filter may be met by different elements (SQL reading the lines twice); `{"array": {"$elemMatch": {...}}}` asks one element to meet them all (one row of SQL) |
| **`null`, a missing field, `$exists`** | "no value" in a filter | `None` matches `null` and missing; `$exists: False` missing only; `$exists: True` held, `null` included; `$ne: None` a value; `$gt` and its kin with a number skip both, `$ne` with a number keeps both; SQL has one `NULL` |
| **Pipeline, stage, `$match`, `$project`, `$sort`, `$limit`** | a question beyond a filter | `aggregate([stage, ...])`, stages in the order written, the collection unchanged; `"$field"` a field's value, `"field"` the text |
| **`$unwind`** | a document for each element | `{"$unwind": "$array"}`, as `unnest` or an inner join: an empty, `null` or missing array gives none; the `path` form with `preserveNullAndEmptyArrays` keeps it, as a `LEFT JOIN` |
| **`$group`, accumulator** | one document a group | `{"$group": {"_id": expr, "name": {"$sum": 1}}}` as `GROUP BY`; `$sum`, `$avg`, `$min`, `$max`; `null` and missing one `None` group; `$avg` of nothing `null`, `$sum` 0; a `$match` after it as `HAVING` |
| **What each stage keeps** | the order of stages | a `$match` before `$unwind` keeps whole documents; after it, the elements that meet it; after `$unwind`, `{"$sum": 1}` and `$count` count elements; `$count` of nothing, no document |
| **Which pipeline** | choosing | the question's grain: documents that hold such an element (filter before `$unwind`), or those elements (after); count documents before `$unwind` or group by `_id` first; check against SQL |

## Key points

- Dot notation reaches inside a document: `{"lines.category": "Paper"}` matches an order when any of its lines holds Paper, `"lines.0.category"` names the first line (positions count from 0); conditions on two fields of an array may be met by two different elements, and `$elemMatch` asks one element to meet them all.
- A pipeline is a list of stages, each taking the documents the one before gave: `$match` filters, `$unwind` gives one document for each element (none for an empty or missing array), `$group` gives one document for each value of its `_id` with its accumulators (`{"$sum": 1}` counts), and a `$match` after it filters the groups.
- A `$match` on an element's field before `$unwind` keeps whole documents, so the sums that follow include their other elements; after `$unwind`, `{"$sum": 1}` and `$count` count elements, not documents; neither mistake gives an error, so check the answer against SQL.
- Choose the pipeline by the question's grain: filter before `$unwind` for whole documents that hold such an element, after it for those elements alone, and count documents before `$unwind` or group by `_id` first.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **MongoDB's manual:** Query an Array, conditions on arrays and `$elemMatch`; Query for Null or Missing Fields, `None` and `$exists`; Aggregation Pipeline, stages and how they chain; `$unwind`, the stage and its options; and SQL to Aggregation Mapping Chart, each SQL clause beside its stage.
