# Lesson 12: Grouping and Aggregation: One Row for Each Group

## Learning objectives

By the end of this lesson you will be able to:

- **Write** summaries with `GROUP BY`: (a) grouped by one column, several or an expression, with `count`, `sum`, `avg`, `min` and `max`; (b) the rows chosen by `WHERE` and the groups by `HAVING`; (c) a total made first at one grain, as a table, then summarized at another. *(Apply)*
- **Work out** by hand what a grouped query returns on a small table: its groups, the `NULL` group included, and each aggregate with its `NULL`s skipped. *(Apply)*
- **Diagnose** a summary that is refused or wrong: a column neither grouped nor aggregated, an aggregate in `WHERE`, the `NULL` group read as a member, a sum divided by `count(*)` where missing values should not count, an average at the wrong grain or of averages, a value of a coarser row summed once for each row that copies it. *(Analyze)*
- **Choose**, for a report's question, the groups, the grain, the rows each number is over and the place of each condition (`WHERE` or `HAVING`), and name what the number leaves out. *(Evaluate)*

> **Where this sits:** the fourth lesson of Module 2. Lesson 11 kept the rows with no partner and counted them as zero; this lesson looks at the grouping itself. Lesson 13 ranks rows inside their groups.

> **Practice:** Lab --- Grouping and aggregation · · Exercises with solutions

> **In class and afterwards.** The class goes through Why this matters and sections 1 to 5, except *An average of averages* in section 4, with the lab's Setup and Steps 1 and 2. For afterwards: *An average of averages*, **To read later**, the common errors and the frequent question; the lab's Steps 3, 4 and 5 and its two exercises; and the exercise page.

Lesson 11 counted each customer's orders with `count(orders.order_id)` after a left join, so that a customer with no order showed 0; this lesson asks what `GROUP BY` and each of its functions do to the rows they are given.

## Why this matters

**The shop's manager asks one number: the average order.** Two analysts answer from the same table, `order_items`, and neither query has an error. The first writes `avg(quantity * price_paid)` and gets 31.94. The second first adds up each order's lines, then averages the orders' totals, and gets 69.96. Step 4 of the lab prints both numbers.

One analyst averaged lines, the other orders. Which one did the manager ask for? Both queries are right SQL; they answer two different questions, because each number is over different rows. A summary is one row for each group, and each number in it is over some rows. Four questions for this lesson: which rows a group **holds**, which of them each function **counts** (a `NULL`, a guest), which groups are **shown**, and at which **grain**.

## 1. One row for each group

### How GROUP BY makes groups

`GROUP BY` makes one group for each value of its column that occurs, or for each combination of values when it names several columns, and the result has one row for each group. To see it row by row, a toy shop: four customers, eight orders, and (in section 4) ten order lines. The customers:

| customer_id | name  | town    |
|-------------|-------|---------|
| 1           | Ines  | Humacao |
| 2           | Omar  | Caguas  |
| 3           | Karla | Caguas  |
| 4           | Raul  | Humacao |

and their orders, two of them placed by guests (`customer_id` is `NULL`) and three not rated (`rating` is `NULL`):

| order_id | customer_id | ordered_on | rating |
|----------|-------------|------------|--------|
| 11       | 1           | 2024-03-02 | 5      |
| 12       | 1           | 2025-02-10 | NULL   |
| 13       | 2           | 2024-07-15 | 4      |
| 14       | 2           | 2025-01-20 | 4      |
| 15       | 2           | 2025-05-04 | NULL   |
| 16       | NULL        | 2025-03-08 | 2      |
| 17       | 3           | 2025-06-11 | 3      |
| 18       | NULL        | 2025-08-19 | NULL   |

How many orders has each customer placed?

``` sql
SELECT customer_id, count(*)
FROM orders
GROUP BY customer_id
```

DuckDB first puts the eight rows into groups by their `customer_id`: orders 11 and 12 in group 1, orders 13, 14 and 15 in group 2, order 17 in group 3, and orders 16 and 18, whose `customer_id` is `NULL`, in one more group. Then `count(*)` counts each group's rows, and each group gives one row:

| customer_id | count(\*) |
|-------------|-----------|
| 1           | 2         |
| 2           | 3         |
| 3           | 1         |
| NULL        | 2         |

*Figure: The toy's eight orders, each sent to its group by its customer_id. Each group is one row of the result, with its count(*). The shaded group holds the two orders whose customer_id is NULL.\*

Read the figure from left to right: eight rows go in, four come out, one for each value of `customer_id` that occurs. The counts are the number of arrows that reach each group, $2 + 3 + 1 + 2 = 8$, every order once. The shaded group, keyed `NULL`, is section 2's subject.

`count(*)` is an **aggregate function**: it gives one value for a group's rows. The others this lesson uses are `sum`, `avg`, `min` and `max`; section 2 says what each one counts. In general, a grouped query is

``` sql
SELECT c1, c2, aggregate(x)
FROM t
WHERE condition
GROUP BY c1, c2
```

and it gives one row for each combination of `c1` and `c2` that occurs among the rows `WHERE` kept. The columns may be expressions: DuckDB's `year(ordered_on)` is a date's year, and the orders by customer and year are

``` sql
SELECT customer_id, year(ordered_on), count(*)
FROM orders
GROUP BY customer_id, year(ordered_on)
```

| customer_id | year(ordered_on) | count(\*) |
|-------------|------------------|-----------|
| 1           | 2024             | 1         |
| 1           | 2025             | 1         |
| 2           | 2024             | 1         |
| 2           | 2025             | 2         |
| 3           | 2025             | 1         |
| NULL        | 2025             | 2         |

Only the pairs that occur are groups: Karla (customer 3) has no 2024 row, and neither has the `NULL` group, so four values of `customer_id` and two years make 6 groups, not 8.

On the shop, Step 1 of the lab groups the orders by their year and counts three things in each group:

``` python
by_year = con.sql("""
    SELECT year(ordered_on) AS year,
           count(*) AS orders,
           count(customer_id) AS with_customer,
           count(DISTINCT customer_id) AS customers
    FROM orders
    GROUP BY year(ordered_on)
    ORDER BY year""").fetchall()
print("year  orders  with_customer  customers")
for year, orders, with_customer, customers in by_year:
    print(f"{year} {orders:7,} {with_customer:14,} {customers:10,}")
```

``` text
year  orders  with_customer  customers
2023   7,000          6,560      1,013
2024   8,500          7,972      1,667
2025  10,000          9,394      2,272
```

Three years, three groups, three rows. In each, `count(*)` counts the year's orders, `count(customer_id)` those with a customer (the rest are the guests' orders), and `count(DISTINCT customer_id)` the different customers who ordered that year, as in Lesson 2. Three different numbers from one group: section 2 says why.

### Grouped or aggregated

Each column `SELECT` shows is grouped or inside an aggregate. The reason is the result's shape: a group has one row in the result, and a column that is not grouped may hold several values in it. Ask for each customer's dates without grouping them:

``` sql
SELECT customer_id, ordered_on, count(*)
FROM orders
GROUP BY customer_id
```

    Binder Error: column ordered_on must appear in the GROUP BY clause
    or must be part of an aggregate function.

DuckDB refuses it. Omar's group has three dates, 2024-07-15, 2025-01-20 and 2025-05-04, and his one row has room for one. There are two fixes, and they answer two questions. Group by the date too, `GROUP BY customer_id, ordered_on`, and the result has one row for each customer and date. Or aggregate it, `max(ordered_on)`, and each customer's row shows the last order: Omar's is 2025-05-04.

An aggregate with no `GROUP BY` makes the rows `WHERE` kept one group, so the result is one row: the totals of Lesson 1. That holds even when no row is left. The toy's last order is of 2025, so

``` sql
SELECT count(*), sum(rating), avg(rating)
FROM orders
WHERE ordered_on >= '2026-01-01'
```

keeps no row, and still gives one row: `count(*)` is 0, `sum(rating)` and `avg(rating)` are `NULL`. Add `GROUP BY customer_id` and the result has no row at all: with no row, no group is made.

