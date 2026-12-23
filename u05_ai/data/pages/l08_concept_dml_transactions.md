# Lesson 8: Changing Data in PostgreSQL: INSERT, UPDATE, DELETE and Transactions

## Learning objectives

By the end of this lesson you will be able to:

- **Write** the changes a task needs: (a) an `INSERT` of rows given by value, naming the columns, or of the rows a query returns; (b) an `UPDATE ... SET ... WHERE` or a `DELETE ... WHERE` whose `WHERE` picks the rows you mean, checked first by a `SELECT` with the same `WHERE`. *(Apply)*
- **Predict** PostgreSQL's answer to each statement of a group, and what the group leaves in the tables: (a) each statement on its own, or inside `BEGIN` ... `COMMIT` or `ROLLBACK`; (b) when PostgreSQL refuses one of them, with and without a transaction. *(Analyze)*
- **Trace** two sessions at once, statement by statement: (a) what each one reads of the other's changes, before and after its `COMMIT`; (b) why two enrollments that each count the seats first can both take the last one, and what a lock on the section's row (`FOR UPDATE`) changes. *(Analyze)*
- **Judge** how a program's changes keep a rule of the organization: (a) which changes must be one transaction; (b) which rule then also needs a lock, and which one a constraint holds even when two sessions write at once. *(Evaluate)*

> **Where this sits:** Lesson 7 wrote the university's tables with their rules, on a database server. This lesson changes their rows: one statement at a time, in transactions, and from two sessions at once.

> **Practice:** Lab --- Changing data in PostgreSQL · · Exercises with solutions

> **In class and afterwards.** The class goes through Why this matters, parts 1 to 3, and the lab's Setup and Steps 1, 3 and 5. The lab's Steps 2 and 4, its three exercises and **To read later** are for later; the common errors and the exercises are for studying on your own.

Lesson 7 left one rule of the university to the programs that write, because no constraint states it: a section's last seat. This lesson writes those changes, and shows what a transaction does for that rule, and what it leaves to a lock.

## Why this matters

**One seat, two students.** Lesson 7 left the last seat to the program that enrolls, in a transaction: no constraint counts rows. Section 74 of COMP3201, in the term 2026-08, has 12 enrollments and 13 seats, so one seat is left. Ana Torres and Luis Cabrera ask for it at the same moment, each through a program that opens a transaction, counts the section's enrollments and, finding fewer than 13, inserts an enrollment. In the lab, `send(session, sql)` sends one statement in one session and prints PostgreSQL's answer. Step 5 of the lab runs the two programs, statement by statement:

``` python
send(ana, "BEGIN")
send(luis, "BEGIN")
send(ana, "SELECT COUNT(*) FROM enrollments WHERE section_id = 74")
send(luis, "SELECT COUNT(*) FROM enrollments WHERE section_id = 74")
send(ana, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
          "VALUES (1045, 74, '2026-07-31')")
send(luis, "INSERT INTO enrollments (student_id, section_id, enrolled_on) "
           "VALUES (1075, 74, '2026-07-31')")
send(ana, "COMMIT")
send(luis, "COMMIT")
send(ana, "SELECT COUNT(*) FROM enrollments WHERE section_id = 74")
```

``` text
BEGIN
BEGIN
12
12
INSERT 0 1
INSERT 0 1
COMMIT
COMMIT
14
```

Both programs counted 12, both inserted, both committed, and PostgreSQL refused nothing. Section 74 now has 14 enrollments for 13 seats. Each program was right on its own; the two at once gave the last seat twice.

The lesson has three parts. Part 1 writes changes: `INSERT`, `UPDATE`, `DELETE`. Part 2 groups them in transactions. Part 3 runs two sessions at once, explains the race you just saw, and stops it.

## 1. Changing rows

### Adding rows: INSERT

**The small college.** This page changes the rows of four small tables. Each change on this page starts from these rows, as printed here, not from what the change before it left.

