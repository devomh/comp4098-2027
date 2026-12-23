# Lesson 6: Denormalization: the Cost of Reads and Writes, and the Star Schema

## Learning objectives

By the end of this lesson you will be able to:

- **Count** what a design costs: (a) the tables a question's query must read, on normalized tables and on a star; (b) the rows a change must touch in each design, each copy of the fact included. *(Analyze)*
- **Answer** a question on both designs: (a) with a chain of inner joins of three or more tables, grouped and totalled; (b) on a star, comparing its totals with the normalized tables' and explaining the rows that differ. *(Apply)*
- **Build** a star schema from normalized tables: (a) state its grain, its measures and its dimensions; (b) fill its tables with `INSERT INTO ... SELECT` and joins, with a row for the unknown member. *(Apply)*
- **Judge** a stored value: (a) a copy that must follow its source, or a value of its moment that must not; (b) a number that belongs to the fact table's grain, or to a coarser row. *(Evaluate)*
- **Decide** where to stop normalizing: for a workload (who writes, how often, which questions), choose normalized tables, a star or a wide table, and name what the choice costs. *(Evaluate)*

> **Where this sits:** Lesson 5 split a file into tables that hold each fact once. This lesson counts what that costs a question, and when copies are worth storing on purpose.

> **Practice:** Lab --- Denormalization · · Exercises with solutions

> **In class and afterwards.** The class goes through sections 1 to 3, and the lab's Setup, Step 1 and Step 2. The lab's Step 3, its two exercises and **To read later** are for later; the common errors and the exercises are for studying on your own.

Lesson 5 ended on the price of its tables, a join to put facts back together; this lesson counts that price, and the price of the other choice.

## Why this matters

**Six tables for one question.** The shop of Lessons 2 to 5 is back, in new, larger files: eight tables in third normal form, with three years of orders, 2023 to 2025. Its schema lines, in Lesson 4's form:

    regions(region PK)
    towns(town PK, region FK -> regions)
    departments(department PK)
    categories(category PK, department FK -> departments)
    customers(customer_id PK, name, town FK -> towns, joined_on)
    products(product_id PK, name, category FK -> categories, price, added_on)
    orders(order_id PK, customer_id FK -> customers, ordered_on)
    order_items(order_id PK FK -> orders, line PK,
                product_id FK -> products, quantity, price_paid)

They hold 6 regions, 30 towns, 4 departments, 12 categories, 3,000 customers, 120 products, 25,500 orders and 55,846 order lines. A town's region is stored once, in `towns`, and a category's department once, in `categories`. `price` is a product's price today; `price_paid` is the price on the order's day.

Every Monday the shop's sales manager asks for a year's **revenue** (the sum of quantity times price paid) by region and department. In these tables the question reads six of them: `order_items` for the money, `orders` and `customers` to reach the customer's town, `towns` for its region, and `products` and `categories` for the department. A data scientist asks for something else: one table, to load into pandas.

Lesson 5 named the price of its tables ("a question about two of them needs a join"). Here it is counted. Normalizing stores each fact once and pays for it in joins; a copy stored on purpose saves joins and pays in changes. This lesson counts both prices, and asks which one a workload should pay.

## 1. The price of normalizing

This section joins more than two tables, and counts what a question and a change cost when each fact is stored once.

### Joining more than two tables

The shop's 55,846 lines are too many to follow by hand, so this section and the next use a **small shop**, invented, with six of the shop's tables and a few rows. A town has its region, and a category its department:

| town    | region  |
|---------|---------|
| Humacao | East    |
| Fajardo | East    |
| Caguas  | Central |

| category         | department |
|------------------|------------|
| Pens and pencils | School     |
| Notebooks        | School     |
| Brushes          | Art        |

Four customers and three products, each product with today's price:

| customer_id | name         | town    |
|------------:|--------------|---------|
|           1 | Marta Nieves | Humacao |
|           2 | Pedro Lugo   | Caguas  |
|           3 | Sonia Ortiz  | Fajardo |
|           4 | Tomas Vela   | Fajardo |

