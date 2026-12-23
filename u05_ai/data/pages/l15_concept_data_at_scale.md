# Lesson 15: Data at Scale: Generating and Loading Ten Million Rows

## Learning objectives

By the end of this lesson you will be able to:

- **Generate** and load a large table from a small real one: (a) k copies with new keys computed from the old key and the copy's number, in one statement (`CROSS JOIN range`), child rows included; (b) whole rows drawn with a seeded generator, all at once (NumPy), joined to the real rows they pick; (c) loaded by one statement and written to Parquet in an order you choose. *(Apply)*
- **Work out** by hand, for a small table and a factor k: each copy's key under either formula and the row a key comes from; the rows, sums, averages and different values the copies must have; the rows a given list of picks generates; the statements and vectors a load takes a row at a time, in batches or in one statement. *(Apply)*
- **Check** a generated or loaded table against its rules and its source, and diagnose what broke: the key test, rows with no partner both ways, sums against the factor, copies with no new keys, whose join gives k times k the real rows, a column drawn apart from what it depends on, a check that passes on wrong data; and compare two ways of generating or loading by a measurement beside its control. *(Analyze)*
- **Choose**, for a purpose (a test whose answers are known, a benchmark of a larger business, a load test of a rule), the generator, the keys to renumber and the order of the rows, and judge what the generated data keep and lose: the rows, the different values, what goes together, the rules, the order. *(Evaluate)*

> **Where this sits:** the seventh lesson of Module 2. Lessons 11 to 14 asked questions of the shop and the earthquake catalog; this lesson makes the shop large enough to measure, and Lesson 16 measures it.

> **Practice:** Lab --- Data at scale · · Exercises with solutions

> **In class and afterwards.** The class goes through Why this matters and sections 1 to 5, with the lab's Setup and Steps 1 and 2. This page quotes whole the given cells of Steps 1 to 4 and Step 5's cell that counts row groups, so the class needs no Step it has not run. For afterwards: **Three more things**, the common errors and the frequent question; the lab's Steps 3, 4 and 5 and its two exercises; and the exercise page.

Lesson 14 finished the module's queries, on tables of a few thousand rows; Lesson 9 and Lesson 10 showed that what a store does well shows only on many rows. This lesson makes those rows.

## Why this matters

**"Ten million order lines, each column like the shop's, and 11.2% of the orders have none."** A colleague needed ten million lines for a benchmark and drew each column of `items_c` by itself from the real column's values, each line's order at random among 4,590,000 orders. Every column looks like the shop's: the same quantities, the same prices. Yet 513,184 of those orders, 11.2 percent, have no line at all (Step 4 of the lab counts them), and the shop of Lesson 6 has no order without a line.

The shop has 3,000 customers, 25,500 orders and 55,846 lines; Lesson 16 needs ten million rows. A program has to make them, and the rows it makes keep only what the program puts in. Four questions for this lesson: how to make ten million rows that keep the shop's rules, how to load them, how to check them, and in what order to write them.

## 1. Where ten million rows come from

**Synthetic data** are rows a program generates to stand in for data we do not have, here at the size a benchmark needs. The **scale factor** $k$ says how many times the real rows. The shop's lines are 55,846; ten million is about 179 times that, and the lab takes $k = 180$, the smallest whole number that takes the lines past ten million:

| table       | the shop | times $k = 180$ |
|-------------|---------:|----------------:|
| customers   |    3,000 |         540,000 |
| orders      |   25,500 |       4,590,000 |
| order lines |   55,846 |      10,052,280 |

A generator is a model of the real data, and its rows keep only what it puts in. It decides five things, which section 5 comes back to:

1.  the **number of rows**;
2.  **each column's values**: which values, and how often;
3.  **what goes together**: an order and its lines, a quantity and the price it was paid at;
4.  **the rules**: keys, foreign keys, at least one line an order;
5.  **the order** of the rows.

This lesson's three generators differ in what they keep. The **copies** (section 2) repeat each real row k times with a new key: each order keeps its lines and the keys stay keys, but nothing new appears. **Resampling** (section 3) picks whole real orders at random, as many as we want, and keeps each order with its lines. **Columns drawn apart** (section 3 too) draw each column by itself, and keep each column's values but not what goes with what: the hook's orders with no line.

A generator that draws at random takes a **seed**: `rng = np.random.default_rng(seed)` makes NumPy's generator, and with the same seed, the same NumPy version and the same calls it draws the same values at each run. That is what lets a result be checked again, as Lesson 9 asked of every measurement. The copies draw nothing, and need no seed.

## 2. Copies with new keys

### k copies in one statement

To follow each statement by hand, a toy shop: three products, four orders, six lines. Order 2 is a guest's, so its `customer_id` is `NULL`; pencils are bought by ten, backpacks one at a time.

`products`

| product_id | name     | price |
|-----------:|----------|------:|
|          1 | Pencil   |  1.25 |
|          2 | Notebook |  4.00 |
|          3 | Backpack | 30.00 |

`orders`

| order_id | customer_id | ordered_on |
|---------:|------------:|------------|
|        1 |           7 | 2025-08-04 |
|        2 |      `NULL` | 2025-08-11 |
|        3 |           9 | 2025-09-02 |
|        4 |           7 | 2025-09-15 |

`order_items`