``` sql
CREATE TABLE professors (
    emp_id INTEGER PRIMARY KEY,
    name VARCHAR(30) NOT NULL
);
CREATE TABLE students (
    student_id INTEGER PRIMARY KEY,
    name VARCHAR(30) NOT NULL
);
CREATE TABLE sections (
    section_id INTEGER PRIMARY KEY,
    term VARCHAR(7) NOT NULL,
    emp_id INTEGER,
    capacity INTEGER NOT NULL CHECK (capacity > 0),
    FOREIGN KEY (emp_id) REFERENCES professors (emp_id)
);
CREATE TABLE enrollments (
    student_id INTEGER,
    section_id INTEGER,
    PRIMARY KEY (student_id, section_id),
    FOREIGN KEY (student_id) REFERENCES students (student_id),
    FOREIGN KEY (section_id) REFERENCES sections (section_id)
);
```

| emp_id | name       |
|--------|------------|
| 11     | Rita Soto  |
| 12     | Juan Pagan |
| 13     | Elsa Rios  |

`professors`

| student_id | name  |
|------------|-------|
| 501        | Alma  |
| 502        | Beto  |
| 503        | Carla |
| 504        | Dalia |
| 505        | Eric  |

`students`

| section_id | term    | emp_id | capacity |
|------------|---------|--------|----------|
| 1          | 2026-08 | 11     | 40       |
| 2          | 2026-08 | 12     | 3        |
| 3          | 2026-08 | `NULL` | 25       |
| 4          | 2026-08 | 11     | 35       |

`sections`

| student_id | section_id |
|------------|------------|
| 501        | 1          |
| 502        | 2          |
| 503        | 2          |
| 501        | 4          |

`enrollments`

Section 2 has 3 seats and 2 enrollments, Beto's and Carla's: one seat is left. Section 3 has no professor.

`INSERT` adds rows. It names the table, then the columns in parentheses, then the rows, each one a list of values **in the order of the columns named**. A column not named gets its `DEFAULT`, or `NULL` if it has none. Each new row is checked against the table's constraints, and if PostgreSQL refuses one row, the statement adds **none** of its rows. Instead of rows given by value, an `INSERT` can add the rows a query returns:

``` sql
INSERT INTO t (c, ...) VALUES (...), ...
INSERT INTO t (c, ...) SELECT ...
```

Three `INSERT`s, each tried on the printed rows:

1.  A new student:

    ``` sql
    INSERT INTO students (student_id, name) VALUES (506, 'Fela');
    ```

    PostgreSQL answers `INSERT 0 1`: one row added. The statement names both columns, so each value goes where it is meant, whatever the order of the table's definition.

2.  Dalia, student 504, in two sections at once:

    ``` sql
    INSERT INTO enrollments (student_id, section_id) VALUES (504, 1), (504, 9);
    ```

    PostgreSQL refuses it, by `enrollments_section_id_fkey`: no row of `sections` has the id 9. The row for section 1 broke no rule, yet it is not added either: after the statement, Dalia has 0 enrollments.

3.  The sections with fewer than 30 seats, copied into the term 2027-01, each with its id plus 100:

    ``` sql
    INSERT INTO sections (section_id, term, emp_id, capacity)
    SELECT section_id + 100, '2027-01', emp_id, capacity
    FROM sections
    WHERE capacity < 30;
    ```

    The query returns sections 2 (3 seats) and 3 (25 seats); the other two, with ids 1 and 4, have 40 and 35. Each row it returns is added, its four values going into the four columns named, in order. PostgreSQL answers `INSERT 0 2`, and `sections` has two new rows:

    | section_id | term    | emp_id | capacity |
    |------------|---------|--------|----------|
    | 102        | 2027-01 | 12     | 3        |
    | 103        | 2027-01 | `NULL` | 25       |

### Changing and deleting rows: UPDATE, DELETE

`UPDATE` changes values in rows already there. Its `WHERE` picks the rows: those for which the condition is **true**. For each of them, `SET` computes the new value from that row's own values, as the statement reads them: `capacity + 5` is each section's own capacity plus 5. `DELETE` removes the rows its `WHERE` picks, and keeps the table and its definition, even when no row is left. In both, a row for which a `NULL` makes the condition unknown is not touched, and with no `WHERE`, every row is.

``` sql
UPDATE t SET c = expression, ... WHERE condition
DELETE FROM t WHERE condition
```

The changed rows are checked against the table's constraints, and a deletion follows each foreign key's `ON DELETE` (Lesson 7). A refused statement changes none of its rows.

**Five more seats in each section not taught by Juan Pagan,** professor 12:

``` sql
UPDATE sections SET capacity = capacity + 5 WHERE emp_id <> 12;
```