| product_id | name            | category         | price |
|-----------:|-----------------|------------------|------:|
|         11 | Gel pen         | Pens and pencils |  2.50 |
|         12 | Spiral notebook | Notebooks        |  4.99 |
|         13 | Brush set       | Brushes          | 12.99 |

Six orders, and their eight lines. Order 303 is a guest's: nobody signed in, so its `customer_id` is `NULL`. The notebook cost less before 2025-01-01, so order 301 paid 4.49 for each:

| order_id | customer_id | ordered_on |
|---------:|------------:|------------|
|      301 |           1 | 2024-12-20 |
|      302 |           2 | 2025-01-08 |
|      303 |      `NULL` | 2025-01-08 |
|      304 |           3 | 2025-01-09 |
|      305 |           1 | 2025-01-10 |
|      306 |           3 | 2025-01-11 |

| order_id | line | product_id | quantity | price_paid |
|---------:|-----:|-----------:|---------:|-----------:|
|      301 |    1 |         12 |        2 |       4.49 |
|      301 |    2 |         11 |        3 |       2.50 |
|      302 |    1 |         13 |        1 |      12.99 |
|      303 |    1 |         11 |        4 |       2.50 |
|      304 |    1 |         12 |        1 |       4.99 |
|      304 |    2 |         13 |        1 |      12.99 |
|      305 |    1 |         11 |        2 |       2.50 |
|      306 |    1 |         12 |        1 |       4.99 |

Revenue by region needs the money, in `order_items`, and the region, in `towns`, three steps away. A query reaches it with a **chain of joins**: each `JOIN` pairs the rows built so far with the rows of the next table, by its `ON`, one table at a time.

``` sql
SELECT ...
FROM t1
JOIN t2 ON ...
JOIN t3 ON ...
JOIN t4 ON ...
```

A query that reads $k$ tables makes $k - 1$ joins. At each step, a row with no partner in the next table, or with `NULL` in the column it is joined on, is left out, with no error; Lesson 11's outer joins keep such a row. When each step joins on a key of the table it reaches, a row finds at most one partner, so no row is added: the chain can only leave rows out, as Lesson 5's lossless join did. On the small shop, revenue by region reads four tables and makes three joins:

``` sql
SELECT towns.region,
       SUM(order_items.quantity * order_items.price_paid) AS revenue
FROM order_items
JOIN orders ON order_items.order_id = orders.order_id
JOIN customers ON orders.customer_id = customers.customer_id
JOIN towns ON customers.town = towns.town
GROUP BY towns.region
ORDER BY revenue DESC
```

Follow the rows, one step at a time:

| Step | Rows | What happens |
|----|---:|----|
| `FROM order_items` | 8 | every line |
| `JOIN orders` | 8 | each line finds its order, by the key `orders.order_id` |
| `JOIN customers` | 7 | order 303 has `NULL` in `customer_id`: its line has no partner, and is left out |
| `JOIN towns` | 7 | each customer finds its town, by the key `towns.town` |

The seven lines left are grouped by region. East has Marta Nieves's lines (Humacao) and Sonia Ortiz's (Fajardo); Central has Pedro Lugo's (Caguas):

$$
\begin{aligned}
\text{East} &= 2(4.49) + 3(2.50) + 1(4.99) + 1(12.99) + 2(2.50) + 1(4.99) \\
&= 8.98 + 7.50 + 4.99 + 12.99 + 5.00 + 4.99 \\
&= 44.45 \\[6pt]
\text{Central} &= 1(12.99) = 12.99
\end{aligned}
$$

| region  | revenue |
|---------|--------:|
| East    |   44.45 |
| Central |   12.99 |

Every line of `order_items` adds up to 67.44, and the two regions to 44.45 + 12.99 = 57.44. The difference, 10.00, is order 303's line, $4 \times 2.50$: the guest's revenue is in no region, and the query said nothing about it.