## 2. What each aggregate counts

### count, sum, avg and NULL

`count(*)` counts a group's rows. Every other aggregate looks at a column's values, and skips `NULL`: `count(x)` counts the rows where `x` is not `NULL`, `count(DISTINCT x)` its different values other than `NULL`, and `sum`, `avg`, `min` and `max` work on the values that are there. So the average is the sum over the count of the same values:

$$
\operatorname{avg}(x) = \operatorname{sum}(x) / \operatorname{count}(x),
$$

with $\operatorname{count}(x)$ the rows where $x$ is not `NULL`. A missing value is left out of the average, not counted as 0. Over no value at all, `count` gives 0, and `sum`, `avg`, `min` and `max` give `NULL`.

The toy's ratings, over its eight orders:

``` sql
SELECT count(*), count(rating), sum(rating), avg(rating), sum(rating) / count(*)
FROM orders
```

| count(\*) | count(rating) | sum(rating) | avg(rating) | sum(rating) / count(\*) |
|-----------|---------------|-------------|-------------|-------------------------|
| 8         | 5             | 18          | 3.60        | 2.25                    |

Eight orders, five rated: $5 + 4 + 4 + 2 + 3 = 18$. The average is over the five rated orders, not the eight:

$$
\begin{aligned}
\operatorname{avg}(\text{rating}) &= 18 / 5 = 3.60 \\[6pt]
\operatorname{sum}(\text{rating}) / \operatorname{count}(*) &= 18 / 8 = 2.25
\end{aligned}
$$

The second divides by eight orders but adds only five ratings: it counts each order not rated as a rating of 0. Writing that on purpose is `avg(coalesce(rating, 0))`, which gives the same 2.25. It is a choice, not a fix: it says "not rated" is the worst rating there is.

By customer, every aggregate at once:

``` sql
SELECT customer_id, count(*), count(rating), avg(rating), min(rating), max(rating)
FROM orders
GROUP BY customer_id
```

| customer_id | count(\*) | count(rating) | avg(rating) | min(rating) | max(rating) |
|-------------|-----------|---------------|-------------|-------------|-------------|
| 1           | 2         | 1             | 5.00        | 5           | 5           |
| 2           | 3         | 2             | 4.00        | 4           | 4           |
| 3           | 1         | 1             | 3.00        | 3           | 3           |
| NULL        | 2         | 1             | 2.00        | 2           | 2           |

Ines has two orders and one rating, so her average, her minimum and her maximum are all her one rated order's 5.

On the shop, Step 3 of the lab totals each customer's 2025 spending with left joins (Lesson 11), so that every customer has a row, then summarizes that table:

``` python
con.sql("""
    CREATE TABLE spend_2025 AS
    SELECT customers.customer_id,
           sum(order_items.quantity * order_items.price_paid) AS spent
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
                    AND orders.ordered_on >= '2025-01-01'
                    AND orders.ordered_on < '2026-01-01'
    LEFT JOIN order_items ON orders.order_id = order_items.order_id
    GROUP BY customers.customer_id""")
customers, buyers, total, avg_spent, avg_coalesced = con.sql("""
    SELECT count(*), count(spent), sum(spent),
           avg(spent), avg(coalesce(spent, 0))
    FROM spend_2025""").fetchone()
print(f"customers {customers:,}, with a 2025 purchase {buyers:,}")
print(f"sum(spent):              {total:10,.2f}")
print(f"avg(spent):              {avg_spent:10,.2f}")
print(f"avg(coalesce(spent, 0)): {avg_coalesced:10,.2f}")
```

``` text
customers 3,000, with a 2025 purchase 2,272
sum(spent):              673,790.85
avg(spent):                  296.56
avg(coalesce(spent, 0)):     224.60
```