PostgreSQL answers `UPDATE 2`. Row by row:

| section_id | emp_id | `emp_id <> 12` | capacity after |
|------------|--------|----------------|----------------|
| 1          | 11     | true           | 40 + 5 = 45    |
| 2          | 12     | false          | 3              |
| 3          | `NULL` | unknown        | 25             |
| 4          | 11     | true           | 35 + 5 = 40    |

The capacities of sections 1 to 4 are now 45, 3, 25 and 40. Section 3 has no professor, so `emp_id <> 12` is unknown there, not true, and the `UPDATE` leaves it alone. The same `UPDATE` with no `WHERE` answers `UPDATE 4`: every section gets five more seats.

**Two deletions,** each tried on the printed rows:

``` sql
DELETE FROM enrollments WHERE section_id = 2 AND student_id = 503;
DELETE FROM sections WHERE section_id = 2;
```

The first answers `DELETE 1`: Carla leaves section 2. The second is refused, by `enrollments_section_id_fkey`: Beto's and Carla's enrollments point to section 2, and that foreign key has no `ON DELETE`, so Lesson 7's default refuses the deletion while a row points to it.

### What a change touched

PostgreSQL answers each accepted change with a **command tag**: the statement's name and the number of rows **of its own table** it touched. `UPDATE 2` above means two sections changed; `DELETE 1`, one enrollment. An `INSERT`'s tag has two numbers: in `INSERT 0 1` the 0 is a leftover, and the second number counts the rows added, as in `INSERT 0 2` for the two copied sections. Rows of another table that a foreign key's `ON DELETE CASCADE` or `ON DELETE SET NULL` deletes or changes are not counted; Exercise 3 of the exercise page and Exercise 1 of the lab show such rows.

Written at the end of an `INSERT`, an `UPDATE` or a `DELETE`, `RETURNING` and a list of columns lists the rows the tag counts:

``` sql
INSERT ... RETURNING c, ...
UPDATE ... RETURNING c, ...
DELETE ... RETURNING c, ...
```

**Zero rows is an answer, not a refusal.** Give section 3, the one with no professor, to Elsa Rios, professor 13:

``` sql
UPDATE sections SET emp_id = 13 WHERE emp_id = NULL;
```

PostgreSQL answers `UPDATE 0`. Nothing is refused and nothing changes: `emp_id = NULL` is unknown in every row, section 3's included, so the `WHERE` picks no row. The test for a missing value is `IS NULL`:

``` sql
UPDATE sections SET emp_id = 13 WHERE emp_id IS NULL RETURNING section_id, emp_id;
```

This one answers `UPDATE 1`, and `RETURNING` lists the row it changed:

| section_id | emp_id |
|------------|--------|
| 3          | 13     |

**The habit: select first.** Before a change, run a `SELECT` on its table with the same `WHERE`. It lists the rows the change would touch at that moment, if it is not refused. Before the `UPDATE` of five more seats:

``` sql
SELECT section_id FROM sections WHERE emp_id <> 12;
```

It lists the section ids 1 and 4. If you meant section 3 too, the `WHERE` is wrong, and you see it before anything has changed.

## 2. Transactions

### BEGIN, COMMIT, ROLLBACK

A **session** is one client's connection to the server. By default, each statement a session sends is a transaction of its own, committed when it ends: **autocommit**. Every change in part 1 of this page ran that way. `BEGIN` opens a transaction that holds the session's next statements until one of two ends:

- `COMMIT` makes their changes permanent and visible to other sessions, if none of them was refused;
- `ROLLBACK` undoes them all.

Inside the transaction, the session reads its own changes. This is Lesson 1's transaction, a group of changes the database treats as one, now written in SQL:

``` sql
BEGIN;
-- the statements that go together
COMMIT;    -- or ROLLBACK;
```

A session A deletes section 2's enrollments in a transaction, and another session, B, counts them before A ends it. The timeline below names each statement by the comment after it:

``` sql
DELETE FROM enrollments WHERE section_id = 2;           -- delete
SELECT COUNT(*) FROM enrollments WHERE section_id = 2;  -- count
```

From the printed rows:

| Moment | Session A                   | Session B         |
|--------|-----------------------------|-------------------|
| 1      | `BEGIN` gives `BEGIN`       |                   |
| 2      | the delete gives `DELETE 2` |                   |
| 3      | the count gives 0           |                   |
| 4      |                             | the count gives 2 |
| 5      | `ROLLBACK` gives `ROLLBACK` |                   |
| 6      | the count gives 2           |                   |

At moment 3, A reads its own deletion: 0. At moment 4, B still reads 2: A has not committed. `ROLLBACK` undoes the deletion, and at moment 6 the two enrollments are there for everyone. In the lab, `BEGIN` goes through `send`; the lab's Setup says why.

### A refused statement inside a transaction

When PostgreSQL refuses a statement inside a transaction, that statement changes nothing, and the transaction **fails**: each later statement but `COMMIT` and `ROLLBACK` is refused until the transaction ends, and `COMMIT` then answers `ROLLBACK` and undoes all of it. That is a transaction's **atomicity**, Lesson 1's "all or none". (A savepoint can take a transaction back to a point before the refusal; see To read later.) Without a transaction, a refused statement undoes only itself, and the statements before it stay.

**Beto moves from section 2 to another section,** whose id is mistyped as 5: no row of `sections` has that id. Three statements:

``` sql
DELETE FROM enrollments WHERE student_id = 502 AND section_id = 2;  -- delete
INSERT INTO enrollments (student_id, section_id) VALUES (502, 5);   -- insert
SELECT COUNT(*) FROM enrollments WHERE student_id = 502;            -- count
```

Sent in a transaction, from the printed rows:

| Moment | Session A                                               |
|--------|---------------------------------------------------------|
| 1      | `BEGIN` gives `BEGIN`                                   |
| 2      | the delete gives `DELETE 1`                             |
| 3      | the insert is refused, by `enrollments_section_id_fkey` |
| 4      | the count is refused                                    |
| 5      | `COMMIT` gives `ROLLBACK`                               |

The `SELECT` at moment 4 breaks no rule; it is refused with the message "current transaction is aborted, commands ignored until end of transaction block". The `COMMIT` answers `ROLLBACK`: the deletion at moment 2 is undone with the rest, and Beto is still in section 2.

Sent without `BEGIN`, each statement is its own transaction. The `DELETE` answers `DELETE 1` and is committed at once; the `INSERT` is refused, by the same foreign key, and undoes only itself. The count then gives 0: Beto is in no section at all. Step 4 of the lab does the same on the university.

## 3. Two sessions at once

### Two sessions: what each one reads

The lab opens two sessions, `ana` and `luis`; here they are A and B. **Another session reads none of a transaction's changes until its `COMMIT`.** At PostgreSQL's default **isolation level**, **read committed**, each statement reads what was committed when it began, with its own transaction's changes. So two statements of one transaction can read different values.

From the printed rows, A gives section 2 one more seat while B reads its capacity:

``` sql
UPDATE sections SET capacity = 4 WHERE section_id = 2;  -- update
SELECT capacity FROM sections WHERE section_id = 2;     -- read
```

| Moment | Session A                   | Session B               |
|--------|-----------------------------|-------------------------|
| 1      | `BEGIN` gives `BEGIN`       |                         |
| 2      |                             | `BEGIN` gives `BEGIN`   |
| 3      | the update gives `UPDATE 1` |                         |
| 4      |                             | the read gives 3        |
| 5      | the read gives 4            |                         |
| 6      | `COMMIT` gives `COMMIT`     |                         |
| 7      |                             | the read gives 4        |
| 8      |                             | `COMMIT` gives `COMMIT` |

B's two reads, at moments 4 and 7, are in one transaction and differ: 3, then 4. At moment 4, A's change was not committed, so B read the committed 3; at moment 5, A read its own change. B never read A's unfinished change: that is Lesson 1's isolation. Step 3 of the lab does this with `ana` and `luis`.

### The race for the last seat

Section 2 has one seat left. Dalia enrolls in session A and Eric in session B, each through the program of Why this matters: `BEGIN`, count the section's enrollments, insert, `COMMIT`. The count and the two inserts are

``` sql
SELECT COUNT(*) FROM enrollments WHERE section_id = 2;             -- count
INSERT INTO enrollments (student_id, section_id) VALUES (504, 2);  -- insert 504
INSERT INTO enrollments (student_id, section_id) VALUES (505, 2);  -- insert 505
```

and the two sessions run like this:

| Moment | Session A (Dalia)             | Session B (Eric)              |
|--------|-------------------------------|-------------------------------|
| 1      | `BEGIN` gives `BEGIN`         |                               |
| 2      |                               | `BEGIN` gives `BEGIN`         |
| 3      | the count gives 2             |                               |
| 4      |                               | the count gives 2             |
| 5      | insert 504 gives `INSERT 0 1` |                               |
| 6      |                               | insert 505 gives `INSERT 0 1` |
| 7      | `COMMIT` gives `COMMIT`       |                               |
| 8      |                               | `COMMIT` gives `COMMIT`       |

Section 2 ends with 4 enrollments for 3 seats. **No statement was refused:** no constraint states the limit, and each count was right when it was read. **Isolation held:** neither session read the other's unfinished change. Had B counted after A's `INSERT`, before A's `COMMIT`, it would still have read 2, as B read 3 at moment 4 of the timeline above. Read committed does not run the two transactions one after the other: both counted before either committed. A result that depends on how two sessions' statements happen to interleave is a **race condition**. Step 5 of the lab is this race, on section 74.

*Figure: Two transactions count before either commits: both find a seat free, and both insert.*

In @fig-race, time runs down. Both counts reach PostgreSQL before either `INSERT`, so both answers say 2 of 3, and each program goes on to insert. Nothing in either transaction is wrong on its own; the rule breaks between them.

### A lock on the section's row

`SELECT ... FOR UPDATE` reads rows and **locks** them until its transaction ends. `UPDATE` and `DELETE` lock the rows they change, too. Another session that asks for a locked row with `FOR UPDATE`, `UPDATE` or `DELETE` **waits** until that transaction ends, and then reads the row as committed after the wait, not as it was when its statement began. An `INSERT` whose foreign key points to a row locked `FOR UPDATE` waits too.

``` sql
SELECT ... FROM t WHERE ... FOR UPDATE
```

**The race again, each program locking first** its section's row, then counting and inserting as in the race above:

``` sql
SELECT capacity FROM sections WHERE section_id = 2 FOR UPDATE;  -- lock
```

| Moment | Session A (Dalia)             | Session B (Eric)                |
|--------|-------------------------------|---------------------------------|
| 1      | `BEGIN` gives `BEGIN`         |                                 |
| 2      | the lock gives 3              |                                 |
| 3      |                               | `BEGIN` gives `BEGIN`           |
| 4      |                               | the lock waits                  |
| 5      | the count gives 2             |                                 |
| 6      | insert 504 gives `INSERT 0 1` |                                 |
| 7      | `COMMIT` gives `COMMIT`       | the wait ends: the lock gives 3 |
| 8      |                               | the count gives 3               |
| 9      |                               | `ROLLBACK` gives `ROLLBACK`     |

B's lock waits from moment 4 until A's `COMMIT` at moment 7. B then counts after Dalia's enrollment is committed: 3 of 3 seats, the section is full, and B's program ends with `ROLLBACK`. Section 2 ends with 3 enrollments for 3 seats. Both programs lock the same row, section 2's, so the second one waits for the first. That row is the one both programs are sure to find: PostgreSQL refuses `FOR UPDATE` on a `COUNT(*)`, the enrollment the other program is about to insert does not exist yet, and a section with no enrollments has no row of `enrollments` to lock.

**A program that skips the lock still breaks the rule.** Here A locks and B does not:

| Moment | Session A (Dalia) | Session B (Eric) |
|----|----|----|
| 1 | `BEGIN` gives `BEGIN` |  |
| 2 | the lock gives 3 |  |
| 3 | the count gives 2 |  |
| 4 |  | `BEGIN` gives `BEGIN` |
| 5 |  | the count gives 2 |
| 6 |  | insert 505 waits |
| 7 | insert 504 gives `INSERT 0 1` |  |
| 8 | `COMMIT` gives `COMMIT` | the wait ends: insert 505 gives `INSERT 0 1` |
| 9 |  | `COMMIT` gives `COMMIT` |

Eric's `INSERT` waits at moment 6 because its foreign key reads section 2's row, which A locked. But B counted at moment 5, with no lock, and the wait does not count again: after A's `COMMIT` the `INSERT` is accepted, and section 2 ends with 4 enrollments.

**Who holds the last seat**