A chain of inner joins drops a row at the first step where it finds no partner, with no error and no warning. Compare a grouped total with the total of every row before you trust it.

### What a question and a change cost

Which design is better depends on what it costs, and the **cost** of a design is counted here, not timed. For a question, it is the number of tables its query reads; for a change, the number of rows that must change, each copy of the fact included. A count is the same on any machine; Lesson 16 times queries.

On the small shop, three questions and the tables each one reads:

| Question | Tables read |
|----|----|
| revenue by region | 4: `order_items`, `orders`, `customers`, `towns` |
| revenue by department | 3: `order_items`, `products`, `categories` |
| revenue by region and department | 6: the four of the first and the two of the second |

Now a change: the shop redraws its regions, and Fajardo joins the region Central. On these tables it is one row of `towns`:

``` sql
UPDATE towns SET region = 'Central' WHERE town = 'Fajardo'
```

Sonia Ortiz and Tomas Vela live in Fajardo, and no row of theirs changes: every question that reaches their region through `towns` finds Central from now on. In normalized tables a change to a fact that is no key's value touches one row, because the fact is stored once. A change to a key's value, such as a town's name, is Lesson 4's question about natural keys: every row that points to it must change too.

On the shop, Step 1 of the lab asks for revenue by department, every year. The query reads three tables, as on the small shop:

``` python
%%sql
SELECT categories.department,
       SUM(order_items.quantity * order_items.price_paid) AS revenue
FROM order_items
JOIN products ON order_items.product_id = products.product_id
JOIN categories ON products.category = categories.category
GROUP BY categories.department
ORDER BY revenue DESC
```

``` text
+------------+-----------+
| department |  revenue  |
+------------+-----------+
|    Art     | 507850.43 |
|    Tech    | 479632.80 |
|   Office   | 416446.66 |
|   School   | 380033.51 |
+------------+-----------+
```

Three tables for 55,846 lines, as for eight: the tables a query reads are the ones it names, whatever their rows. This chain never reaches `customers`, so the guests' lines keep a partner at each step, and the four departments add up to the revenue of every line.

## 2. Copies on purpose: the star schema

This section stores copies on purpose, so that a question reads fewer tables, and builds them from the normalized tables so that they stay right.

### Copies on purpose

**Denormalization** stores on purpose a copy that a join of normalized tables could give, such as a customer's region beside the customer, so that a question reads fewer tables, or a value computed from others, such as a line's amount, so that the questions add it up rather than compute it. Its price is Lesson 5's update anomaly, accepted: a change must reach each copy.

Taken to the end, it gives a **wide table**: a row for each event, with every column the questions use. The small shop's `sales_wide` has a row for each order line, 8 rows, and fourteen columns:

    order_id, line, ordered_on, customer_id, product_id, quantity, amount,
    customer_name, town, region, product_name, category, department, price

`amount` is the line's quantity times its price paid. Seven of the columns, for the eight rows:

| order_id | line | customer_name | town    | region  | product_name    | amount |
|---------:|-----:|---------------|---------|---------|-----------------|-------:|
|      301 |    1 | Marta Nieves  | Humacao | East    | Spiral notebook |   8.98 |
|      301 |    2 | Marta Nieves  | Humacao | East    | Gel pen         |   7.50 |
|      302 |    1 | Pedro Lugo    | Caguas  | Central | Brush set       |  12.99 |
|      303 |    1 | Guest         | Unknown | Unknown | Gel pen         |  10.00 |
|      304 |    1 | Sonia Ortiz   | Fajardo | East    | Spiral notebook |   4.99 |
|      304 |    2 | Sonia Ortiz   | Fajardo | East    | Brush set       |  12.99 |
|      305 |    1 | Marta Nieves  | Humacao | East    | Gel pen         |   5.00 |
|      306 |    1 | Sonia Ortiz   | Fajardo | East    | Spiral notebook |   4.99 |