| order_id | line | product_id | quantity | price_paid |
|---------:|-----:|-----------:|---------:|-----------:|
|        1 |    1 |          1 |       10 |       1.25 |
|        1 |    2 |          2 |        3 |       4.00 |
|        2 |    1 |          3 |        1 |      30.00 |
|        3 |    1 |          2 |        2 |       4.00 |
|        3 |    2 |          1 |        5 |       1.25 |
|        4 |    1 |          3 |        1 |      30.00 |

The toy's revenue, the sum of `quantity * price_paid`, is $12.50 + 12.00 + 30.00 + 8.00 + 6.25 + 30.00 = 98.75$, and $98.75 / 4 \approx 24.69$ an order.

`CROSS JOIN` pairs each row of one table with each row of the other, with no condition. DuckDB's `range(1, 4)` is a table of one column, the numbers 1, 2, 3: the stop is left out, $[1, 4)$, as in Lesson 14. So `orders AS o CROSS JOIN range(1, 4) AS c(i)` gives every order with every number $i$, 4 times 3 rows: three copies of each order, and `c.i` says which copy a row is.

Three copies with the old `order_id` would give the key 1 three times. Each copy needs a **new key**, computed from the old key $j$ and the copy's number $i$. Two formulas do it. In the first, row $j$'s copies take $k$ numbers in a block, so each row's copies stay together; in the second, copy 1 of every row comes first, then copy 2, and so on, so the table comes copy after copy ($n$ at least the largest old key):