`spend_2025` has a row for each of the 3,000 customers, and `spent` is `NULL` for a customer with no 2025 line: the left joins kept that customer with `NULL` in the lines' columns, and the `sum` of no value is `NULL`. The `NULL`s do not come from the data: no line of `order_items` has a `NULL` quantity, and none a `NULL` price, 0 lines each. So `count(spent)` counts 2,272 customers, and the two averages divide the same 673,790.85 by two different counts. One is over the buyers only, the other over every customer; which is which is the question of Step 3 (a) of the lab.

### The NULL group

Back to the first query's result: its last row, keyed `NULL`, holds orders 16 and 18. `GROUP BY` puts the `NULL`s of its column together, in one group, although `NULL = NULL` is not true (Lesson 11): for grouping, two `NULL`s count as equal. That group is no member. It is the guests' orders, two orders by guests who need not be the same person, not one customer with two orders. A `HAVING` (section 3) tests it as it tests any group, and `WHERE customer_id IS NOT NULL` leaves it out:

``` sql
SELECT customer_id, count(*)
FROM orders
WHERE customer_id IS NOT NULL
GROUP BY customer_id
```

| customer_id | count(\*) |
|-------------|-----------|
| 1           | 2         |
| 2           | 3         |
| 3           | 1         |

The other side: Raul (customer 4) is in no group. Grouping `orders` sees only the rows that are there, and Raul has no order, so no group is made for him. To count him as 0, start from `customers` and keep him with a left join, counting a column of `orders` (Lesson 11):

``` sql
SELECT customers.name, count(orders.order_id)
FROM customers
LEFT JOIN orders ON customers.customer_id = orders.customer_id
GROUP BY customers.customer_id, customers.name
```

| name  | count(orders.order_id) |
|-------|------------------------|
| Ines  | 2                      |
| Omar  | 3                      |
| Karla | 1                      |
| Raul  | 0                      |

On the shop, Step 2 of the lab looks for the best customers, those with 50 orders or more, with the guests in and then out:

``` python
TOP_ALL = """
    SELECT customer_id, count(*) AS orders
    FROM orders
    GROUP BY customer_id
    HAVING count(*) >= 50
    ORDER BY orders DESC, customer_id"""
TOP_NAMED = """
    SELECT customer_id, count(*) AS orders
    FROM orders
    WHERE customer_id IS NOT NULL
    GROUP BY customer_id
    HAVING count(*) >= 50
    ORDER BY orders DESC, customer_id"""
for sql in [TOP_ALL, TOP_NAMED]:
    top = con.sql(sql).fetchall()
    print(len(top), "groups, the first three:", top[:3])
```

``` text
18 groups, the first three: [(None, 1574), (159, 61), (452, 58)]
17 groups, the first three: [(159, 61), (452, 58), (927, 55)]
```

The shop's "best customer", with 1,574 orders, is `None`: Python's `NULL`, the guests' orders. The second query leaves that group out with its `WHERE`, and the best customer is customer 159, with 61 orders.

## 3. Rows, then groups

`WHERE` keeps rows before the groups are made; `HAVING` keeps groups after. A condition that chooses which rows are counted goes in `WHERE`, one on an aggregate in `HAVING`. The query's order of work is Lesson 1's, with `HAVING` right after `GROUP BY`:

1.  `FROM` reads the table;
2.  `WHERE` keeps the rows for which its condition is true;
3.  `GROUP BY` makes the groups of the rows kept;
4.  `HAVING` keeps the groups for which its condition is true;
5.  `SELECT` computes each column shown;
6.  `ORDER BY` sorts the rows, and `LIMIT` cuts them.

So `HAVING condition` keeps the groups for which the condition is true. On the toy:

``` sql
SELECT customer_id, count(*)
FROM orders
GROUP BY customer_id
HAVING count(*) >= 2
```

| customer_id | count(\*) |
|-------------|-----------|
| 1           | 2         |
| 2           | 3         |
| NULL        | 2         |

Karla's group, one order, is dropped. The `NULL` group passes too: `HAVING` tests it as any group, and it has two rows.

When `WHERE` runs, no group has been made, so it cannot hold an aggregate:

``` sql
SELECT customer_id
FROM orders
WHERE count(*) >= 2
GROUP BY customer_id
```

    Binder Error: WHERE clause cannot contain aggregates!