It is built by one query from the star schema of the next part, which gives the guest a customer of its own, number 0, named Guest, in the town and region Unknown (the reason is in Built from the normalized tables). The guest's line, all fourteen values:

| column      | value      |
|-------------|------------|
| order_id    | 303        |
| line        | 1          |
| ordered_on  | 2025-01-08 |
| customer_id | 0          |
| product_id  | 11         |
| quantity    | 4          |
| amount      | 10.00      |

| column        | value            |
|---------------|------------------|
| customer_name | Guest            |
| town          | Unknown          |
| region        | Unknown          |
| product_name  | Gel pen          |
| category      | Pens and pencils |
| department    | School           |
| price         | 2.50             |

A question about the sales reads this one table, with no join:

``` sql
SELECT region, SUM(amount) AS revenue
FROM sales_wide
GROUP BY region
ORDER BY revenue DESC
```

| region  | revenue |
|---------|--------:|
| East    |   44.45 |
| Central |   12.99 |
| Unknown |   10.00 |

East and Central have the totals of section 1's chain, and Unknown holds the guest's 10.00, which the chain left out; the star of the next part gives the same three rows.

The copies are the price. Fajardo's move, one row of `towns`, touches 3 rows here: Sonia Ortiz's three lines, each with its copy of Fajardo's region. Tomas Vela also lives in Fajardo, yet he is in none of the rows: he never ordered, and a customer with no line has no row to hold his name. That is Lesson 5's insert anomaly.

A line's amount is the other kind of copy, a value computed from others and stored. Lesson 4 stored no derived column without a reason. Here the amount is computed once, when the table is built, and every question about revenue adds up that one column; in the star of the next part it is the measure itself, since `fact_sales` keeps no price paid. It saves no table: the quantity and the price paid are in the same row of `order_items`. What it saves in time is Lesson 16's to measure.

### The star schema

A wide table copies everything into one table. A **star schema** keeps the events apart from what describes them. It has one **fact table** and its **dimension tables**:

- the fact table holds a row for each event at its **grain**, stated in words, such as "one row for each order line"; its **measures**, the numbers a question adds up; and a key of each dimension;
- a dimension table holds a row for each **member** (a customer, a product), and its columns are denormalized: a customer's town and its region in one row.

The name comes from the drawing: the fact table in the middle, a dimension at each point. A question about the events reads the fact table and the dimensions whose columns it uses. The small shop's star, as schema lines:

    fact_sales(order_id PK, line PK, ordered_on, customer_id FK -> dim_customer,
               product_id FK -> dim_product, quantity, amount)
    dim_customer(customer_id PK, customer_name, town, region)
    dim_product(product_id PK, product_name, category, department, price)

Its grain is one row for each order line, and its measures are `quantity` and `amount`. Its rows:

| order_id | line | ordered_on | customer_id | product_id | quantity | amount |
|---------:|-----:|------------|------------:|-----------:|---------:|-------:|
|      301 |    1 | 2024-12-20 |           1 |         12 |        2 |   8.98 |
|      301 |    2 | 2024-12-20 |           1 |         11 |        3 |   7.50 |
|      302 |    1 | 2025-01-08 |           2 |         13 |        1 |  12.99 |
|      303 |    1 | 2025-01-08 |           0 |         11 |        4 |  10.00 |
|      304 |    1 | 2025-01-09 |           3 |         12 |        1 |   4.99 |
|      304 |    2 | 2025-01-09 |           3 |         13 |        1 |  12.99 |
|      305 |    1 | 2025-01-10 |           1 |         11 |        2 |   5.00 |
|      306 |    1 | 2025-01-11 |           3 |         12 |        1 |   4.99 |

`dim_customer`, a row for each customer and row 0 for the guests:

| customer_id | customer_name | town    | region  |
|------------:|---------------|---------|---------|
|           0 | Guest         | Unknown | Unknown |
|           1 | Marta Nieves  | Humacao | East    |
|           2 | Pedro Lugo    | Caguas  | Central |
|           3 | Sonia Ortiz   | Fajardo | East    |
|           4 | Tomas Vela    | Fajardo | East    |

`dim_product`, a row for each product:

| product_id | product_name    | category         | department | price |
|-----------:|-----------------|------------------|------------|------:|
|         11 | Gel pen         | Pens and pencils | School     |  2.50 |
|         12 | Spiral notebook | Notebooks        | School     |  4.99 |
|         13 | Brush set       | Brushes          | Art        | 12.99 |

Revenue by region now reads two tables, `fact_sales` and `dim_customer`, with one join:

``` sql
SELECT dim_customer.region, SUM(fact_sales.amount) AS revenue
FROM fact_sales
JOIN dim_customer ON fact_sales.customer_id = dim_customer.customer_id
GROUP BY dim_customer.region
ORDER BY revenue DESC
```

| region  | revenue |
|---------|--------:|
| East    |   44.45 |
| Central |   12.99 |
| Unknown |   10.00 |

The same three rows as the wide table's; they add up to 67.44, every line. The three questions of section 1, counted again:

| Question | Normalized tables | Star |
|----|---:|---:|
| revenue by region | 4 | 2: `fact_sales`, `dim_customer` |
| revenue by department | 3 | 2: `fact_sales`, `dim_product` |
| revenue by region and department | 6 | 3: `fact_sales` and both dimensions |

On the shop, Step 2 of the lab creates and fills `fact_sales`. Its `CREATE TABLE` declares the primary key and no foreign key, since the lab creates `fact_sales` before `dim_product`, the table one of its keys would point to; the schema line above still marks the dimension each key points to. `amount` is a `DECIMAL(10, 2)`: a number of up to 10 digits, 2 of them after the point.

``` python
%%sql
CREATE TABLE fact_sales (
    order_id    INTEGER,
    line        INTEGER,
    ordered_on  DATE,
    customer_id INTEGER,
    product_id  INTEGER,
    quantity    INTEGER,
    amount      DECIMAL(10, 2),
    PRIMARY KEY (order_id, line)
);
INSERT INTO fact_sales
SELECT order_items.order_id, order_items.line, orders.ordered_on,
       COALESCE(orders.customer_id, 0), order_items.product_id,
       order_items.quantity, order_items.quantity * order_items.price_paid
FROM order_items
JOIN orders ON order_items.order_id = orders.order_id;
SELECT * FROM fact_sales ORDER BY order_id, line LIMIT 3
```

``` text
+----------+------+------------+-------------+------------+----------+--------+
| order_id | line | ordered_on | customer_id | product_id | quantity | amount |
+----------+------+------------+-------------+------------+----------+--------+
|    1     |  1   | 2023-01-01 |     958     |     82     |    1     | 15.99  |
|    1     |  2   | 2023-01-01 |     958     |     87     |    1     |  9.99  |
|    1     |  3   | 2023-01-01 |     958     |     74     |    1     | 23.99  |
+----------+------+------------+-------------+------------+----------+--------+
```

The first three rows are lines 1 to 3 of order 1, each with its date and its customer copied from `orders`, and its amount computed. Each row is one order line: the grain.

`INSERT INTO ... SELECT` and `COALESCE` are read in Built from the normalized tables, next: how the cell fills the table, and what its 0 stands for.

### Built from the normalized tables

`INSERT INTO ... SELECT` fills each table of the star from the normalized tables, with joins: the `SELECT` gives the rows, and the `INSERT` writes them into the table. The star is not typed in.

``` sql
INSERT INTO t
SELECT ...
FROM a
JOIN b ON ...
```

`dim_customer` comes from `customers JOIN towns`, which puts each customer's region beside the town. On the shop it is built in Step 2 of the lab:

``` python
%%sql
CREATE TABLE dim_customer (
    customer_id   INTEGER PRIMARY KEY,
    customer_name VARCHAR,
    town          VARCHAR,
    region        VARCHAR
);
INSERT INTO dim_customer
SELECT customers.customer_id, customers.name, customers.town, towns.region
FROM customers
JOIN towns ON customers.town = towns.town;
INSERT INTO dim_customer VALUES (0, 'Guest', 'Unknown', 'Unknown');
SELECT * FROM dim_customer ORDER BY customer_id LIMIT 3
```

``` text
+-------------+---------------+---------+---------+
| customer_id | customer_name |   town  |  region |
+-------------+---------------+---------+---------+
|      0      |     Guest     | Unknown | Unknown |
|      1      | Bianca Medina |  Coamo  |  South  |
|      2      | Valeria Pagan | Yabucoa |   East  |
+-------------+---------------+---------+---------+
```

The same statements on the small shop give the five rows of `dim_customer` printed above. The last `INSERT` adds row 0 by hand, for the guests. `fact_sales` (the cell before) takes its customer from `COALESCE(orders.customer_id, 0)`: read it as "the first value that is not `NULL`", the order's customer, or 0 for a guest's order. Row 0 is the **unknown member**: the row of a dimension for the facts that have no member, so that the inner join keeps them. Without it, `fact_sales JOIN dim_customer` on the small shop gives 7 rows of `fact_sales`'s 8: the guest's line is lost, and the Unknown row of revenue with it.

The facts are still written in the normalized tables; nobody updates the star. When those tables change, the star is **rebuilt**: its tables are emptied and filled again by the same statements. After a rebuild its copies agree with the normalized tables; between rebuilds they are as old as the last one. Fajardo's move is written once, in `towns`. The next rebuild copies it into 2 rows of `dim_customer`, Sonia Ortiz's and Tomas Vela's; the rows of `fact_sales` stay as they were, since they hold the customer's number, not the region.

The wide table of Copies on purpose is one more statement on the star, rebuilt with it.

`CREATE TABLE ... AS SELECT` creates a table with the query's columns and fills it with its rows, and `fact_sales.*` is every column of `fact_sales`:

``` sql
CREATE TABLE sales_wide AS
SELECT fact_sales.*,
       dim_customer.customer_name, dim_customer.town, dim_customer.region,
       dim_product.product_name, dim_product.category,
       dim_product.department, dim_product.price
FROM fact_sales
JOIN dim_customer ON fact_sales.customer_id = dim_customer.customer_id
JOIN dim_product ON fact_sales.product_id = dim_product.product_id
```

### Each measure at its grain

Lesson 1 met this trap with earthquakes: a quake with 3 reports, stored as a row for each report, says 3 in each of its three rows, and the column adds up to 9. A total of a coarser row as a whole, copied onto each row of the grain, is added once for each row that copies it. Sum it at its own grain.

On the small shop, say each line also carried its order's total. Order 301's total is 8.98 + 7.50 = 16.48, written on both of its lines. Summed over the lines of the fact table:

| order_id | lines | order's total | added |
|---------:|------:|--------------:|------:|
|      301 |     2 |         16.48 | 32.96 |
|      302 |     1 |         12.99 | 12.99 |
|      303 |     1 |         10.00 | 10.00 |
|      304 |     2 |         17.98 | 35.96 |
|      305 |     1 |          5.00 |  5.00 |
|      306 |     1 |          4.99 |  4.99 |

The column adds up to 101.90, against a revenue of 67.44: orders 301 and 304, with two lines each, are counted twice, and $101.90 - 67.44 = 16.48 + 17.98 = 34.46$. The line's amount belongs to the line, and the order's total to the order: summed once for each order, the totals give 67.44.

Not every value repeated on the lines is wrong to add there. The price paid is a price for each unit, and it applies to each line it is on: quantity times it, summed over the lines, is the revenue.

## 3. Where to stop