At read committed, a transaction alone does not keep the last seat. Every program that enrolls must open a transaction **and** lock the section's row before it counts.

With `FOR UPDATE NOWAIT`, a session that finds the row locked does not wait: PostgreSQL refuses the statement at once, with the message *could not obtain lock on row in relation "sections"*. Step 5 of the lab takes its locks that way.

A rule that a constraint states, such as a key, needs no lock: PostgreSQL holds it even when two sessions write at once. A second session's `INSERT` of a key that another session has inserted and not committed waits for that transaction to end, and is refused once it commits. Exercise 8 of the exercise page traces two `INSERT`s of one key at once.

## To read later

**Three more tools,** named here and not taught.

1.  **The serializable level.** With `BEGIN ISOLATION LEVEL SERIALIZABLE` in both sessions, the race for section 2's last seat, in part 3, gives `BEGIN`, `BEGIN`, 2, 2, `INSERT 0 1`, `INSERT 0 1`, `COMMIT`, and B's `COMMIT` is refused, with the message "could not serialize access due to read/write dependencies among transactions". Section 2 ends with 3 enrollments. The program must then send B's transaction again.

2.  **A savepoint** marks a point inside a transaction; `ROLLBACK TO SAVEPOINT` goes back to it after a refusal, and the transaction goes on:

    ``` sql
    BEGIN;
    INSERT INTO enrollments (student_id, section_id) VALUES (504, 1);
    SAVEPOINT before_nine;
    INSERT INTO enrollments (student_id, section_id) VALUES (504, 9);
    ROLLBACK TO SAVEPOINT before_nine;
    COMMIT;
    ```

    The answers are `BEGIN`, `INSERT 0 1`, `SAVEPOINT`, a refusal, `ROLLBACK`, `COMMIT`, and Dalia ends in 1 section.

3.  **A deadlock:** two sessions each wait for a row the other one locked. PostgreSQL refuses a statement of one of them, with the message "deadlock detected", and the other goes on.

## Common errors

1.  **An `UPDATE` with no `WHERE`.** `UPDATE sections SET capacity = capacity + 5` answers `UPDATE 4`: every section. Write the `WHERE`, and run a `SELECT` with it first.
2.  **"`emp_id <> 12` reaches the section with no professor."** It does not: the `UPDATE` of five more seats answers `UPDATE 2`, and section 3 keeps its 25 seats. If it should reach it, write `WHERE emp_id <> 12 OR emp_id IS NULL`.
3.  **"After a refusal, `COMMIT` keeps what went right."** It answers `ROLLBACK`: Beto's move gave `BEGIN`, `DELETE 1`, a refusal, a refusal, `ROLLBACK`, and nothing of it stayed. Fix the statement and send the whole transaction again.
4.  **"A transaction keeps the last seat."** Section 2 ended with 4 enrollments for 3 seats, two transactions each counting first. Lock the section's row first, in every program that enrolls.

## A frequent question

