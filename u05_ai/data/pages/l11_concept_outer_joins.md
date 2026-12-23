# Lesson 11: Outer Joins: Keeping the Rows with No Partner

## Learning objectives

By the end of this lesson you will be able to:

- **Write** outer joins that keep the rows with no partner: (a) `LEFT`, `RIGHT` and `FULL JOIN`, with counts that give 0 for a row with no partner; (b) the rows of one table that have no partner in another; (c) a table joined to itself, or read twice, through aliases. *(Apply)*
- **Count** the rows a join gives before you run it, from its two tables: the pairs, the rows of each table with no partner, and which of them each join keeps. *(Apply)*
- **Diagnose** a join query that loses or miscounts rows: a condition on the other table's columns in `WHERE`, an inner join after an outer one, a condition in a later join's `ON`, `count(*)` or a `sum` over a missing partner, two one-to-many joins that multiply. *(Analyze)*
- **Choose**, for an analytical question, the join, the table kept and the place of each condition, from the rows the answer must keep (zeros, guests, items never sold), and name what your choice leaves out. *(Evaluate)*

> **Where this sits:** the third lesson of Module 2. Lessons 5 and 6 joined tables with inner joins; this lesson keeps the rows an inner join leaves out. Lesson 12 takes up `count`, `sum` and `avg`.

> **Practice:** Lab --- Outer joins · · Exercises with solutions

> **In class and afterwards.** The class goes through Why this matters, sections 1 to 3, *Outer joins in a chain* in section 4, and section 5, with the lab's Setup and Steps 1 and 3. For afterwards: *One table twice* and *Two one-to-many joins multiply* in section 4, **To read later**, the common errors and the frequent question; the lab's Steps 2, 4 and 5 and its two exercises; and the exercise page.

Lesson 10 called DuckDB from Python and passed its results on; this lesson goes back to the shop of Lesson 6, queried the same way, and asks what its inner joins left out.

## Why this matters

**Where did the customers go?** Lesson 6 asked the shop questions with inner joins. One more: how many orders has each customer placed?

``` sql
SELECT customers.customer_id, count(*)
FROM customers
JOIN orders ON customers.customer_id = orders.customer_id
GROUP BY customers.customer_id
```