The other way round, `HAVING` can name only grouped columns and aggregates: `HAVING rating >= 4`, with `rating` not grouped, is refused for the reason of section 1, a group has several ratings.

The place of a condition changes the answer. Two questions that sound alike:

- **Customers with 2 orders or more rated 4 or more.** The rating chooses which orders are counted, so it goes in `WHERE`, beside the filter that leaves the guests out:

  ``` sql
  SELECT customer_id, count(*)
  FROM orders
  WHERE customer_id IS NOT NULL AND rating >= 4
  GROUP BY customer_id
  HAVING count(*) >= 2
  ```

  The rows kept are orders 11 (Ines, 5), 13 and 14 (Omar, 4 and 4). Ines's group has one row, Omar's two, so the answer is one row: customer 2, with 2 orders.

- **Customers with 2 orders or more, averaging 4 or more.** Every order of a customer counts; the average is a condition on the group, so it goes in `HAVING`:

  ``` sql
  SELECT customer_id, count(*), avg(rating)
  FROM orders
  WHERE customer_id IS NOT NULL
  GROUP BY customer_id
  HAVING count(*) >= 2 AND avg(rating) >= 4
  ```

  | customer_id | count(\*) | avg(rating) |
  |-------------|-----------|-------------|
  | 1           | 2         | 5.00        |
  | 2           | 3         | 4.00        |

  Ines is in now: she has two orders, and her one rated order is a 5. Karla has one order, and the `WHERE` left the guests out.

A condition on rows in `WHERE` changes what each aggregate counts; a condition on an aggregate in `HAVING` changes which groups are listed. A condition on a grouped column, such as `customer_id = 2`, gives the same rows in either place: it keeps or drops a group's rows all together. These pages put such a condition in `WHERE`.

## 4. The grain of a number

### An average at its grain

An average is over the rows it is given: over order lines, it is one per line. For the average order, make one row for each order first. The toy's ten order lines:

| order_id | line | product  | quantity | price_paid |
|----------|------|----------|----------|------------|
| 11       | 1    | pen      | 2        | 1.50       |
| 12       | 1    | paint    | 1        | 8.00       |
| 13       | 1    | pen      | 4        | 1.50       |
| 13       | 2    | paint    | 1        | 8.00       |
| 14       | 1    | notebook | 1        | 3.00       |
| 15       | 1    | pen      | 2        | 1.50       |
| 16       | 1    | paint    | 2        | 8.00       |
| 16       | 2    | pen      | 2        | 1.50       |
| 17       | 1    | notebook | 4        | 3.00       |
| 18       | 1    | pen      | 3        | 1.50       |

The lines' amounts, `quantity * price_paid`, are 3.00, 8.00, 6.00, 8.00, 3.00, 3.00, 16.00, 3.00, 12.00 and 4.50, which add up to 66.50. `avg(quantity * price_paid)` over `order_items` averages these ten numbers: the average line. For the average order, first make one row for each order, as a table (Lesson 6 and Lesson 11 made tables this way):

``` sql
CREATE TABLE order_totals AS
SELECT order_id, sum(quantity * price_paid) AS total, count(*) AS lines
FROM order_items
GROUP BY order_id
```

| order_id | total | lines |
|----------|-------|-------|
| 11       | 3.00  | 1     |
| 12       | 8.00  | 1     |
| 13       | 14.00 | 2     |
| 14       | 3.00  | 1     |
| 15       | 3.00  | 1     |
| 16       | 19.00 | 2     |
| 17       | 12.00 | 1     |
| 18       | 4.50  | 1     |

then summarize that table with `SELECT avg(total), count(*) FROM order_totals`. The two averages, with the rows each is over:

| average line | lines | average order | orders |
|--------------|-------|---------------|--------|
| 6.65         | 10    | 8.31          | 8      |

Both divide the same 66.50, by two different counts:

$$
\begin{aligned}
\text{average line} &= 66.50 / 10 = 6.65 \\[6pt]
\text{average order} &= 66.50 / 8 = 8.3125 \approx 8.31
\end{aligned}
$$