**Why not store the seats left, and take one?** Suppose `sections` had a column `seats_left`, 1 for section 2 (Lesson 7's `ALTER TABLE ... ADD COLUMN` adds it; filling it from the enrollments needs a query this course has not shown). Each enrollment sends one statement:

``` sql
UPDATE sections SET seats_left = seats_left - 1 WHERE section_id = 2 AND seats_left > 0;
```

| Moment | Session A | Session B |
|----|----|----|
| 1 | `BEGIN` gives `BEGIN` |  |
| 2 |  | `BEGIN` gives `BEGIN` |
| 3 | the `UPDATE` above gives `UPDATE 1` |  |
| 4 |  | the same `UPDATE` waits |
| 5 | `COMMIT` gives `COMMIT` | the wait ends: its `UPDATE` gives `UPDATE 0` |
| 6 |  | `COMMIT` gives `COMMIT` |

`seats_left` ends at 0. A's `UPDATE` locks the row it changes; B's waits, then reads the row as committed, where `seats_left > 0` is false, and changes nothing. Its `UPDATE 0` tells B's program that there was no seat. One conditional `UPDATE` holds the rule.

The price: a stored count is a copy (Lesson 5) of what the enrollments already say, and every enrollment and every drop must change it. The course keeps the count derived, counted from `enrollments` (Lesson 4), and locks the section's row.

## Exercises

- In the lab, after its five steps, you have three tasks: *a professor leaves* (Exercise 1), *the new term's enrollments, all or none* (Exercise 2) and *two clerks raise one capacity* (Exercise 3).
- In the exercises with solutions, Exercises 2 and 3 have a box where your SQL runs in PostgreSQL inside the page; the rest are to do by hand, on a small shop:
  - *Changing rows* (Exercises 1 to 3): what each change does, a price rise, and old cancelled orders.
  - *Transactions* (Exercises 4 and 5): an order and its lines, and one transaction or not.
  - *Two sessions at once* (Exercises 6 and 7): Marta and Pedro, and the last backpack.
  - *In another place* (Exercise 8): a theatre's bookings.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **`INSERT`** | adding rows | `INSERT INTO t (c1, c2) VALUES (...), (...)`, the values in the order of the columns named, or `INSERT INTO t (c1, c2) SELECT ...`; a column not named gets its `DEFAULT` or `NULL`; a refused statement adds none of its rows |
| **`UPDATE`, `DELETE`** | changing or removing rows | `UPDATE t SET c = expression WHERE condition`, each new value from the row's own values; `DELETE FROM t WHERE condition` keeps the table; a row where a `NULL` makes the condition unknown is not touched; no `WHERE`: every row |
| **Command tag, `RETURNING`** | after each change | counts the rows of its own table it touched (`UPDATE 2`; in `INSERT 0 1`, the 1); `RETURNING` lists them; rows an `ON DELETE` changes in another table are not counted; 0 rows is no refusal; a `SELECT` with the same `WHERE` first |
| **Autocommit, `BEGIN`, `COMMIT`, `ROLLBACK`** | changes that go together | by default each statement is committed alone; `COMMIT` keeps the changes and shows them to other sessions, if none was refused; `ROLLBACK` undoes them all; the session reads its own changes |
| **A refusal inside a transaction** | a statement PostgreSQL refuses | the transaction fails: later statements are refused and `COMMIT` answers `ROLLBACK` (atomicity); without a transaction, only the refused statement is undone |
| **Session, read committed** | two clients at once | others read a transaction's changes only after its `COMMIT`; each statement reads what was committed when it began, with its own changes, and a row it waited for as committed after the wait |
| **Race condition** | a limit checked by counting rows | two transactions count before either commits, both find the last seat, both insert; nothing is refused |
| **Lock, `FOR UPDATE`** | the last seat | `SELECT ... FOR UPDATE` locks until the transaction ends, as `UPDATE` and `DELETE` do; another session waits, then reads the row as committed; every program must lock; a constraint's rule needs no lock |

## Key points

- `UPDATE` and `DELETE` change the rows of their table for which the `WHERE` is true, or none if one breaks a rule: a row whose `NULL` makes the condition unknown is left alone, and with no `WHERE` every row is changed. PostgreSQL answers with the number of those rows (`UPDATE 2`); a change that touches none is not refused. Run a `SELECT` with the same `WHERE` first.
- Inside a transaction, a refused statement makes the transaction fail: each later statement but `COMMIT` and `ROLLBACK` is refused, and `COMMIT` answers `ROLLBACK`, so none of its changes stay (a savepoint aside). Without a transaction, the statements before the refused one stay.
- Another session reads a transaction's changes only after its `COMMIT`, and at read committed each `SELECT` without `FOR UPDATE` reads what was committed when it began, with its own transaction's changes. So two transactions can each count the seats before either commits, both find the last one, and both insert: no statement is refused.
- At read committed, a limit checked by counting rows, which no constraint states, needs, besides a transaction, a lock on a row the count belongs to (`SELECT ... FOR UPDATE`), taken by every program that writes: the second waits, then counts again. A rule that a constraint states (a key, a `CHECK`) holds even when two sessions write at once, and so does a count kept in a column by one conditional `UPDATE` (the frequent question).

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **Changing rows:** PostgreSQL 16's Data Manipulation, `INSERT`, `UPDATE`, `DELETE` and `RETURNING` of part 1.
- **Transactions:** PostgreSQL 16's tutorial page Transactions, `BEGIN`, `COMMIT`, `ROLLBACK` and savepoints, on a bank's accounts.
- **Two sessions:** PostgreSQL 16's Transaction Isolation, read committed and serializable, with what each statement reads.