The shop has 3,000 customers (the lab's Setup counts them). This query answers for 2,442 of them, $3000 - 558 = 2442$, with no error and no warning. The other 558 are missing: they never placed an order, so the join found no order to pair them with, and an inner join keeps only pairs. The guests' orders, placed with no customer, are missing too.

The missing are no error in the data. They are exactly what the marketing team asks for: the customers to write to. An inner join leaves out, with no error, every row with no partner; an **outer join** keeps it. Four questions for this lesson: how does a query **keep** a row with no partner, **find** it, **count** it as zero, and keep it **through a chain** of joins?

## 1. Keeping the rows with no partner

### Every row of one table

A small shop, small enough to trace by hand: four customers, six orders, seven order lines. Luis and Marta were referred by Ana, Pedro by Luis. Order 105 is a guest's, so its `customer_id` is `NULL`; order 103 was picked up in the shop, so it has no delivery date.

`customers`

| customer_id | name  | referred_by |
|------------:|-------|------------:|
|           1 | Ana   |        NULL |
|           2 | Luis  |           1 |
|           3 | Marta |           1 |
|           4 | Pedro |           2 |

`orders`

| order_id | customer_id | ordered_on | delivered_on |
|---------:|------------:|------------|--------------|
|      101 |           1 | 2025-01-10 | 2025-01-14   |
|      102 |           1 | 2024-11-03 | 2024-11-06   |
|      103 |           1 | 2025-03-02 | NULL         |
|      104 |           2 | 2024-06-15 | 2024-06-18   |
|      105 |        NULL | 2025-02-14 | 2025-02-17   |
|      106 |           2 | 2024-12-01 | 2024-12-04   |

`order_items`

| order_id | line | product  | quantity | price_paid |
|---------:|-----:|----------|---------:|-----------:|
|      101 |    1 | pen      |        2 |       1.50 |
|      101 |    2 | notebook |        1 |       3.00 |
|      102 |    1 | pen      |        1 |       1.50 |
|      103 |    1 | paint    |        1 |       8.00 |
|      104 |    1 | pen      |        3 |       1.50 |
|      105 |    1 | notebook |        2 |       3.00 |
|      106 |    1 | paint    |        1 |       8.00 |

A row's **partner** is a row of the other table that the `ON` condition pairs it with. The inner join of `customers` and `orders` on `customers.customer_id = orders.customer_id` gives the **pairs**: Ana with 101, 102 and 103, Luis with 104 and 106. That is 5 pairs. Marta and Pedro have no partner, and neither has order 105: its `NULL` is equal to no customer's id.

A **left join** keeps every row of the table written before `LEFT JOIN`, the **kept table**: once for each partner, or, when it has none, once with `NULL` in every column of the other table.

``` sql
SELECT ...
FROM a
LEFT JOIN b ON condition
```

The result is the inner join's rows, and one row more for each row of `a` that the condition pairs with no row of `b`. In a chain, what is written before `LEFT JOIN` is the rows built so far (section 4). `LEFT OUTER JOIN` is the same join, with a longer name.

``` sql
SELECT customers.customer_id, customers.name, orders.order_id, orders.ordered_on
FROM customers
LEFT JOIN orders ON customers.customer_id = orders.customer_id
ORDER BY customers.customer_id, orders.order_id
```

| customer_id | name  | order_id | ordered_on |
|------------:|-------|---------:|------------|
|           1 | Ana   |      101 | 2025-01-10 |
|           1 | Ana   |      102 | 2024-11-03 |
|           1 | Ana   |      103 | 2025-03-02 |
|           2 | Luis  |      104 | 2024-06-15 |
|           2 | Luis  |      106 | 2024-12-01 |
|           3 | Marta |     NULL | NULL       |
|           4 | Pedro |     NULL | NULL       |

Marta and Pedro appear once each, with `NULL` in the order's columns; Ana appears three times, once for each of her orders. The five pairs are the inner join's rows; the last two are what the left join adds. Order 105 is not here: `orders` is not the kept table.

On the shop, Step 1 of the lab counts both joins and shows two customers of the left join:

``` python
inner = con.sql("""
    SELECT count(*)
    FROM customers
    JOIN orders ON customers.customer_id = orders.customer_id""").fetchone()[0]
left = con.sql("""
    SELECT count(*)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id""").fetchone()[0]
print(f"inner join {inner:6,} rows")
print(f"left join  {left:6,} rows, {left - inner} more")

rows = con.sql("""
    SELECT customers.customer_id, customers.name, orders.order_id, orders.ordered_on
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
    WHERE customers.customer_id IN (2, 7)
    ORDER BY customers.customer_id""").fetchall()
for customer_id, name, order_id, ordered_on in rows:
    print(customer_id, name, order_id, ordered_on)  # NULL is None in Python
```

``` text
inner join 23,926 rows
left join  24,484 rows, 558 more
2 Valeria Pagan 21218 2025-08-13
7 Jorge Flores None None
```

The left join has 558 rows more than the inner join: one for each of the 558 customers with no order. Customer 7, Jorge Flores, is one of them: his order's columns are `NULL`, which Python prints as `None`.

### Right, full, and how many rows

A **right join** keeps every row of the table written after it; a **full join** keeps every row of both. A row with no partner gets `NULL` in the other table's columns.

``` sql
FROM a RIGHT JOIN b ON condition   -- the rows of b LEFT JOIN a
FROM a FULL JOIN b ON condition    -- every row of a and every row of b
```

`a RIGHT JOIN b` gives the rows of `b LEFT JOIN a`, so a right join can always be written as a left join with its tables swapped. `FULL OUTER JOIN` is the same join as `FULL JOIN`. The three, left, right and full, are the **outer joins**.

Their rows can be counted before running them. Take the pairs, the inner join's rows, and add the rows with no partner that each join keeps: the left join adds the rows of `a` with no partner, the right join those of `b`, the full join both. With $p$ pairs, $u_a$ rows of `a` and $u_b$ rows of `b` with no partner:

$$
\text{inner} = p, \qquad \text{left} = p + u_a, \qquad \text{right} = p + u_b, \qquad \text{full} = p + u_a + u_b.
$$

A row with several partners counts once for each of them in $p$. In the small shop, $p = 5$ (Ana's three orders and Luis's two), $u_a = 2$ (Marta and Pedro) and $u_b = 1$ (order 105):

| join  |              rows |
|-------|------------------:|
| inner |           $p = 5$ |
| left  |     ${5 + 2 = 7}$ |
| right |     ${5 + 1 = 6}$ |
| full  | ${5 + 2 + 1 = 8}$ |

The full join's one row that the left join lacks is order 105, with `NULL` for the customer:

| customer_id | name | order_id | ordered_on |
|------------:|------|---------:|------------|
|        NULL | NULL |      105 | 2025-02-14 |

The right join gives the orders' 6 rows, no more: each order points to one customer's key, or to none, so each order has at most one partner. Whenever each row of `b` points to the key of `a`, or to nothing, $p + u_b$ is the number of rows of `b`.

*Figure: The small shop: each order linked to its customer. The shaded rows have no partner: a left join keeps Marta and Pedro, a right join keeps order 105, a full join keeps all three.*

Read the figure as a count: the lines are the 5 pairs, the shaded rows are the rows with no partner. A left join of `customers` and `orders` gives the lines and the two shaded customers, 7 rows; a right join, the lines and the shaded order, 6; a full join, the lines and all three shaded rows, 8.

On the shop, Step 1's output above gives the pairs, the inner join's 23,926 rows, and the 558 customers with no order. How many orders are a guest's, and so how many rows the right and full joins give, is the question of Step 1 of the lab.

## 2. The rows with no partner, and zero

### The rows with no partner

The marketing team wants the customers who never ordered. After a left join, they are the rows kept with `NULL`; a test on the other table's key picks them out:

``` sql
SELECT ...
FROM a
LEFT JOIN b ON condition
WHERE b.key IS NULL
```

This is called an **anti-join**: the rows of `a` with no partner in `b`. In the small shop:

``` sql
SELECT customers.name
FROM customers
LEFT JOIN orders ON customers.customer_id = orders.customer_id
WHERE orders.order_id IS NULL
```

The result is Marta and Pedro.

**Why the key.** `orders.order_id` is never `NULL` in a row that has a partner, since every order has an id; only a row kept with no partner has `NULL` there. The column the `ON` compares with `=`, here `orders.customer_id`, works as well: a row whose `customer_id` is `NULL` equals no customer and is never a partner. Another column of `orders` may be `NULL` in a real order. Test `orders.delivered_on` instead:

``` sql
SELECT customers.name, orders.order_id
FROM customers
LEFT JOIN orders ON customers.customer_id = orders.customer_id
WHERE orders.delivered_on IS NULL
```

This lists Ana, Marta and Pedro. Ana has three orders, and order 103, picked up in the shop, has `NULL` in its own `delivered_on`: she is listed with a partner. And the test needs the left join: an inner join has no row without a partner, so `WHERE orders.order_id IS NULL` after it finds nothing.

On the shop, the 558 rows of Step 1's output are such rows: Step 2 of the lab lists those customers.

### Counting zero

How many orders has each customer placed, zero included? After a left join, `count(b.key)` gives 0 for a row with no partner; `count(*)` gives 1, since that row is one row.

``` sql
SELECT customers.name, count(orders.order_id), count(*)
FROM customers
LEFT JOIN orders ON customers.customer_id = orders.customer_id
GROUP BY customers.customer_id, customers.name
ORDER BY customers.customer_id
```

| name  | count(orders.order_id) | count(\*) |
|-------|-----------------------:|----------:|
| Ana   |                      3 |         3 |
| Luis  |                      2 |         2 |
| Marta |                      0 |         1 |
| Pedro |                      0 |         1 |

`count(x)` counts the rows with a value in `x`, and skips `NULL`, as `count(DISTINCT x)` skipped it in Lesson 2. Marta's one row has `NULL` in `orders.order_id`, so `count(orders.order_id)` gives 0; `count(*)` counts the row itself, 1. For Ana and Luis, every row has a partner, and both counts agree. Lesson 12 takes up `count`, `sum` and `avg` in full.

A `sum` over nothing but `NULL` is `NULL`, not 0: section 4 shows it, and `coalesce`, which turns it into 0.

## 3. Where a condition goes

Which customers ordered in 2025, and how many orders did each place, zero included? The year is a condition on `orders`, and in a left join it has two places, with two meanings.

In `a LEFT JOIN b`, the condition in `ON` chooses each row's partners, and a row of `a` that finds none is still kept, with `NULL`. A condition in `WHERE` is tested after the join, on every row it gave. So a condition that chooses `b`'s rows goes in `ON`:

``` sql
FROM a
LEFT JOIN b ON a.key = b.a_key AND condition on b
```

In `WHERE`, a comparison with `b`'s columns is not true on the `NULL`s of the rows kept with no partner, so it drops them: what is left are the rows of an inner join with that condition. A right join is the same, mirrored.

The small shop, with the year in `ON`:

``` sql
SELECT customers.name, orders.order_id
FROM customers
LEFT JOIN orders ON customers.customer_id = orders.customer_id
                AND orders.ordered_on >= '2025-01-01'
                AND orders.ordered_on < '2026-01-01'
ORDER BY customers.customer_id, orders.order_id
```

| name  | order_id |
|-------|---------:|
| Ana   |      101 |
| Ana   |      103 |
| Luis  |     NULL |
| Marta |     NULL |
| Pedro |     NULL |

Every customer is still there. Luis's two orders are from 2024, so the year leaves him no partner, and he is kept with `NULL`. The same year in `WHERE`:

``` sql
SELECT customers.name, orders.order_id
FROM customers
LEFT JOIN orders ON customers.customer_id = orders.customer_id
WHERE orders.ordered_on >= '2025-01-01'
  AND orders.ordered_on < '2026-01-01'
ORDER BY customers.customer_id, orders.order_id
```

| name | order_id |
|------|---------:|
| Ana  |      101 |
| Ana  |      103 |

Luis, Marta and Pedro are gone, as in an inner join, for two reasons. Marta's and Pedro's rows have `NULL` in `orders.ordered_on`, and `NULL >= '2025-01-01'` is `NULL`, not true. Luis's two rows carry his 2024 dates, which fail the test: the join itself has no year, so it pairs him with both of his orders. `WHERE` drops their four rows.

With the year in `ON`, each customer's 2025 orders count as in section 2:

| name  | count(orders.order_id) | count(\*) |
|-------|-----------------------:|----------:|
| Ana   |                      2 |         2 |
| Luis  |                      0 |         1 |
| Marta |                      0 |         1 |
| Pedro |                      0 |         1 |

and adding `WHERE orders.order_id IS NULL` to the query with the year in `ON` lists the customers with no order in 2025: Luis, Marta and Pedro.

**The kept table's condition goes in `WHERE`.** A condition meant to filter `a`, the kept table, removes none of its rows when written in `ON`: it only takes partners away. With `customers.name = 'Luis'` added to the `ON` of the left join of `customers` and `orders`:

| name  | order_id |
|-------|---------:|
| Ana   |     NULL |
| Luis  |      104 |
| Luis  |      106 |
| Marta |     NULL |
| Pedro |     NULL |

Every customer is still there; only Luis kept his orders. To keep Luis alone, the test goes in `WHERE`.

On the shop, Step 3 of the lab puts 2025 in each place:

``` python
YEAR_IN_ON = """
    SELECT count(*)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
                    AND orders.ordered_on >= '2025-01-01'
                    AND orders.ordered_on < '2026-01-01'"""
YEAR_IN_WHERE = """
    SELECT count(*)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
    WHERE orders.ordered_on >= '2025-01-01'
      AND orders.ordered_on < '2026-01-01'"""
print(f"the year in ON:    {con.sql(YEAR_IN_ON).fetchone()[0]:6,} rows")
print(f"the year in WHERE: {con.sql(YEAR_IN_WHERE).fetchone()[0]:6,} rows")

no_order = con.sql(YEAR_IN_ON + """
    WHERE orders.order_id IS NULL""").fetchone()[0]
print(f"customers with no order in 2025: {no_order}")
```

``` text
the year in ON:    10,122 rows
the year in WHERE:  9,394 rows
customers with no order in 2025: 728
```

The two places differ by $10122 - 9394 = 728$ rows: the 728 customers with no order in 2025, each kept once with `NULL` when the year is in `ON`, and dropped when it is in `WHERE`.

For an inner join, the place makes no difference: an inner join keeps only pairs, so a condition in `ON` and the same condition in `WHERE` give the same rows. Exercise 4 of the exercise page works the same mistake on the university.

## 4. Chains, and a table twice

### Outer joins in a chain

In a chain, each join takes the rows built so far. A row an outer join kept with `NULL` meets the next join with `NULL` in those columns, and a later inner join whose `ON` compares one of them with `=` finds it no partner, and drops it. So once a row is kept with `NULL`, each later join reached through it is a left join too.

The small shop's revenue by customer, with an inner join after the left one:

``` sql
SELECT customers.name,
       round(sum(order_items.quantity * order_items.price_paid), 2)
FROM customers
LEFT JOIN orders ON customers.customer_id = orders.customer_id
JOIN order_items ON orders.order_id = order_items.order_id
GROUP BY customers.customer_id, customers.name
ORDER BY customers.customer_id
```

gives Ana 15.50 and Luis 12.50, by hand from `order_items`:

$$
\begin{aligned}
2 \cdot 1.50 + 1 \cdot 3.00 + 1 \cdot 1.50 + 1 \cdot 8.00 &= 15.50\\[6pt]
3 \cdot 1.50 + 1 \cdot 8.00 &= 12.50
\end{aligned}
$$

Ana's lines are those of orders 101, 102 and 103; Luis's, those of 104 and 106. Marta and Pedro are gone: the left join kept them with `NULL` in `orders.order_id`, and the inner join on `orders.order_id = order_items.order_id` found them no line. Both joins left:

``` sql
SELECT customers.name,
       round(sum(order_items.quantity * order_items.price_paid), 2),
       coalesce(round(sum(order_items.quantity * order_items.price_paid), 2), 0)
FROM customers
LEFT JOIN orders ON customers.customer_id = orders.customer_id
LEFT JOIN order_items ON orders.order_id = order_items.order_id
GROUP BY customers.customer_id, customers.name
ORDER BY customers.customer_id
```

| name  |   sum | coalesce(sum, 0) |
|-------|------:|-----------------:|
| Ana   | 15.50 |            15.50 |
| Luis  | 12.50 |            12.50 |
| Marta |  NULL |             0.00 |
| Pedro |  NULL |             0.00 |

Marta and Pedro are back. Their `sum` is `NULL`: a `sum` over nothing but `NULL` is `NULL`, not 0. `coalesce(x, 0)` gives the first of its values that is not `NULL`, so it gives 0 when the sum is `NULL`, and the sum itself otherwise.

On the shop, Step 4 of the lab counts the customers left by each chain:

``` python
lost = con.sql("""
    SELECT count(DISTINCT customers.customer_id)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
    JOIN order_items ON orders.order_id = order_items.order_id""").fetchone()[0]
kept = con.sql("""
    SELECT count(DISTINCT customers.customer_id)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
    LEFT JOIN order_items ON orders.order_id = order_items.order_id""").fetchone()[0]
print(f"customers, then JOIN order_items:      {lost:5,}")
print(f"customers, then LEFT JOIN order_items: {kept:5,}")

revenue = con.sql("""
    SELECT customers.customer_id,
           round(sum(order_items.quantity * order_items.price_paid), 2),
           coalesce(round(sum(order_items.quantity * order_items.price_paid), 2), 0)
    FROM customers
    LEFT JOIN orders ON customers.customer_id = orders.customer_id
    LEFT JOIN order_items ON orders.order_id = order_items.order_id
    WHERE customers.customer_id IN (2, 7)
    GROUP BY customers.customer_id
    ORDER BY customers.customer_id""").fetchall()
for customer_id, total, or_zero in revenue:
    print(customer_id, total, or_zero)              # sum, then coalesce(sum, 0)
```

``` text
customers, then JOIN order_items:      2,442
customers, then LEFT JOIN order_items: 3,000
2 82.01 82.01
7 None 0.0
```

The inner join at the end of the chain loses $3000 - 2442 = 558$ customers, the 558 with no order of Step 1, though the first join was a left join. Customer 7, Jorge Flores, has no order: his sum is `None`, and `coalesce` makes it 0.

**A condition in a later join's `ON`.** A left join's `ON` chooses partners for the rows built so far; it removes none of them. The small shop's catalog, `products`:

| product  | list_price |
|----------|-----------:|
| eraser   |       0.75 |
| notebook |       3.00 |
| paint    |       8.00 |
| pen      |       1.50 |

The eraser was never sold. Each product's quantity sold in 2025, every product listed:

``` sql
SELECT products.product, coalesce(sum(order_items.quantity), 0)
FROM products
LEFT JOIN order_items ON products.product = order_items.product
LEFT JOIN orders ON orders.order_id = order_items.order_id
                AND orders.ordered_on >= '2025-01-01'
                AND orders.ordered_on < '2026-01-01'
GROUP BY products.product
ORDER BY products.product
```

gives eraser 0, notebook 3, paint 2 and pen 6: every year's quantity. The year is in the `ON` of the join to `orders`, so it only takes the 2024 lines' orders away, leaving those lines with `NULL` for the order; it removes none of the lines, and all of them are summed. Pen's 6 is $2 + 1 + 3 = 6$, from orders 101, 102 and 104, two of them from 2024. In `WHERE`, the year would keep only 2025's lines, but it would drop the eraser too: its one row has `NULL` in `orders.ordered_on`. Neither place gives every product with only 2025's quantities.

The fix: make 2025's lines first, as a table of their own (`CREATE TABLE ... AS`, as in Lesson 6), then join the products to it.

``` sql
CREATE TABLE lines_2025 AS
SELECT order_items.*
FROM order_items
JOIN orders ON orders.order_id = order_items.order_id
WHERE orders.ordered_on >= '2025-01-01'
  AND orders.ordered_on < '2026-01-01';

SELECT products.product, coalesce(sum(lines_2025.quantity), 0)
FROM products
LEFT JOIN lines_2025 ON products.product = lines_2025.product
GROUP BY products.product
ORDER BY products.product
```

`lines_2025` has 4 rows, the lines of orders 101, 103 and 105. The result: eraser 0, notebook 3 ($1 + 2 = 3$), paint 1, pen 2: the eraser kept with 0, and only 2025's quantities. Exercise 2 of the lab does the same on the shop.

### One table twice

Who referred each customer? The referrer is a customer too, so the query reads `customers` twice. A table read twice needs another name, an **alias**, for one of its uses:

``` sql
FROM t
LEFT JOIN t AS other ON t.column = other.key
```

After `AS other`, that use's columns are written `other.column`, never with the table's own name. In the small shop:

``` sql
SELECT customers.name, friend.name
FROM customers
LEFT JOIN customers AS friend ON customers.referred_by = friend.customer_id
ORDER BY customers.customer_id
```

| customer | referred by |
|----------|-------------|
| Ana      | NULL        |
| Luis     | Ana         |
| Marta    | Ana         |
| Pedro    | Luis        |

A table joined to itself like this is a **self-join**. Ana was referred by nobody, so her `referred_by` is `NULL` and she has no partner: the left join keeps her with `NULL`. As an inner join, the same query gives 3 rows, and Ana is gone.

Without the alias, DuckDB cannot tell the two uses apart:

``` sql
SELECT customers.name
FROM customers
LEFT JOIN customers ON customers.referred_by = customers.customer_id
```

It refuses the query with Binder Error: Ambiguous reference to table customers, and asks to alias one of the tables. Step 5 of the lab reads `orders` twice, as `o24` and `o25`.

### Two one-to-many joins multiply

Each customer's orders, and the customers each one referred, in one query: two left joins from `customers`. Here each customer is matched to the customers whose `referred_by` is their id, so the alias is a new one, `referred` (`friend` was the referrer).

``` sql
SELECT customers.name, count(orders.order_id), count(referred.customer_id)
FROM customers
LEFT JOIN orders ON customers.customer_id = orders.customer_id
LEFT JOIN customers AS referred ON referred.referred_by = customers.customer_id
GROUP BY customers.customer_id, customers.name
ORDER BY customers.customer_id
```

| name  | orders | referred |
|-------|-------:|---------:|
| Ana   |      6 |        6 |
| Luis  |      2 |        2 |
| Marta |      0 |        0 |
| Pedro |      0 |        0 |

Ana has 3 orders and referred 2 customers, yet both counts say 6. The second join takes the rows built so far, Ana's three order rows, and pairs each with each of her 2 referred customers. This is **fan-out**: one row joined by left joins to two tables that hold $m$ and $n$ rows for it gets a row for each pairing,

$$
m \cdot n \text{ rows,}
$$

a side with no row counting as one row of `NULL`. Ana: $3 \cdot 2 = 6$. Luis, 2 orders and 1 referred: $2 \cdot 1 = 2$. Marta, no order and no one referred: $1 \cdot 1 = 1$ row, and both her counts are 0. A count of either side is multiplied by the other side's rows, unless it counts each key once:

``` sql
SELECT customers.name, count(DISTINCT orders.order_id), count(DISTINCT referred.customer_id)
```

| name  | orders | referred |
|-------|-------:|---------:|
| Ana   |      3 |        2 |
| Luis  |      2 |        1 |
| Marta |      0 |        0 |
| Pedro |      0 |        0 |

## 5. Which join for which question

Choose the join from the rows the answer must keep. The table each of whose rows must appear (each customer, zero orders included) is the kept one, written first in a `LEFT JOIN`. Use an inner join when only rows with a partner count, and a full join when two lists are compared and either may hold rows the other lacks. Then say what the result leaves out. On the small shop:

| question | kept table, join | condition | leaves out |
|----|----|----|----|
| each customer's 2025 orders, zero included | `customers LEFT JOIN orders`, `count(orders.order_id)` | the year in `ON` | the guest's order 105 |
| 2025's orders with their customer's name, the guest's too | `orders LEFT JOIN customers` | the year in `WHERE`: a column of the kept table | the customers with no 2025 order |
| the customers who never ordered | `customers LEFT JOIN orders` | `orders.order_id IS NULL` in `WHERE` | nothing the question asks for |
| the customers of two years compared, each list's rows kept | a full join of the two lists | each year in making its list | the customers in neither list |

The second row is what Lesson 6 did in its star with an inner join: there, row 0 of the customer dimension, the unknown member, gave each guest's order a partner. In the normalized tables, `orders LEFT JOIN customers` keeps the guest's order 105 with `NULL` in the customer's columns.

The fourth is Exercise 1 of the lab, on the shop's buyers of two years. A share of one of the two lists, such as the part of last year's buyers who bought again, is taken over that list: the full join's rows also hold the other list's customers, who were never in it. An inner join is right where only pairs count: the lines of an order with their products.

## To read later

Four more things, none needed for the exercises.

1.  **`USING` and `NATURAL JOIN`.** When the column has one name in both tables, `JOIN orders USING (customer_id)` says the same as `ON customers.customer_id = orders.customer_id`. `NATURAL JOIN` joins on every name the two tables share. These pages do not use either.

2.  **Parentheses.** A join in parentheses is made first, so a restriction can come before the outer join:

    ``` sql
    SELECT products.product, coalesce(sum(order_items.quantity), 0)
    FROM products
    LEFT JOIN (order_items
               JOIN orders ON orders.order_id = order_items.order_id
                          AND orders.ordered_on >= '2025-01-01'
                          AND orders.ordered_on < '2026-01-01')
           ON products.product = order_items.product
    GROUP BY products.product
    ORDER BY products.product
    ```

    gives the same rows as `lines_2025` in section 4. Lesson 14's common table expressions name such rows inside the query; these pages use a table, `CREATE TABLE ... AS`.

3.  **`CROSS JOIN`** pairs every row with every row, with no condition: the small shop's `customers CROSS JOIN orders` has $4 \cdot 6 = 24$ rows.

4.  **How an engine finds the partners.** It usually builds a hash table on one of the tables, as in a data structures course, and looks each row of the other up in it. The answer does not depend on how the partners are found.

## Common errors

- **Taking the left join's rows to be the rows of its left table.** The small shop's left join of `customers` and `orders` has 7 rows, not 4: Ana appears once for each of her three orders. Count the pairs, then add the rows with no partner: inner 5, left 7, right 6, full 8.
- **Testing `IS NULL` on any column of the other table.** `WHERE orders.delivered_on IS NULL` lists Ana, Marta and Pedro: Ana has an order with no delivery date. Test the other table's key, or the column the `ON` compares with `=`.
- **Counting partners with `count(*)`.** `count(*)` counts rows, and a customer with no order is one row: Marta gets 1. `count(orders.order_id)` gives her 0. The counts by customer, `count(orders.order_id)` then `count(*)`: Ana 3 and 3, Luis 2 and 2, Marta 0 and 1, Pedro 0 and 1.
- **Putting the other table's condition in `WHERE` because it is about that table.** The year in `WHERE` leaves only Ana's orders 101 and 103: Luis, Marta and Pedro are dropped, as in an inner join. In a left join, a condition that chooses the other table's rows goes in `ON`.

## A frequent question

**"Why not pandas' `merge`?"** It has the same joins: `df.merge(other, on="key", how="left")`, and `how="right"`, `how="outer"` (the full join) and `how="inner"`. And DuckDB queries a DataFrame by its name (Lesson 10), so the two meet easily. One difference matters for this lesson: pandas pairs a missing key with a missing key, and SQL's `=` never does. Two DataFrames, each with the keys 1 and `NaN`, merged on the key with pandas 2.2.3's default, `how="inner"`, give 2 rows; the same tables in an inner join in SQL, with `NULL` for the missing key, give 1. Use SQL where the tables are, and pandas on a result that fits in memory.

## Exercises

- In the lab, after its five steps, you have two tasks: *kept, lost and gained* (Exercise 1 of the lab), where you compare the shop's buyers of two years with a full join, and *December, product by product* (Exercise 2 of the lab), where every product is listed with its December revenue.
- In the exercises with solutions, on a small university, some in boxes that run SQL in the page:
  - *Keeping every row* (Exercises 1 and 2): sections per professor, and how many rows a join gives.
  - *No partner, and where a condition goes* (Exercises 3 and 4): courses not offered in August, and a colleague's count.
  - *Chains and a table twice* (Exercises 5 and 6): each course and its prerequisite, and enrollments with telephones.
  - *Choosing the join* (Exercises 7 and 8): true or false, and a library.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Outer join, left join** | every row of one table must appear | `a LEFT JOIN b ON condition`: the inner join's rows, plus each row of `a` with no partner once, `NULL` in `b`'s columns |
| **Right join, full join** | every row of the second table, or of both | `a RIGHT JOIN b` is `b LEFT JOIN a`; rows: inner $p$, left $p+u_a$, right $p+u_b$, full $p+u_a+u_b$ |
| **Rows with no partner, anti-join** | who never ordered, what never sold | `a LEFT JOIN b ON ...` then `WHERE b.key IS NULL`, on a column never `NULL` in a row with a partner |
| **Counting zero** | a count or a total per row of the kept table | `count(b.key)` gives 0 with no partner, `count(*)` gives 1; `coalesce(sum(...), 0)` |
| **ON or WHERE** | a condition in an outer join | the other table's condition in `ON`; the kept table's in `WHERE`; an inner join: either |
| **Outer joins in a chain, fan-out** | three tables or more | a later join through a row kept with `NULL` is a `LEFT JOIN`; restrict first, `CREATE TABLE ... AS`; two one-to-many joins give $m\cdot n$ rows: count `DISTINCT` keys |
| **Alias, self-join** | a table read twice | `customers AS friend`, then `friend.name` |
| **Choosing the join** | an analytical question | the table each of whose rows must appear is the kept one; say what the result leaves out |

## Key points

- `a LEFT JOIN b` keeps every row of a, with each partner in b or once with `NULL` in b's columns; `RIGHT JOIN` keeps b's rows, `FULL JOIN` both. The rows of a with no partner: `WHERE b.key IS NULL`, on b's key, never `NULL` in a row that has a partner.
- Count before you run: the inner join's pairs, plus the rows with no partner that each outer join keeps: a left join adds a's, a right join b's, a full join both.
- In `a LEFT JOIN b` (a right join mirrored), a condition that chooses b's rows goes in `ON`; as a comparison in `WHERE` it drops the rows kept with `NULL`, and so does a later inner join on their `NULL` columns. `COUNT(b.key)` gives 0 for a row with no partner, `COUNT(*)` gives 1.
- Choose the join from the rows the answer must keep, and say what it leaves out: the table each of whose rows must appear is the kept one, and a share is taken over the list it is a share of.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **The syntax:** DuckDB 1.3's FROM and JOIN Clauses, every join DuckDB knows, outer joins and `USING` included.
- **A tutorial:** PostgreSQL 16's Joins Between Tables, inner and outer joins, and a table joined to itself, on a small weather database.
- **`ON` against `WHERE`:** PostgreSQL 16's Table Expressions, whose section 7.2.1.1 shows a condition in an outer join's `ON` and the same condition in `WHERE` giving different rows.
- **The pandas side:** pandas 2.2's DataFrame.merge, the `how` argument and its four joins.