In words: the average order is the average line times the lines per order, both computed from the same lines,

$$
\text{average order} = \text{average line} \times \frac{\text{lines}}{\text{orders}},
$$

and on the toy

$$
\begin{aligned}
\text{average order} &= 6.65 \times \frac{10}{8} \\[6pt]
&= 8.3125 \approx 8.31
\end{aligned}
$$

Orders 13 and 16 have two lines each, so among the lines they weigh twice, and each of their lines is only part of an order.

The same mistake from the other side: a value of the order, such as its rating, is a measure at the orders' grain (Lesson 6). Join `orders` to `order_items` and each order's rating is copied onto each of its lines:

``` sql
SELECT sum(orders.rating), avg(orders.rating)
FROM orders
JOIN order_items ON orders.order_id = order_items.order_id
```

gives 24 and 3.43, against 18 and 3.60 over the orders in section 2. Orders 13 (rated 4) and 16 (rated 2) have two lines each, so each of their ratings is counted once for each line:

$$
\begin{aligned}
\operatorname{sum} &= 18 + 4 + 2 = 24 \\[6pt]
\operatorname{avg} &= 24 / 7 \approx 3.43
\end{aligned}
$$

with 7 lines whose order is rated.

On the shop, Step 4 of the lab computes the two numbers of Why this matters:

``` python
line_avg, n_lines = con.sql("""
    SELECT avg(quantity * price_paid), count(*)
    FROM order_items""").fetchone()
con.sql("""
    CREATE TABLE order_totals AS
    SELECT order_id,
           sum(quantity * price_paid) AS total,
           count(*) AS lines
    FROM order_items
    GROUP BY order_id""")
order_avg, n_orders = con.sql("""
    SELECT avg(total), count(*)
    FROM order_totals""").fetchone()
print(f"average line:  {line_avg:6.2f} over {n_lines:6,} lines")
print(f"average order: {order_avg:6.2f} over {n_orders:6,} orders")
```

``` text
average line:   31.94 over 55,846 lines
average order:  69.96 over 25,500 orders
```

The first analyst's 31.94 is an average over lines; the manager asked for the second, 69.96, an average over orders.

### An average of averages

An average of the groups' averages weighs each group alike, however many rows it holds. On the toy, each customer's average order comes from `order_totals` joined to `orders`, the guests left out:

``` sql
SELECT orders.customer_id, avg(order_totals.total)
FROM order_totals
JOIN orders ON order_totals.order_id = orders.order_id
WHERE orders.customer_id IS NOT NULL
GROUP BY orders.customer_id
```

| customer_id | avg(order_totals.total) |
|-------------|-------------------------|
| 1           | 5.50                    |
| 2           | 6.67                    |
| 3           | 12.00                   |

Ines's two orders total 3.00 and 8.00, Omar's three 14.00, 3.00 and 3.00, Karla's one 12.00. The average of the three customers' averages, and the average of their six orders:

$$
\begin{aligned}
\frac{5.50 + 6.67 + 12.00}{3} &= \frac{24.17}{3} \approx 8.06 \\[12pt]
\frac{3.00 + 8.00 + 14.00 + 3.00 + 3.00 + 12.00}{6} &= \frac{43.00}{6} \approx 7.17
\end{aligned}
$$

They differ because Karla's one order counts as much as Omar's three. In general, the average of $k$ groups' averages $a_1, \dots, a_k$ is

$$
\frac{a_1 + \dots + a_k}{k},
$$

which gives each group the weight $1/k$, whether it has one row or a thousand. When every group has as many rows, it agrees with the average over the rows; here the groups have 2, 3 and 1 orders, and it does not. To average over the orders, average the orders: `avg(total)` over their rows.

## 5. Which summary for which question

Before writing a summary, decide what one row of the answer is (the groups) and what each number is over (its grain and its rows: the buyers only, or every member, zeros included through a left join and `coalesce`). The rows that count go in `WHERE`, the groups shown in `HAVING`. Then say what the answer leaves out: the `NULL` group, the members with no row, the values `NULL` skipped. Four questions on the toy:

| Question | Groups and grain | Rows counted, `WHERE` or `HAVING` | Leaves out |
|----|----|----|----|
| Orders per customer, zero included | one row per customer: `customers LEFT JOIN orders` | `count(orders.order_id)` | the guests' orders |
| The average rating of the shop's orders | one group, the orders | `avg(rating)` | the three orders not rated |
| The customers with 2 orders or more | one row per customer | `WHERE customer_id IS NOT NULL`, `HAVING count(*) >= 2` | the guests, who are not a customer |
| The average order | one row per order: `order_totals` | `avg(total)` | nothing: every order once |

The answers are those of the sections above: Ines 2, Omar 3, Karla 1 and Raul 0; 3.60, over five orders; customers 1 and 2; and 8.31, over eight orders. Exercise 1 of the lab asks such a question on the shop.

## To read later

Four more things, none needed for the exercises; no query these pages ask of you uses them.

1.  **`GROUP BY ALL`.** DuckDB reads `GROUP BY ALL` as a grouping by every column of `SELECT` that is no aggregate, so `SELECT customer_id, year(ordered_on), count(*) FROM orders GROUP BY ALL` is section 1's query by customer and year, shorter. These pages write the columns out.

2.  **`any_value(x)`.** It takes one value of the group's `x`, any of them. It shows the group's value when the values are all equal; Omar's dates are not, so `any_value(ordered_on)` would show one of his three dates, with nothing to say which.

3.  **`FILTER`.** `count(*) FILTER (WHERE rating >= 4)` counts some of a group's rows, beside `count(*)`, which counts them all:

    ``` sql
    SELECT customer_id, count(*), count(*) FILTER (WHERE rating >= 4)
    FROM orders
    GROUP BY customer_id
    ```

    | customer_id | count(\*) | filtered count |
    |-------------|-----------|----------------|
    | 1           | 2         | 1              |
    | 2           | 3         | 2              |
    | 3           | 1         | 0              |
    | NULL        | 2         | 0              |

4.  **`ROLLUP`.** `GROUP BY ROLLUP (customer_id)` adds one more row, the total over every group, keyed `NULL`:

    ``` sql
    SELECT customer_id, count(*)
    FROM orders
    WHERE customer_id IS NOT NULL
    GROUP BY ROLLUP (customer_id)
    ```

    | customer_id | count(\*) |
    |-------------|-----------|
    | 1           | 2         |
    | 2           | 3         |
    | 3           | 1         |
    | NULL        | 6         |

    The guests are left out first, since that `NULL` is the total of the six orders, not the `NULL` group.

## Common errors

1.  **"A column can be shown without being grouped."** DuckDB refuses it: "Binder Error: column ordered_on must appear in the GROUP BY clause or must be part of an aggregate function." A group has one row, and the column may hold several values in it. Group by the column too, or put it inside an aggregate, `max(ordered_on)`.
2.  **"`avg` counts a missing value as 0."** It skips it. On the toy, `avg(rating)` is $18 / 5 = 3.60$, over the five rated orders; `sum(rating) / count(*)` is $18 / 8 = 2.25$, which is what counting the three missing ratings as 0 gives.
3.  **"An aggregate can go in `WHERE`."** DuckDB refuses it: "Binder Error: WHERE clause cannot contain aggregates!" `WHERE` keeps rows before any group is made. A condition on `count(*)` or `avg(...)` goes in `HAVING`.
4.  **"A customer with no order shows 0."** Grouping `orders` gives Raul no row at all: its groups are 1, 2, 3 and `NULL`, from the rows that are there. Start from `customers` with a left join and count `orders.order_id`, and Raul shows his 0.

## A frequent question