$$
\underbrace{(j - 1)\,k + i}_{\text{each row's copies together}}
\qquad\text{or}\qquad
\underbrace{(i - 1)\,n + j}_{\text{copy after copy},\ 1 \le j \le n}
\qquad (1 \le i \le k)
$$

Each is a key when the old keys are different whole numbers from 1 (up to $n$ for the second). Under the first, row $j$'s copies take the numbers from $(j - 1)\,k + 1$ to $j\,k$, and the next row's block starts after it, so no two copies share a number; the second is the same argument with the roles of $i$ and $j$ swapped. Either way, $k$ copies of $n$ rows are $k\,n$ rows.

The orders' copies, each order's copies together, customers renumbered too:

``` sql
SELECT (o.order_id - 1) * 3 + c.i AS order_id,
       (o.customer_id - 1) * 3 + c.i AS customer_id,
       o.ordered_on
FROM orders AS o CROSS JOIN range(1, 4) AS c(i)
ORDER BY order_id
```

| order_id | customer_id | ordered_on |
|---------:|------------:|------------|
|        1 |          19 | 2025-08-04 |
|        2 |          20 | 2025-08-04 |
|        3 |          21 | 2025-08-04 |
|        4 |      `NULL` | 2025-08-11 |
|        5 |      `NULL` | 2025-08-11 |
|        6 |      `NULL` | 2025-08-11 |
|        7 |          25 | 2025-09-02 |
|        8 |          26 | 2025-09-02 |
|        9 |          27 | 2025-09-02 |
|       10 |          19 | 2025-09-15 |
|       11 |          20 | 2025-09-15 |
|       12 |          21 | 2025-09-15 |

Trace the first row: copy 1 of order 1 gets $(1 - 1)\cdot 3 + 1 = 1$, and its customer 7 becomes $(7 - 1)\cdot 3 + 1 = 19$. The guest's order 2 keeps `NULL` in every copy: `NULL - 1` is `NULL`, and so is `(NULL - 1) * 3 + c.i`. Customer 7 ordered twice, orders 1 and 4, and copy $i$ of both orders goes to the same new customer, 19, 20 or 21: each copy is a whole shop of its own. Renumbering the customers is a choice, and section 5 weighs it.

A line's `order_id` is a foreign key to `orders`. It takes the **same formula** with the same copy number, so a line of copy $i$ points to copy $i$ of its own order:

``` sql
SELECT (it.order_id - 1) * 3 + c.i AS order_id,
       it.line, it.product_id, it.quantity, it.price_paid
FROM order_items AS it CROSS JOIN range(1, 4) AS c(i)
```

Order 3's two lines become the lines of its copies 7, 8 and 9:

| order_id | line | product_id | quantity | price_paid |
|---------:|-----:|-----------:|---------:|-----------:|
|        7 |    1 |          2 |        2 |       4.00 |
|        7 |    2 |          1 |        5 |       1.25 |
|        8 |    1 |          2 |        2 |       4.00 |
|        8 |    2 |          1 |        5 |       1.25 |
|        9 |    1 |          2 |        2 |       4.00 |
|        9 |    2 |          1 |        5 |       1.25 |

Copy 2 of order 3, under each formula, with $k = 3$ copies of $n = 4$ orders:

$$
\begin{aligned}
(3 - 1)\cdot 3 + 2 &= 6 + 2 = 8 &&\text{(each order's copies together)}\\[6pt]
(2 - 1)\cdot 4 + 3 &= 4 + 3 = 7 &&\text{(copy after copy)}
\end{aligned}
$$

And back: under the first formula, divide $m - 1$, a new key less 1, by $k$. The quotient plus 1 is the order, and the remainder plus 1 is the copy. In symbols, order $\lfloor (m - 1) / k \rfloor + 1$ and copy $(m - 1) \bmod k + 1$, where $\lfloor\ \rfloor$ keeps the quotient's whole part and $\bmod$ gives the remainder. The id 11 comes from order $\lfloor 10 / 3 \rfloor + 1 = 4$, copy $10 \bmod 3 + 1 = 2$; indeed $(4 - 1)\cdot 3 + 2 = 11$. Under the second formula the roles swap: divide $m - 1$ by $n$, and the quotient plus 1 is the copy, the remainder plus 1 the order. The id 7, with $n = 4$, gives $6 = 1 \cdot 4 + 2$: copy 2 of order 3.

The shop, $k = 180$ times, is the same three statements, one for each table (Step 1 of the lab):

``` python
K = 180                                             # the scale factor
con.sql(f"""
    CREATE TABLE customers_x AS
    SELECT (cu.customer_id - 1) * {K} + c.i AS customer_id,
           cu.name, cu.town, cu.joined_on
    FROM customers AS cu CROSS JOIN range(1, {K} + 1) AS c(i)""")
con.sql(f"""
    CREATE TABLE orders_x AS
    SELECT (o.order_id - 1) * {K} + c.i AS order_id,
           (o.customer_id - 1) * {K} + c.i AS customer_id,
           o.ordered_on
    FROM orders AS o CROSS JOIN range(1, {K} + 1) AS c(i)""")
con.sql(f"""
    CREATE TABLE items_x AS
    SELECT (it.order_id - 1) * {K} + c.i AS order_id,
           it.line, it.product_id, it.quantity,
           CAST(it.price_paid AS DECIMAL(8, 2)) AS price_paid
    FROM order_items AS it CROSS JOIN range(1, {K} + 1) AS c(i)""")
for name in ["customers_x", "orders_x", "items_x"]:
    n = con.sql(f"SELECT count(*) FROM {name}").fetchone()[0]
    print(f"{name:12} {n:10,} rows")
```

``` text
customers_x     540,000 rows
orders_x      4,590,000 rows
items_x      10,052,280 rows
```

Each count is 180 times the shop's: 540,000 customers, 4,590,000 orders and 10,052,280 lines. The customers' copies take the customers' formula, and the orders' `customer_id` takes it too, so each copy's orders point to that copy's customers. `price_paid` is cast to `DECIMAL(8, 2)`, as in Lesson 6, so the sums below come out to the cent.

### Checking the copies

A generator promises things: so many rows, a key, every line with its order. A generated table is checked by **queries** against those promises:

- the **rows**: $k$ times the real ones, for copies;
- the **key test** of Lesson 2: as many different `order_id` as rows;
- **no partner, both ways** (Lesson 11): no line with no order, and, since the shop's rule asks it, no order with no line;
- each **sum** of a column not renumbered, against $k$ times the real one; and the share of `NULL`s.

On the toy's copies:

| orders | different order_id | lines | lines with no order | orders with no line |
|-------:|-------------------:|------:|--------------------:|--------------------:|
|     12 |                 12 |    18 |                   0 |                   0 |

and the sums, against the real toy's revenue 98.75 and 24.69 an order:

| revenue | revenue an order | different customer_id | guests' orders |
|--------:|-----------------:|----------------------:|---------------:|
|  296.25 |            24.69 |                     6 |              3 |

The revenue is three times the real one, $3 \cdot 98.75 = 296.25$; the revenue an order is the same, $296.25 / 12 \approx 24.69$, since the orders were tripled too. Different `customer_id` are 6, three times the real 2 (customers 7 and 9), because the customers were renumbered; kept, they would stay 2. The guest's order is now 3 orders, still one in four.

The same checks on the shop (Step 1 of the lab):

``` python
CHECKS = {
    "orders": "SELECT count(*) FROM orders_x",
    "different order_id": "SELECT count(DISTINCT order_id) FROM orders_x",
    "lines with no order": """
        SELECT count(*) FROM items_x AS it
        LEFT JOIN orders_x AS o ON o.order_id = it.order_id
        WHERE o.order_id IS NULL""",
    "orders with no line": """
        SELECT count(*) FROM orders_x AS o
        LEFT JOIN items_x AS it ON it.order_id = o.order_id
        WHERE it.order_id IS NULL""",
    "revenue, copies": """
        SELECT sum(quantity * price_paid) FROM items_x""",
    "revenue, real": """
        SELECT sum(quantity * CAST(price_paid AS DECIMAL(8, 2)))
        FROM order_items""",
}
for what, sql in CHECKS.items():
    print(f"{what:20} {con.sql(sql).fetchone()[0]:>16,}")
```

``` text
orders                      4,590,000
different order_id          4,590,000
lines with no order                 0
orders with no line                 0
revenue, copies        321,113,412.00
revenue, real            1,783,963.40
```

The key test passes on 4,590,000 orders, no row lacks its partner, and the revenue is 321,113,412.00, exactly $180 \cdot 1{,}783{,}963.40$.

**A check passed shows only that this check found nothing wrong**

Each query above looks for one kind of mistake. Lines given to **another copy's** order pass them all. Renumber the toy's lines copy after copy, $(i - 1)\,n + j$, while the orders keep each order's copies together: the three copies of order 1's line of pencils go to ids 1, 5 and 9, which are copies of orders 1, 2 and 3. Every line still has an order, every order still has lines, and the total revenue does not move: all of these checks pass on wrong data. Exercise 6 of the exercise page, part (c), builds such a table.

## 3. Drawing rows with a seed

### Whole orders picked with a seed

Copies repeat each order exactly $k$ times. **Resampling** varies them: for each new key, pick one of the $n$ real rows at random, with replacement, and take the picked row **whole**, its child rows too. The **pick** is the real row's key a new row takes. In NumPy, $N$ picks among the keys 1 to $n$ are

$$
\texttt{rng.integers(1, n + 1, size=N)},
$$

where the high end is left out, $[1, n + 1)$, so the largest pick is $n$. One call draws all $N$ at once.

On the toy, six new orders picked among the four:

``` python
rng = np.random.default_rng(29)                     # the seed
rng.integers(1, 5, size=6)                          # 4, 1, 3, 3, 1, 3
rng.integers(1, 5, size=6)                          # 3, 2, 3, 1, 4, 1
```

The first draw gives the picks 4, 1, 3, 3, 1, 3, the same at each run. The same `rng` drawing again gives other picks, 3, 2, 3, 1, 4, 1: the seed fixes the whole sequence of draws, not each draw. A table `picks(order_id, pick)` holds the new keys 1 to 6 beside the first six picks, and one join takes each picked order whole:

``` sql
SELECT p.order_id, p.pick, o.customer_id, o.ordered_on
FROM picks AS p JOIN orders AS o ON o.order_id = p.pick
```

| order_id | pick | customer_id | ordered_on |
|---------:|-----:|------------:|------------|
|        1 |    4 |           7 | 2025-09-15 |
|        2 |    1 |           7 | 2025-08-04 |
|        3 |    3 |           9 | 2025-09-02 |
|        4 |    3 |           9 | 2025-09-02 |
|        5 |    1 |           7 | 2025-08-04 |
|        6 |    3 |           9 | 2025-09-02 |

Their lines come the same way, `JOIN order_items AS it ON it.order_id = p.pick`, with `p.order_id` as the new `order_id`: each new order gets all the lines of the order it picked. Order 4 was picked once, order 1 twice, order 3 three times, order 2 never:

$$
\begin{aligned}
1 \cdot 1 + 2 \cdot 2 + 3 \cdot 2 &= 11 &&\text{(lines)}\\[6pt]
30.00 + 2 \cdot 24.50 + 3 \cdot 14.25 &= 121.75 &&\text{(revenue)}\\[6pt]
121.75 / 6 &\approx 20.29 &&\text{(revenue an order)}
\end{aligned}
$$

with order 1's revenue $12.50 + 12.00 = 24.50$, order 3's $8.00 + 6.25 = 14.25$, order 4's 30.00. Against the real toy's 24.69 an order and 25.0 percent guests' orders, the resampled toy has 20.29 and 0.0 percent: the guest's order was never picked. What goes together stays together (each new order's lines are a real order's lines, at the prices paid), and every column but the new key holds only real values. But a real row may be picked several times, once or never, so sums, shares and averages in general differ from the real ones; with another seed, in general, the table differs too.

Over many picks they differ by little. On the shop, 4,590,000 picks, as many orders as the copies (Step 3 of the lab):

``` python
N = 4_590_000                                       # as many orders as the copies
rng = np.random.default_rng(15)
picks = pd.DataFrame({"order_id": np.arange(1, N + 1),
                      "pick": rng.integers(1, 25_501, size=N)})
con.sql("""
    CREATE TABLE orders_r AS
    SELECT p.order_id, o.customer_id, o.ordered_on
    FROM picks AS p JOIN orders AS o ON o.order_id = p.pick""")
con.sql("""
    CREATE TABLE items_r AS
    SELECT p.order_id, it.line, it.product_id, it.quantity,
           CAST(it.price_paid AS DECIMAL(8, 2)) AS price_paid
    FROM picks AS p JOIN order_items AS it ON it.order_id = p.pick""")

def profile(orders, items):
    n, guests = con.sql(f"""
        SELECT count(*), count(*) - count(customer_id)
        FROM {orders}""").fetchone()
    lines, revenue = con.sql(f"""
        SELECT count(*), sum(quantity * price_paid)
        FROM {items}""").fetchone()
    return n, lines, lines / n, 100 * guests / n, revenue / n

print("              orders       lines  per order  guests  revenue")
for name, orders, items in [("real", "orders", "order_items"),
                            ("copies", "orders_x", "items_x"),
                            ("resampled", "orders_r", "items_r")]:
    n, lines, per, guests, rev = profile(orders, items)
    print(f"{name:10} {n:>10,} {lines:>11,} {per:10.3f} {guests:6.2f}% {rev:8.2f}")
low, high, never = con.sql("""
    SELECT min(times), max(times), 25500 - count(*)
    FROM (SELECT pick, count(*) AS times
          FROM picks GROUP BY pick)""").fetchone()
print(f"each real order picked {low} to {high} times; never: {never}")
```

``` text
              orders       lines  per order  guests  revenue
real           25,500      55,846      2.190   6.17%    69.96
copies      4,590,000  10,052,280      2.190   6.17%    69.96
resampled   4,590,000  10,050,674      2.190   6.17%    69.94
each real order picked 127 to 241 times; never: 0
```

The copies take each real order exactly 180 times; the picks took each between 127 and 241 times, 180 on average, and missed none. So the resampled lines, 10,050,674, and the revenue an order, 69.94, differ from the copies' 10,052,280 and 69.96, by little; the lines an order and the guests' percent agree with the real ones to the printed digits.

### Each column drawn apart

The hook's colleague did something else: they drew each column **by itself**, from the real column's values. A column drawn apart keeps its values and, over many rows, about its average; it does not keep what goes with what. On the toy's lines, with `real` the toy's `order_items` as a DataFrame, in its printed order (`product_id` is not drawn here):

``` python
rng = np.random.default_rng(10)
order_id = rng.integers(1, 5, size=6)
quantity = rng.choice(real['quantity'].to_numpy(), size=6)
price_paid = rng.choice(real['price_paid'].to_numpy(), size=6)
```

`rng.choice(values, size=6)` picks six of the column's values at random, with replacement. The six lines:

| order_id | quantity | price_paid |
|---------:|---------:|-----------:|
|        4 |        2 |      30.00 |
|        4 |       10 |       1.25 |
|        2 |        5 |      30.00 |
|        1 |        2 |      30.00 |
|        4 |       10 |       1.25 |
|        4 |       10 |      30.00 |

Every value is a real one. But order 3 has no line, order 4 has 4 lines where a real order has 2 at most, and the revenue is

$$
60.00 + 12.50 + 150.00 + 60.00 + 12.50 + 300.00 = 595.00
$$

against the real 98.75. The last line is ten units at a backpack's price, 300.00: in the real toy, ten were pencils at 1.25, and a backpack came one at a time. The quantity was drawn apart from the price it went with.

On the shop, ten million lines drawn so (Step 4 of the lab):

``` python
M = 10_052_280                                      # as many lines as the copies
real = con.sql("SELECT product_id, quantity, price_paid FROM order_items").df()
rng = np.random.default_rng(15)
apart = pd.DataFrame({                              # each column drawn alone
    "order_id": rng.integers(1, N + 1, size=M),
    "product_id": rng.choice(real["product_id"].to_numpy(), size=M),
    "quantity": rng.choice(real["quantity"].to_numpy(), size=M),
    "price_paid": rng.choice(real["price_paid"].to_numpy(), size=M)})
con.sql("CREATE TABLE items_c AS SELECT * FROM apart")
no_line = con.sql("""
    SELECT count(*) FROM orders_x AS o
    LEFT JOIN items_c AS it ON it.order_id = o.order_id
    WHERE it.order_id IS NULL""").fetchone()[0]
print(f"orders with no line: {no_line:,} of {N:,} ({100 * no_line / N:.1f}%)")
for name, items in [("real", "order_items"), ("columns apart", "items_c")]:
    most = con.sql(f"""
        SELECT max(n) FROM (SELECT order_id, count(*) AS n
                            FROM {items} GROUP BY order_id)""").fetchone()[0]
    q, p, r = con.sql(f"""
        SELECT avg(quantity), avg(price_paid), avg(quantity * price_paid)
        FROM {items}""").fetchone()
    print(f"{name:14} most lines {most:2}  quantity {q:.3f}  "
          f"price {p:5.2f}  revenue a line {r:5.2f}")
```

``` text
orders with no line: 513,184 of 4,590,000 (11.2%)
real           most lines  5  quantity 1.884  price 20.61  revenue a line 31.94
columns apart  most lines 13  quantity 1.884  price 20.61  revenue a line 38.83
```

The hook's 513,184 orders with no line, 11.2 percent; one order with 13 lines, where a real order has 5 at most. The averages of quantity (1.884) and price (20.61) hold; the revenue a line does not, 38.83 against 31.94, because in the shop, as in the toy, the expensive items are bought in small quantities, and drawn apart they are not.

"At least one line an order" is a rule of the shop that no constraint states, and none of Lesson 7's constraints can ask it: a foreign key asks that each line's order exist, never that an order have a line. In generated data it holds only if the generator writes it.

## 4. Loading: a row at a time or one statement

Rows made in Python must get into the database, and there are two ways, with a third between them. **A row at a time**, each step is called once for each row: a Python loop of single draws, or an `INSERT` for each row, each statement parsed, planned and run alone. DuckDB's `executemany` is the same: it runs the `INSERT` once for each row. **One statement**, `INSERT INTO t SELECT * FROM df` or `CREATE TABLE t AS SELECT ...`, is parsed and planned once, and, as in Lesson 9, calls each step once a vector of 2,048 rows. One statement over all the rows is loading **in bulk**; a column drawn at once (NumPy's `size=`) is the same idea for a draw: one call. Between the two, **batches**: `INSERT`s of $b$ rows each, one statement for each $b$ rows.

For $n$ rows:

$$
\underbrace{n}_{\text{statements, a row at a time}}
\qquad
\underbrace{\left\lceil n / b \right\rceil}_{\text{statements, in INSERTs of } b \text{ rows}}
\qquad
\underbrace{\left\lceil n / 2048 \right\rceil}_{\text{calls of a step, one statement}}
$$

For `items_x`, $n = 10{,}052{,}280$ lines:

| a row at a time | in INSERTs of 1,000 rows | in one statement | that statement's vectors |
|---:|---:|---:|---:|
| 10,052,280 | 10,053 | 1 | 4,909 |

worked as $\lceil 10{,}052{,}280 / 1{,}000 \rceil = \lceil 10{,}052.28 \rceil = 10{,}053$ and $\lceil 10{,}052{,}280 / 2{,}048 \rceil = \lceil 4{,}908.34 \rceil = 4{,}909$.

The lab loads the same 5,000 rows each way and times each, best of three, as in Lesson 9 (Step 2 of the lab):

``` python
import timeit

sample = con.sql("SELECT * FROM order_items LIMIT 5000").df()
rows = list(sample.itertuples(index=False, name=None))   # tuples
INSERT = "INSERT INTO t VALUES (?, ?, ?, ?, ?)"           # a ? for each value

def empty_table():
    con.execute("CREATE OR REPLACE TABLE t AS "
                "SELECT * FROM order_items LIMIT 0")      # same columns, no row

def a_row_at_a_time():
    for row in rows:
        con.execute(INSERT, row)                          # a statement a row

def with_executemany():
    con.executemany(INSERT, rows)

def in_bulk():
    con.execute("INSERT INTO t SELECT * FROM sample")     # one statement

times, counts = [], []
for load in [a_row_at_a_time, with_executemany, in_bulk]:
    times.append(min(timeit.repeat(load, setup=empty_table, number=1, repeat=3)))
    counts.append(con.sql("SELECT count(*) FROM t").fetchone()[0])
row_s, many_s, bulk_s = times
print(f"rows in t after each way: {counts}")
print(f"a row at a time, over 100 times slower: {row_s > 100 * bulk_s}")
print(f"executemany, over 100 times slower:     {many_s > 100 * bulk_s}")
minutes = row_s / len(rows) * 10_052_280 / 60
print(f"10,052,280 rows a row at a time, over 10 minutes: {minutes > 10}")
```

``` text
rows in t after each way: [5000, 5000, 5000]
a row at a time, over 100 times slower: True
executemany, over 100 times slower:     True
10,052,280 rows a row at a time, over 10 minutes: True
```

The control first: each way leaves the same 5,000 rows in `t`. On those rows, a statement a row took over 100 times longer than one statement, and `executemany` too. The reason is Lesson 9's: 5,000 statements are parsed and planned 5,000 times, and each step is called for one row at a time, where one statement is parsed once and calls each step a few times, once a vector. Values go in as `?`, never pasted into the text; Lesson 22 says why.

Drawing is the same story (Step 2 of the lab):

``` python
import numpy as np
import pandas as pd

def in_a_loop():
    rng = np.random.default_rng(15)                       # the seed
    return [int(rng.integers(1, 25_501)) for _ in range(200_000)]

def at_once():
    rng = np.random.default_rng(15)                       # the same seed
    return rng.integers(1, 25_501, size=200_000).tolist()

loop_s = min(timeit.repeat(in_a_loop, number=1, repeat=3))
once_s = min(timeit.repeat(at_once, number=1, repeat=3))
print(f"the same 200,000 picks: {in_a_loop() == at_once()}")
print(f"the loop, over 10 times slower: {loop_s > 10 * once_s}")
```

``` text
the same 200,000 picks: True
the loop, over 10 times slower: True
```

The same seed gives the same 200,000 picks one at a time or all at once, and the loop of 200,000 calls took over 10 times longer than the one call.

**One statement is one transaction.** On the toy, load three copies **with no new keys** into a table keyed by `order_id`:

``` sql
CREATE TABLE keyed (order_id INTEGER PRIMARY KEY,
                    customer_id INTEGER, ordered_on DATE)
```

``` sql
INSERT INTO keyed SELECT o.* FROM orders AS o CROSS JOIN range(1, 4) AS c(i)
```

DuckDB refuses it with a Constraint Error: the key repeats. Which key the message names depends on which repeated row the statement reaches first, an order no query promises. The statement leaves 0 rows in `keyed`: refused, it leaves none of its rows. Now the same rows a row at a time, a Python loop of `INSERT INTO keyed VALUES (?, ?, ?)`, in the order of

``` sql
SELECT o.* FROM orders AS o CROSS JOIN range(1, 4) AS c(i)
ORDER BY c.i, o.order_id
```

(copy after copy). Rows 1 to 4 are copy 1 of each order and go in; row 5, copy 2 of order 1, is refused, and the loop stops there with 4 rows left in `keyed`. Each `INSERT` was a transaction of its own, committed when it ended (Lesson 8), so the table is partly loaded and still answers queries, the half-finished load of Lesson 1.

## 5. Ready for the benchmark

### Rows in the order a filter needs

A file's rows are in the order they were written, and a query without `ORDER BY` promises no order. In Lesson 10, a Parquet file keeps each row group's smallest and largest value of each column, and a filter skips a row group whose range cannot hold what it asks for. So the order the rows are written in decides how many groups a filter on a date must read.

The shop's order ids grow with `ordered_on` (the lab's Setup checks it). Copies keyed by $(j - 1)\,k + i$ keep each order's copies together, so they keep that date order. Copies keyed by $(i - 1)\,n + j$ come copy after copy: each copy is a whole shop, a long stretch spanning every date. Resampled orders come pick after pick, the same. Written in that order, a row group holding such a stretch spans every date, and a filter on a date cannot skip it.

On the toy's 12 copies, cut into groups of 4 rows in `order_id`'s order (a toy row group):

| group | ids     | each order's copies together: first and last month |
|------:|---------|----------------------------------------------------|
|     1 | 1 to 4  | 2025-08 to 2025-08                                 |
|     2 | 5 to 8  | 2025-08 to 2025-09                                 |
|     3 | 9 to 12 | 2025-09 to 2025-09                                 |

A filter on August 2025 skips group 3 and reads 2 of the 3 groups. Copy after copy, ids 1 to 4 are orders 1, 2, 3, 4, and so are ids 5 to 8 and 9 to 12: each group runs from August to September, and the filter reads 3 of the 3.

*Figure: The toy's 12 copies, top to bottom by their new order_id, in groups of 4 rows. Peach: a copy of an August order; white: of a September order. A red frame marks a group that can hold August, which a filter on August must read; a grey frame, a group it skips.*

Read the figure by its frames: at the left, the August copies sit together at the top, and only the groups that hold them are red; at the right, every group holds a copy of each order, so every group is red. With 180 copies instead of 3 the difference grows: at the left, a month's orders fill a few groups; at the right, every group spans every date.

The shop's files (Step 5 of the lab): `orders_x.parquet` holds `orders_x` in `order_id`'s order, each order's copies together; the cell below writes the same orders copy after copy, $(i - 1)\,n + j$ with $n = 25{,}500$, to `orders_a.parquet`, and counts the row groups that can hold August 2024 in each. A group can hold a day of August unless its dates end before August 1 or start after August 31; so the cell keeps the groups with `stats_min <= '2024-08-31' AND stats_max >= '2024-08-01'`, where `stats_min` and `stats_max` are each group's smallest and largest `ordered_on`:

``` python
con.sql(f"""
    COPY (SELECT (c.i - 1) * 25500 + o.order_id AS order_id,
                 o.customer_id, o.ordered_on
          FROM orders AS o CROSS JOIN range(1, {K} + 1) AS c(i)
          ORDER BY order_id)
    TO '/tmp/shop_x/orders_a.parquet' (FORMAT parquet)""")
for name in ["orders_x", "orders_a"]:
    meta = f"parquet_metadata('/tmp/shop_x/{name}.parquet')"
    total = con.sql(f"""
        SELECT count(*) FROM {meta}
        WHERE path_in_schema = 'ordered_on'""").fetchone()[0]
    august = con.sql(f"""
        SELECT count(*) FROM {meta}
        WHERE path_in_schema = 'ordered_on'
          AND stats_min <= '2024-08-31'
          AND stats_max >= '2024-08-01'""").fetchone()[0]
    print(f"{name}.parquet: {august} of {total} row groups can hold August 2024")
```

``` text
orders_x.parquet: 3 of 38 row groups can hold August 2024
orders_a.parquet: 38 of 38 row groups can hold August 2024
```

The same 4,590,000 orders in 38 row groups: in date order, a filter on August reads 3 of them; copy after copy, all 38. `ORDER BY` a date when writing gives a file the order its filters need. Lesson 16 times the files it is given, their order included: a benchmark on `orders_a.parquet` would measure the order of its rows, not only the query.

### Which generator for which purpose

Choose by what the purpose needs kept: first that, then the generator, the keys to renumber and the order; and say what the generated data do not keep. Section 1's five things come back in the table below: the order has its own column, and the last column says what each generator does not keep.

| purpose | generator | renumbered | order | what it does not keep |
|----|----|----|----|----|
| a test whose queries give known answers | copies | the keys | any | variety: each row $k$ times |
| a benchmark of a shop $k$ times bigger | copies, customers renumbered | keys and customers | `ORDER BY` the date, or $(j-1)k+i$ | new products, new days |
| a varied sample of the shop | whole orders picked, with a seed | new keys | `ORDER BY` the date | exact sums |
| one column's values alone | drawn apart | none needed | any | what goes together, the rules |
| a load test of a rule (a trip's capacity, Exercise 8 of the exercise page) | copies | every key, each child with its parent | any | variety: each trip $k$ times |

The lab's files are the second row. Every number is known in advance (the revenue is 321,113,412.00, 180 times the real one), and the rules hold: the key, each line with its order, each order with a line. Renumbering the customers is a choice too, and Exercise 1 of the lab asks what it changes.

## Three more things

**1. Why 11.2 percent.** In the hook, each of the $M = 10{,}052{,}280$ lines picks its order among $N = 4{,}590{,}000$. One line misses a given order with probability $1 - 1/N$, and all $M$ lines miss it, each drawn alone, with

$$
\left(1 - \frac{1}{N}\right)^{M} \approx e^{-M/N},
$$

where $M / N \approx 2.19$ and $e^{-2.19} \approx 0.112$: 11.2 percent of the orders, as the cell counted. Here $M$ draws among $N$; in section 3 the same holds for $N$ picks among $n$ real rows. The toy's six picks among four orders miss a given order with $(3/4)^6 \approx 0.178$, 17.8 percent; one of them, order 2, was missed. The shop's 4,590,000 picks among 25,500 orders miss a given one with about $e^{-180}$, far too small to expect any, and the last line of Step 3's cell finds none.

**2. Ten million rows in pandas.** Each of `apart`'s four columns holds a value in 8 bytes (`int64`, or `float64` for the prices), so

``` python
apart.memory_usage(index=False).sum()
```

gives 321,672,960 bytes, $10{,}052{,}280 \cdot 4 \cdot 8$, about 320 MB of the machine's memory before DuckDB reads a row. The copies, made in DuckDB by one statement, never pass through pandas.

**3. Rows from nothing.** `range` alone makes rows, and each column can be a formula of the row number:

``` sql
SELECT range AS order_id,
       DATE '2025-08-04' + CAST(range % 3 AS INTEGER) AS ordered_on
FROM range(1, 7)
```

| order_id | ordered_on |
|---------:|------------|
|        1 | 2025-08-05 |
|        2 | 2025-08-06 |
|        3 | 2025-08-04 |
|        4 | 2025-08-05 |
|        5 | 2025-08-06 |
|        6 | 2025-08-04 |

The dates go round three days. Such rows are as regular as their formula: they keep none of a real shop's variety, and nothing goes together but what the formula puts there.

No student code uses these three; each is here for the curious.

## Common errors

1.  **"Copies need no new keys."** On the toy, three copies with `order_id` kept are 12 rows with only 4 different `order_id`. Joined to their lines, copied the same way, each of the 18 lines finds 3 orders: 54 rows, and a revenue of 888.75, nine times the real 98.75 ($k^2 = 9$). Renumber every key, and each foreign key with the same formula.
2.  **"`range(1, k)` makes k copies."** The stop is left out: `range(1, 3)` gives 1 and 2, and the toy's orders become 8 rows, two copies. For $k$ copies, `range(1, k + 1)`.
3.  **"A seed fixes every draw."** It fixes the sequence: the same `rng` drawing again gives 3, 2, 3, 1, 4, 1, not the first picks again. To draw the same values, make `rng` from the seed right before the draw, as each of the two functions in Step 2's cell of draws does.
4.  **"`executemany` is one statement."** It runs the `INSERT` once for each row: in Step 2 of the lab it too took over 100 times longer than one statement.

## A frequent question

**"Why not a loop, if it runs only once?"** It does not run once. A Colab session's files end with the session, so Lesson 16 makes the data again, and so does every student who reruns the lab. A generator of a few statements and a seed gives the same rows each time. A loop of ten million single `INSERT`s, at the rate the lab measured, would take over 10 minutes at each run (Step 2 of the lab, the third verdict), and a loop of single draws over 10 times longer than one call, for the same picks (the second cell's two lines). DuckDB's own Data Import guide advises against a loop of single inserts. Use a loop to read or trace a few rows, never to make ten million.

## Exercises

- In the lab, after its five steps, you have two tasks: *renumber the customers?* (Exercise 1 of the lab), where the copies' customers are kept or renumbered and each answers another question, and *a colleague's three copies* (Exercise 2 of the lab), where three copies with no new keys meet their join.
- In the exercises with solutions, on a small shop, some in boxes that run SQL in the page:
  - *Copies, by hand and in SQL* (Exercises 1 and 2): four copies by hand, and the copies' lines in SQL.
  - *Loading, and checking a generated table* (Exercises 3 and 4): twelve million rows a row at a time, and a colleague's tables checked.
  - *Picks, and what goes wrong* (Exercises 5 and 6): six picks, and copies that are refused or wrong.
  - *Judging and choosing* (Exercises 7 and 8): true or false, and a ferry at three times the size.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Synthetic data, scale factor, seed** | rows we do not have, at the size a benchmark needs | $k$ times the real rows; the generator keeps only what it puts in: rows, values, what goes together, rules, order; `np.random.default_rng(seed)`: the same seed, NumPy version and calls, the same draws |
| **Copies with new keys** | $k$ copies of a table and its children | `CROSS JOIN range(1, k + 1) AS c(i)`; new key `(j-1)*k+i` (each row's copies together) or `(i-1)*n+j` (copy after copy); a child's foreign key the same formula and copy; `NULL` stays `NULL`; $k$ times the rows and sums, the same averages |
| **Resampling** | varied rows, each a real one whole | `rng.integers(1, n + 1, size=N)`; `JOIN ... ON o.order_id = p.pick`; sums near $N/n$ times the real, differing with the seed |
| **Columns drawn apart** | one column's values alone | `rng.choice(values, size=M)` per column; can leave orders with no line, changes a revenue; a rule no constraint states holds only if the generator writes it |
| **A row at a time, in bulk** | loading rows made in Python | $n$ statements; $\lceil n/b\rceil$ in `INSERT`s of $b$; one statement, `INSERT INTO t SELECT * FROM df`, $\lceil n/2048\rceil$ vectors; refused, it leaves none of its rows |
| **Checking generated data** | after any generator or load | the rows, the key test, no partner both ways, sums against $k$ times the real, the share of `NULL`s; a check passed finds only what it looks for |
| **Row order** | writing a file that filters read | a file keeps the order it was written in; `ORDER BY` the date when writing, or `(j-1)*k+i` on keys in date order; copy after copy, every row group spans every date |

## Key points

- k copies are one statement, `CROSS JOIN range(1, k + 1) AS c(i)`, each copy with a new key from the old one, such as `(j - 1) * k + i`; a child's foreign key takes the same formula, or its rows join another parent.
- Copy i of key j is `(j - 1) * k + i`; k copies have k times the rows and each sum, and the same averages, in the columns not renumbered; one statement over n rows calls a step n / 2,048 times, rounded up; in `INSERT`s of b rows, n / b statements, rounded up; a row at a time, n times.
- Check generated data by queries: the key test, rows with no partner both ways, sums against k times the real; copies with no new keys join each line to k orders, k times k times the revenue.
- Choose the generator by what the purpose needs kept: copies for answers known exactly, renumbered what must grow with the business, whole rows picked to vary them, and the rows in the order the questions filter by.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **Loading rows:** DuckDB 1.3's INSERT Statements, and its performance guide's Data Import, on loading many rows by one statement.
- **The cross join:** DuckDB 1.3's FROM and JOIN Clauses, `CROSS JOIN` among the others.
- **Seeds:** NumPy 2.4's Random Generator, `default_rng`, `integers` and `choice`.