This section separates the values a rebuild must not change from the copies it must, and weighs the three designs against a workload.

### A value of its moment is no copy

Order 301 bought two notebooks at 4.49 each, before the raise; `dim_product` holds today's price, 4.99. A value recorded with an event, as it was at that moment, is a fact of the event, not a copy of today's value: a rebuild copies it as it is. The small shop's revenue of 2024 is order 301 alone:

$$
\begin{aligned}
\text{from the amount paid} &= 8.98 + 7.50 = 16.48 \\[6pt]
\text{from today's price} &= 2(4.99) + 3(2.50) = 9.98 + 7.50 = 17.48
\end{aligned}
$$

The second is the price of today, not what the customer paid. Lesson 5 found the same in Exercise 3 of Lesson 5: `price_paid` is a fact of the line, not a copy of `products.price`.

Now the Gel pen costs more from today. The change is written in one row of `products`; the next rebuild copies it into 1 row of `dim_product`; it changes 0 rows of `fact_sales`, whose amounts keep what was paid; and in `sales_wide` the price column changes in 3 rows, the Gel pen's three lines, while their amounts stay.

A dimension's columns follow their source at each rebuild, so a question about the past grouped by one of them sees today's value. After Fajardo's move and a rebuild, Sonia Ortiz's sales of January 2025 count for Central, though Fajardo was in East when she ordered.

### Where to stop normalizing

The shop takes orders and changes all day, from its staff and its customers, in the normalized tables: there a change to a fact touches one row, and the keys refuse a second version. That is transactional work (Lesson 1). The manager's Monday question, revenue by region and department for a year, is analytical work: a question known in advance, over many rows, asked once a week. It runs on a star rebuilt each night. The data scientist's one table for pandas is a wide table, built by one query for one analysis and built again rather than edited.

The small shop's three designs, side by side:

|  | Normalized tables | Star | Wide table |
|----|---:|---:|---:|
| revenue by region: tables read | 4 | 2 | 1 |
| Fajardo's move: rows touched | 1 | 2 | 3 |
| who writes it | staff and customers, all day | the nightly rebuild | one query, for one analysis |

Keep normalized the tables where facts are written. Denormalize for reading, when the questions are known in advance, each reads many rows and the writes come in batches, in tables rebuilt from the normalized ones and never changed by hand. The wide table is the extreme: no join to read, but a change to a member touches a row for each of its events, and a member with no event, such as Tomas Vela, is in none of its rows.

Lesson 1 started a table of which system for which job. This lesson adds two rows to your copy, with the design in its last column:

| The job | Workload | What it cannot afford | System |
|----|----|----|----|
| Take the shop's orders and changes | transactional | a second version of a fact | normalized tables |
| Answer the manager's Monday question | analytical | copies edited by hand | a star rebuilt each night |

## To read later

**Four names,** named here and not taught.

1.  A **date dimension**: a row for each day, with its year, its month and whether it is a holiday, so that a question groups by them with a join.
2.  A **snowflake schema**: a star whose dimensions are normalized again, such as `dim_customer` pointing to a table of regions.
3.  **Slowly changing dimensions**: Sonia Ortiz moves to Caguas. Overwritten in `dim_customer`, her past sales move to Central with her; kept as a second row with the dates each one held, they stay in East.
4.  A **materialized view**: a query's result stored by the database, and refreshed by it.

## Common errors

1.  **"A star needs no joins."** It reads one join for each dimension a question uses: revenue by region and department joins `fact_sales` to both.
2.  **An `UPDATE` on the star or the wide table.** The copies then disagree with the normalized tables, and the next rebuild undoes it. Write the change in the normalized tables, and rebuild.
3.  **A dimension with no unknown member.** The guests' revenue disappears with no error: on the small shop the join keeps 7 rows of `fact_sales`'s 8. Add a row for the unknown member, and give the facts with no member its key.
4.  **Revenue recomputed from today's price.** The small shop's 2024 gives 17.48 instead of the 16.48 paid. Add up the amount, computed from the price paid.

## A frequent question

**Didn't Lesson 5 say copies are bad?** Lesson 5's copies were written by hand, row by row, in the table where the facts are written, and no key kept them equal. A star's copies are written by one statement from tables that hold each fact once, and the rebuild makes them agree again. Their risk is age, between rebuilds.

## Exercises

- In the lab, after its three steps, you have two tasks: *what a change costs* (Exercise 1) and *a price that must not follow* (Exercise 2).
- In the exercises with solutions, Exercises 2, 3 and 5 have a box where your query runs inside the page; the rest are to do by hand:
  - *What a design costs* (Exercises 1 and 2): the tables each question reads, and enrollments by department.
  - *Building a star* (Exercises 3 and 4): a section dimension, and what each change touches.
  - *Judging copies and designs* (Exercises 5, 6 and 7): seats at the wrong grain, which copy follows, and three designs for three jobs.
  - *In another place* (Exercise 8): the star, its copies, its unknown member and the choice of design for another organization.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Chain of joins** | a question about facts three or more tables apart | `FROM a JOIN b ON ... JOIN c ON ...`: $k$ tables, ${k-1}$ joins; a row with no partner, or `NULL` in the column it is joined on, is left out |
| **Cost of a read** | a question on a design | the tables its query reads |
| **Cost of a write** | a change on a design | the rows that must change, each copy of the fact included; normalized: one row for a fact that is no key's value |
| **Denormalization** | a question should read fewer tables, or not recompute a value | a copy a join could give, or a value computed from others, stored on purpose; a change must reach each copy |
| **Star schema** | questions about events, known in advance | one fact table and its dimension tables; a question reads the fact table and the dimensions whose columns it uses |
| **Fact table and grain** | the events | a row for each event at its grain, stated in words ("one row for each order line"), with its measures and a key of each dimension |
| **Measure** | a number a question adds up | summed at its own grain; a total of a coarser row, copied onto the grain, is added once for each copy |
| **Dimension** | what describes the events | a row for each member, its columns denormalized; filled by `INSERT INTO ... SELECT` with joins, rebuilt when the normalized tables change |
| **Unknown member** | a fact with no member (`NULL`) | a row added to the dimension; the fact gets its key, `COALESCE(x, 0)`, so the inner join keeps it |
| **A value of its moment** | a value recorded with an event (the price paid) | a fact of the event, copied by a rebuild as it is; a dimension's columns show today's value |
| **Wide table** | one table for one use | a row for each event with every column, no join to read; a change to a member touches a row for each of its events |

## Key points

- Normalized tables store each fact once: a change to a fact that is no key's value touches one row, and a question about facts several tables apart joins each table on the way. Count both costs: the tables a query reads, the rows a change touches.
- Denormalization stores copies on purpose so that a question reads fewer tables; each change must then reach each copy. In a star they are built from the normalized tables, where the facts are written, and not edited by hand: a rebuild makes them agree again, and between rebuilds they are as old as the last one.
- A fact table has a row for each event at its grain, with its measures and a key of each dimension; a dimension describes its members, denormalized. A total of a coarser row as a whole, copied onto the grain, is added once for each copy.
- A value recorded at the moment of an event (the price paid) is a fact of the event, not a copy: a rebuild copies it as it is, not from today's price. Normalize where facts are written; denormalize for reading, when the questions are known and the writes come in batches.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **Dimensional modeling, from its authors:** the Kimball Group's Dimensional Modeling Techniques, a short entry for each idea of section 2, and for three of the four names of To read later (the date dimension, the snowflake, slowly changing dimensions).
- **The star in a reporting tool:** Microsoft's Understand star schema and the importance for Power BI, the fact table, the dimensions and their surrogate keys, as a reporting tool uses them.
- **`INSERT INTO ... SELECT` in DuckDB:** DuckDB's page on `INSERT`, with the forms of this lesson.