**"Why not pandas' `groupby`?"** It asks the same question. Read the toy's `orders` into a DataFrame with `.df()` (Lesson 10), and `df.groupby("customer_id").size()` counts each group's rows as `count(*)` does, `.count()` counts the values that are not missing as `count(x)` does, and `.mean()` skips a missing value as `avg` skips `NULL`. `isna()` finds a missing value; pandas prints it `NaN` in a column of decimals, `<NA>` in a column of whole numbers, as DuckDB's `INTEGER` columns become (the toy's `customer_id` and `rating`), and `None` in a text column. One difference: `groupby` leaves out the rows whose key is missing, where SQL keeps the `NULL` group, unless it is given `dropna=False`. On the toy's orders, with pandas 2.2.3, `groupby("customer_id")` makes 3 groups, `groupby("customer_id", dropna=False)` makes 4, and `GROUP BY customer_id` makes 4: the guests' orders vanish from pandas' default with no warning. Use SQL where the tables are, and pandas on a result that fits in memory; either way, check the missing keys. Step 5 of the lab does it on the shop.

## Exercises

- In the lab, after its five steps, you have two tasks: *spend by region* (Exercise 1 of the lab), where you choose what each region's number is over, and *towns ranked by their average order* (Exercise 2 of the lab), where the grain of the average decides the ranking.
- In the exercises with solutions, on a small university, some in boxes that run SQL in the page:
  - *Groups and aggregates* (Exercises 1 and 2): credits by department, and groups worked out by hand.
  - *HAVING, and what is refused* (Exercises 3 and 4): full sections, and queries that are refused or wrong.
  - *What a number is over* (Exercises 5 and 6): the average class size, and the earthquakes' felt reports.
  - *Choosing the summary* (Exercises 7 and 8): true or false, and a bike share.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Group, aggregate function** | one row for each customer, year or pair | `GROUP BY c1, c2`: one group for each combination that occurs; each column shown is grouped or inside an aggregate; no `GROUP BY`: one row |
| **count, sum, avg and NULL** | what each number counts | `count(*)` rows; `count(x)` values not `NULL`; `sum`, `avg`, `min`, `max` skip `NULL`; `avg(x)=sum(x)/count(x)` |
| **The NULL group** | a grouping column with `NULL`s | the `NULL`s make one group, no member; `WHERE c IS NOT NULL` leaves it out; a member with no row needs a left join |
| **HAVING** | a condition on a group's aggregate | `WHERE` keeps rows before the groups, `HAVING count(*) >= 2` keeps groups after |
| **Grain, average of averages** | a number over orders, not lines | `CREATE TABLE order_totals AS ... GROUP BY order_id`, then `avg(total)`; an average of averages weighs each group alike |
| **Choosing the summary** | a report's question | the groups, what each number is over, `WHERE` for rows, `HAVING` for groups; say what it leaves out |
| **groupby** | the same question in pandas | `.size()` is `count(*)`, `.count()` is `count(x)`, `.mean()` skips a missing value; `dropna=False` keeps the missing key |

## Key points

- `WHERE` keeps rows before the groups are made, `HAVING` keeps groups after, by their aggregates: a condition that chooses the rows counted goes in `WHERE`, one on a count or an average in `HAVING`.
- `count(*)` counts a group's rows; `count(x)`, `sum`, `avg`, `min` and `max` skip `NULL`, so `avg(x)` is `sum(x) / count(x)`; `GROUP BY` treats `NULL`s as equal, so they form a group of their own, a row of the result like any other.
- An aggregate is over the rows it is given: an average of order lines is not the average order, so make one row for each unit first.
- Choose a summary from the question: what one row of the answer is, what each number is over (the buyers, or every member with its zeros), and say what it leaves out.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **The syntax:** DuckDB 1.3's GROUP BY Clause, with `GROUP BY ALL`, and its HAVING Clause.
- **Every aggregate:** DuckDB 1.3's Aggregate Functions, `count`, `sum`, `avg`, `min`, `max` and many more, with `FILTER`.
- **A tutorial:** PostgreSQL 16's Aggregate Functions, `GROUP BY`, `HAVING` and why an aggregate cannot go in `WHERE`, on a small weather database.
- **The pandas side:** pandas 2.2's Group by: split-apply-combine, `groupby`, its aggregations and `dropna`.
