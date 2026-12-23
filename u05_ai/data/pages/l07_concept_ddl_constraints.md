# Lesson 7: Table Definitions in PostgreSQL: Types, Constraints, ALTER and DROP

## Learning objectives

By the end of this lesson you will be able to:

- **Write** a whole table definition in PostgreSQL: (a) a type for each column, chosen for its values; (b) its constraints: keys, `NOT NULL`, `UNIQUE`, `CHECK`, `DEFAULT`, and what each foreign key does when the row it points to is deleted. *(Apply)*
- **Predict**, and explain from a definition, what PostgreSQL does with: (a) a row or a value: accepted, refused (by which rule) or converted by its type; (b) a deletion: refused, cascaded or set to `NULL`. *(Analyze)*
- **Change** tables that have rows: (a) add or drop a column or a constraint with `ALTER TABLE`, and say why a change that today's rows break is refused; (b) drop a table, and say what `CASCADE` removes. *(Apply)*
- **Judge** what a constraint can state: (a) for a rule of an organization, the constraint that states it, or none, and who then holds it; (b) for the marks of a line, the keys and constraints that hold each. *(Evaluate)*

> **Where this sits:** Lessons 2 to 6 designed the university's tables and their keys, in DuckDB. This lesson writes each table's whole definition, with the rules that keys do not state, on a database server.

> **Practice:** Lab --- Table definitions in PostgreSQL · · Exercises with solutions

> **In class and afterwards.** The class goes through sections 1 to 4, and the lab's Setup, Step 1 and Step 2. The lab's Steps 3 and 4, its three exercises and **To read later** are for later; the common errors and the exercises are for studying on your own.

Lesson 6 said where facts should be written: in normalized tables. This lesson makes those tables refuse some of the rows that break the organization's rules.

## Why this matters

**What the tables accept.** Take Lesson 4's tables, with their primary and foreign keys and nothing else, and try five rows on them:

1.  section 91 of COMP2101, with 0 seats;
2.  student 1020 in section 73, with the grade Z;
3.  professor 125, Ana Rivera, with no department;
4.  the course MATH4101, which requires MATH4101;
5.  one more enrollment in a section whose seats are all taken.

All five are accepted. Each one breaks a rule of the university, and the keys do not state any of those rules. The tables this lesson defines refuse the first four: a `NOT NULL` refuses the third, and a `CHECK` the first, the second and the fourth. The fifth is still accepted: no constraint states it, and section 2 says why.

Keys refuse some wrong rows; a whole definition refuses more; and some rules no definition states. This lesson writes those definitions in PostgreSQL, a database server, and asks of each rule of an organization which part of a definition holds it, if any does.

## 1. A server, and the types of its columns

### PostgreSQL, a server

Until now, each lab's DuckDB lived in the notebook's memory, and ended with the session. **PostgreSQL** is a **database server**: a program that keeps its databases on disk and answers the **clients** that connect to it. A notebook is one client among others. A client connects by an address, which names the system and its driver, a user and a password, the machine, and the database. The lab's Setup connects with this one:

`postgresql+psycopg2://postgres:postgres@localhost/postgres`

- `postgresql+psycopg2`: the system, PostgreSQL, through the driver `psycopg2`;
- `postgres:postgres`: the user and the password;
- `localhost`: the machine, this one;
- `/postgres`: the database.

A change the server has confirmed stays on its disk: in the lab, each `%%sql` statement, and each call of `load`, the lab's helper that copies a file into a table. It stays when that client or the session stops, and other clients see it. This is Lesson 1's durability, which a database in a notebook's memory did not have. On Colab the server runs on the runtime, and goes with it.

*Figure: PostgreSQL is a server: each client connects to it, and the tables live on its disk.*

In @fig-server the lab is two clients of the same server: its `%%sql` cells, on the connection `uni`, and the helpers `show_error` and `load`, on a connection of their own. Another program could connect in the same way. The tables are on the server's disk, not in any of the clients.

### A type is the first rule

Each column has a **data type**, and the type is the first rule for a value stored in it. A value that does not fit its type is refused:

- a date that does not exist, such as `'2006-02-30'` for a `DATE`;
- a text that does not read as a value of the type, such as `'12.5'` for an `INTEGER`;
- a text longer than the `n` of a `VARCHAR(n)`. Spaces past the `n`-th character are cut, and the text is accepted: `VARCHAR(3)` accepts `'Ana'` followed by three spaces, and refuses `'Anab'`.

A number with decimals is treated differently: it is **rounded, with no error**. `NUMERIC(p, s)` keeps `s` decimals, and `INTEGER` keeps none; a half is rounded away from zero. Only then is the size looked at: a `NUMERIC(p, s)` has room for $p - s$ digits before the point, and a value with more is refused.

The six types of this lesson:

| Type | Its values | An example |
|----|----|----|
| `INTEGER` | whole numbers | `credits INTEGER`, in the university |
| `NUMERIC(p, s)` | numbers with `p` digits in all, `s` of them after the point | `NUMERIC(6, 2)`, for a price |
| `VARCHAR(n)` | texts of at most `n` characters | `name VARCHAR(60)`, in the university |
| `TEXT` | texts of any length | a note |
| `DATE` | days of the calendar | `dob DATE`, in the university |
| `BOOLEAN` | `true` and `false` | a flag |

A column of each type also takes `NULL`, unless a rule refuses it: a primary key, or a `NOT NULL` (section 2).

Step 2 of the lab shows the rounding, with `CAST(x AS type)`, which converts a number as storing it in a column of that type does:

``` python
%%sql
SELECT CAST(3.5 AS INTEGER) AS a, CAST(2.5 AS INTEGER) AS b,
       CAST(-2.5 AS INTEGER) AS c, CAST(4.999 AS NUMERIC(5, 2)) AS d,
       CAST(12.345 AS NUMERIC(6, 2)) AS e
```

``` text
+---+---+----+------+-------+
| a | b | c  |  d   |   e   |
+---+---+----+------+-------+
| 4 | 3 | -3 | 5.00 | 12.35 |
+---+---+----+------+-------+
```

Each half goes away from zero: 3.5 to 4, 2.5 to 3, and -2.5 to -3. 4.999 becomes 5.00 and 12.345 becomes 12.35, with no error: the decimals past `s` are rounded, not refused (Step 2 of the lab).

**The small college,** whose tables are printed in section 2 of this page, has a table `sections`. Its column `capacity` is an `INTEGER`, and its column `term` a `VARCHAR(7)`. Values given to it:

| Value given | What happens | Why |
|----|----|----|
| `capacity` given 12.5 | stored as 13 | rounded to a whole number |
| `capacity` given `'12.5'` | refused | the type `INTEGER`: the text does not read as a whole number |
| `term` given `'2026-08A'` | refused | the type `VARCHAR(7)`: eight characters |
| `capacity` given -12.5 | refused | a `CHECK` of the definition in section 2: a capacity above 0 |

The last one fits its type: -12.5 is rounded to -13, a whole number. A rule refuses it: the `CHECK` that asks for a capacity above 0.

The size comes after the rounding. In a `NUMERIC(4, 1)`, with room for $4 - 1 = 3$ digits before the point, 99.96 is stored as 100.0: three digits before the point. 999.96 is rounded to 1000.0, four digits before the point, and is refused, although 999.96 itself has three.

## 2. Rules in the definition

### NOT NULL, UNIQUE, CHECK, DEFAULT

A **constraint** is a rule written in a table's definition. PostgreSQL checks it at each change, and refuses the statement that breaks it. Three of them, and a default, beside the keys:

- `NOT NULL` refuses a missing value.
- `UNIQUE` refuses a value that another row of the table has, among the values that are not `NULL`. Several rows with `NULL` pass.
- `CHECK (condition)` refuses a row for which the condition is false. A row for which a `NULL` makes the condition unknown passes.
- `DEFAULT v` is no rule: it gives the value `v` to a row whose `INSERT` names no value for the column. A row that gives `NULL` keeps `NULL`.

A definition has one column a line, with its type and the rules of that column alone. A key of several columns, each foreign key, and a `CHECK` of several columns go on lines after the columns:

``` sql
CREATE TABLE table_name (
    column_1 TYPE PRIMARY KEY,
    column_2 TYPE NOT NULL UNIQUE,
    column_3 TYPE DEFAULT value,
    column_4 TYPE NOT NULL CHECK (condition on column_4),
    FOREIGN KEY (column_3) REFERENCES other_table (its_key),
    CHECK (condition on several columns)
)
```

**The small college,** invented for this page, has three tables:

``` sql
CREATE TABLE departments (
    dept_id INTEGER PRIMARY KEY,
    name    VARCHAR(20) NOT NULL UNIQUE
);
CREATE TABLE professors (
    emp_id  INTEGER PRIMARY KEY,
    name    VARCHAR(30) NOT NULL,
    dept_id INTEGER NOT NULL,
    FOREIGN KEY (dept_id) REFERENCES departments (dept_id)
);
CREATE TABLE sections (
    section_id INTEGER PRIMARY KEY,
    term       VARCHAR(7) NOT NULL,
    emp_id     INTEGER,
    capacity   INTEGER NOT NULL CHECK (capacity > 0),
    FOREIGN KEY (emp_id) REFERENCES professors (emp_id) ON DELETE SET NULL
);
```

Its rows:

`departments`

| dept_id | name    |
|---------|---------|
| 1       | Physics |
| 2       | Music   |

`professors`

| emp_id | name       | dept_id |
|--------|------------|---------|
| 11     | Rita Soto  | 1       |
| 12     | Juan Pagan | 2       |
| 13     | Elsa Rios  | 1       |

`sections`

| section_id | term    | emp_id | capacity |
|------------|---------|--------|----------|
| 1          | 2026-08 | 11     | 40       |
| 2          | 2026-08 | 12     | 8        |
| 3          | 2026-08 | `NULL` | 25       |
| 4          | 2026-08 | 11     | 35       |

Six rows tried on `sections`, each one alone, on the rows above:

``` sql
INSERT INTO sections VALUES (5, '2026-08', 13, 25);
INSERT INTO sections VALUES (5, '2026-08', 13, 0);
INSERT INTO sections VALUES (5, '2026-08', 13, NULL);
INSERT INTO sections VALUES (5, '2026-08', 14, 25);
INSERT INTO sections VALUES (5, '2026-08', NULL, 25);
INSERT INTO sections VALUES (1, '2026-08', 13, 25);
```

| Row | Result | The rule that refuses it |
|----|----|----|
| `(5, '2026-08', 13, 25)` | accepted |  |
| `(5, '2026-08', 13, 0)` | refused | `sections_capacity_check`: 0 is not above 0 |
| `(5, '2026-08', 13, NULL)` | refused | the `NOT NULL` of `capacity` |
| `(5, '2026-08', 14, 25)` | refused | `sections_emp_id_fkey`: there is no professor 14 |
| `(5, '2026-08', NULL, 25)` | accepted |  |
| `(1, '2026-08', 13, 25)` | refused | `sections_pkey`: section 1 exists |

Two of the four refusals are the keys', as in Lesson 4; the other two are this lesson's constraints. The fifth row is a section with no professor yet: `emp_id` has no `NOT NULL`, and a foreign key with `NULL` points to no row.

**A `CHECK` lets `NULL` pass.** If `capacity` were `INTEGER CHECK (capacity > 0)`, with no `NOT NULL`, a section with capacity `NULL` would be accepted, and one with capacity 0 refused. `NULL > 0` is unknown, not false, and a `CHECK` refuses only what is false. A column that must be filled in needs `NOT NULL` as well.

**A `DEFAULT` fills only what is left out.** Suppose `sections` had one more column, with a default:

``` sql
room VARCHAR(10) DEFAULT 'TBA'
```

An `INSERT` that names its columns and leaves `room` out stores `'TBA'`. An `INSERT` that gives `NULL` for `room` stores `NULL`. Row 5 below was inserted the first way, row 6 the second:

| section_id | room   |
|------------|--------|
| 5          | TBA    |
| 6          | `NULL` |

**The university.** Step 1 of the lab defines two of its tables whole:

``` python
%%sql
CREATE TABLE departments (
    dept_id  INTEGER PRIMARY KEY,
    name     VARCHAR(40) NOT NULL UNIQUE,
    building VARCHAR(40) NOT NULL
);
CREATE TABLE professors (
    emp_id  INTEGER PRIMARY KEY,
    name    VARCHAR(60) NOT NULL,
    dept_id INTEGER NOT NULL,
    FOREIGN KEY (dept_id) REFERENCES departments (dept_id)
)
```

and then tries five rows on them, with `show_error`, which prints what the server says and undoes the statement:

``` python
show_error("INSERT INTO professors VALUES (125, 'Ana Rivera', NULL)")
show_error("INSERT INTO professors VALUES (125, 'Ana Rivera', 70)")
show_error("INSERT INTO departments VALUES (70, 'Biology', 'Life Sciences')")
show_error("INSERT INTO departments VALUES (70, 'Statistics', NULL)")
show_error("INSERT INTO professors VALUES (125, 'Emilio Marrero', 10)")
```

``` text
null value in column "dept_id" of relation "professors" violates not-null constraint
insert or update on table "professors" violates foreign key constraint
"professors_dept_id_fkey"
duplicate key value violates unique constraint "departments_name_key"
null value in column "building" of relation "departments" violates not-null
constraint
accepted
```

Ana Rivera with no department is refused by the `NOT NULL` of `dept_id`, and with department 70, which does not exist, by the foreign key. A second department named Biology is refused by `UNIQUE`, and one with no building by `NOT NULL`. The fifth row breaks no rule. In Step 2 of the lab, `email VARCHAR(60) UNIQUE` accepts the 9 students who have no e-mail: their `NULL`s are not repeats.

### Each rule has a name

Each constraint but `NOT NULL` has a **name**. PostgreSQL makes one from the table and the column, or takes the one given with `CONSTRAINT name`. A refusal's message names the constraint, and `DROP CONSTRAINT` (section 4) takes it by its name. Step 1 of the lab lists the constraints of its two tables from PostgreSQL's catalog:

``` python
%%sql
SELECT conname, contype
FROM pg_constraint
WHERE conrelid = 'departments'::regclass OR conrelid = 'professors'::regclass
ORDER BY conname
```

``` text
+-------------------------+---------+
|         conname         | contype |
+-------------------------+---------+
|   departments_name_key  |    u    |
|     departments_pkey    |    p    |
| professors_dept_id_fkey |    f    |
|     professors_pkey     |    p    |
+-------------------------+---------+
```

The ending says the kind: `_pkey` a primary key (`contype` p), `_key` a `UNIQUE` (u), `_fkey` a foreign key (f) and `_check` a `CHECK` (c, which these two tables do not have). The `NOT NULL`s of these tables are not in the list: in PostgreSQL 16 a `NOT NULL` belongs to its column, and its message names the column, as the first line of Step 1's output above does.

A name can be given. Step 2 of the lab names the rule that a course is not its own prerequisite:

``` sql
CONSTRAINT not_its_own_prereq CHECK (prereq_code <> course_code)
```

and a refusal by it says `not_its_own_prereq`, a name that tells what was broken.

### What Lesson 4 left to this lesson

Lesson 4 turned each line of a diagram into keys, and some of the line's marks were left with nothing to hold them. This lesson's constraints close what was left open.

**Exactly one.** In `DEPARTMENT ||..o{ PROFESSOR`, the two bars beside DEPARTMENT say that each professor has at most one department and at least one. The foreign key `professors.dept_id` held the first: a row has one value in it. The inner bar, at least one, was not held, since a professor with `NULL` was accepted. With `NOT NULL` on `dept_id`, the foreign key gives each professor exactly one department: Step 1's first trial, Ana Rivera with no department, is refused.

**A 1:1's second maximum.** Lesson 4 wrote a 1:1 relationship as a foreign key on one side, or in a table of its own, as its `chairs`. Either way, `UNIQUE` on the foreign key that is not the key holds the maximum that the table's primary key cannot: no two rows point to the same partner. Exercise 2 of the lab applies it to `chairs`.

**Two columns of a row.** A `CHECK` can relate two columns of the same row. `not_its_own_prereq`, above, compares `prereq_code` with `course_code`, and refuses a course that requires itself, which Step 2's first trial tries. A course with no prerequisite passes, since `NULL <> course_code` is unknown.

**A table that points to itself.** In this lesson `courses.prereq_code` is a foreign key to `courses`. PostgreSQL checks a foreign key at the end of each statement, so the rows of one `INSERT` may point to each other:

``` sql
INSERT INTO courses VALUES ('DATA2101', 'Data Wrangling', 3, 'DATA1101'),
                           ('DATA1101', 'Data Basics', 3, NULL)
```

The statement is accepted, although its first row points to its second. Its first row alone is refused: DATA1101 does not exist yet. DuckDB refused the whole statement (Lesson 4).

### What no constraint can state

A constraint of this lesson looks at one of three things:

- one row: `NOT NULL`, `CHECK`;
- the values of a column, or of a set of columns, across its table, each one at most once: a primary key, `UNIQUE`;
- the row that a foreign key points to.

So none of them states a rule that counts rows past one, that asks for rows of another table to point to a row, or that compares rows of a table other than by equal values. A `CHECK` cannot hold a query. Three rules of this kind:

- **The last seat.** A section's enrollments, counted, must not pass its capacity: rows of two tables, counted. A `CHECK` cannot hold that count (Exercise 1 of the lab). This is the fifth row of *Why this matters*.
- **At least one.** An order must have at least one line: rows of another table that point to it.
- **No overlap.** A professor's sections must not meet at overlapping hours: two rows that are not equal, compared.

**Who holds such a rule**

A rule that no constraint states is held by the program that writes the rows (for the last seat, counting and inserting in one transaction that first locks the section's row, in Lesson 8), or by nobody. An accepted row says only that it broke none of the rules the definition states.

## 3. Deleting a row that others point to

A foreign key also decides what deleting the row it points to does. There are three choices, written after its `REFERENCES`:

- by default, the deletion is **refused** while a row that remains points to the row;
- `ON DELETE CASCADE` **deletes** the rows that point to it, too;
- `ON DELETE SET NULL` gives the rows that point to it **`NULL`** in the foreign key. A `NOT NULL` column refuses that `NULL`, and then refuses the deletion.

A refused statement changes no row, the rows its actions would have changed included.

``` sql
FOREIGN KEY (column) REFERENCES other_table (its_key)
FOREIGN KEY (column) REFERENCES other_table (its_key) ON DELETE CASCADE
FOREIGN KEY (column) REFERENCES other_table (its_key) ON DELETE SET NULL
```

Each deletion below starts from the small college's rows, as printed in section 2 of this page:

- **Deleting professor 11,** Rita Soto, is accepted. `sections.emp_id` has `ON DELETE SET NULL`, so her two sections, 1 and 4, keep their rows with no professor. The sections with no professor go from 1 (section 3) to 3:

  | section_id | term    | emp_id | capacity |
  |------------|---------|--------|----------|
  | 1          | 2026-08 | `NULL` | 40       |
  | 2          | 2026-08 | 12     | 8        |
  | 3          | 2026-08 | `NULL` | 25       |
  | 4          | 2026-08 | `NULL` | 35       |

- **Deleting department 2,** Music, is refused by `professors_dept_id_fkey`: Juan Pagan, professor 12, remains and points to it, and `professors.dept_id` has no `ON DELETE`. Nothing changes.

- **With `ON DELETE CASCADE` on `professors.dept_id`,** the same deletion is accepted, and the actions go on: Juan Pagan is deleted with his department, and his section 2 gets `NULL` by `sections`' `SET NULL`. Then 2 professors remain, and 2 sections have no professor.

Which choice is right is a question of meaning, not of SQL. `SET NULL` keeps a section, which can wait for a new professor. A department with professors is not deleted by accident, so the default refuses it. A row that means nothing without the row it points to goes with it, by `CASCADE`. Step 3 of the lab makes these choices for the university.

## 4. Changing a table that has rows

`ALTER TABLE` changes the definition of a table that may have rows. For a table `t` and a column `c`:

``` sql
ALTER TABLE t ADD COLUMN c TYPE constraints;
ALTER TABLE t DROP COLUMN c;
ALTER TABLE t ADD CHECK (condition);
ALTER TABLE t ADD FOREIGN KEY (c) REFERENCES other_table (its_key);
ALTER TABLE t ALTER COLUMN c SET NOT NULL;
ALTER TABLE t DROP CONSTRAINT constraint_name;
```

- `ADD COLUMN` gives each row the column's `DEFAULT`, or `NULL` if it has none.
- `DROP COLUMN` drops the column and its table's constraints that use it. It is refused while another table's foreign key points to the column.
- A new rule is checked against the rows already there, and refused if one of them breaks it. Then the rows or the rule must change.

Five changes on the small college's `sections`, (1) to (5), each one alone, on its rows as printed in section 2 of this page:

``` sql
ALTER TABLE sections ADD CHECK (capacity >= 10);
ALTER TABLE sections ALTER COLUMN emp_id SET NOT NULL;
ALTER TABLE sections ADD COLUMN room VARCHAR(10) NOT NULL;
ALTER TABLE sections ADD COLUMN room VARCHAR(10) NOT NULL DEFAULT 'TBA';
ALTER TABLE sections DROP CONSTRAINT sections_capacity_check;
```

| Change | Result | Why |
|----|----|----|
| \(1\) `ADD CHECK` | refused | the new `sections_capacity_check1`: one row breaks it, section 2, with 8 seats |
| \(2\) `SET NOT NULL` | refused | `emp_id` has a `NULL`: one row, section 3, with no professor |
| \(3\) `ADD COLUMN`, no default | refused | each row would get `NULL` in `room` |
| \(4\) `ADD COLUMN` with its `DEFAULT` | accepted | each row gets `'TBA'` |
| \(5\) `DROP CONSTRAINT` | accepted | the rule is dropped; the rows stay |

Behind each of the first two refusals is one row: section 2's 8 seats, and section 3's missing professor. The new `CHECK` is named `sections_capacity_check1`: `sections_capacity_check` was taken, and PostgreSQL adds a number. The third change, on a `sections` with no rows, is accepted: there is no row to give `NULL`.

An accepted change says only that today's rows pass the new rule; from then on each change is checked against it. A refused one says that a row breaks it: change the row, or change the rule, as the fourth change does with its `DEFAULT`.

Dropping a column of `professors`: `emp_id` is refused, since the foreign key of `sections` points to it; `name` is accepted, and the column goes with its values.

### Dropping a table

`DROP TABLE t` removes the table, its rows and its definition. It is refused while a foreign key of a table that the statement does not drop points to `t`. `DROP TABLE t CASCADE` also drops those foreign keys, not the tables that hold them: those stay, with their rows. `DROP TABLE IF EXISTS t` gives no error when there is no table `t`.

Each one alone, on the small college's rows:

- `DROP TABLE departments` is refused: another object, the foreign key `professors_dept_id_fkey`, depends on it.
- `DROP TABLE departments CASCADE` drops `departments` and that foreign key. `professors` keeps its 3 rows and `sections` its 4; of its constraints, `professors` keeps `professors_pkey`. Nothing checks `dept_id` against a department now: a professor of department 9, which never existed, is accepted.
- `DROP TABLE departments, professors` is refused: `sections` points to `professors`, and the statement does not drop `sections`. All three in one statement are accepted. The lab's Setup drops its tables in this way, all in one statement, with `IF EXISTS`, so that it runs again on a server that still has them.

## To read later

**Four more tools,** named here and not taught.

1.  `GENERATED ALWAYS AS IDENTITY` numbers the rows as they are inserted, for a surrogate key.
2.  `ON UPDATE CASCADE` carries a changed key, such as a renamed course code, to the rows that point to it.
3.  A **trigger** is a function the server runs at each change. One can count rows and refuse a 17th enrollment in a section of 16 seats: it is code, not a declared rule, and two enrollments at the same moment are Lesson 8's question.
4.  **DuckDB** 1.3.2 does not check a `VARCHAR(n)`'s length: it stores `'COMP31010'`, nine characters, in a `VARCHAR(8)`.

## Common errors

1.  **"`CHECK (capacity > 0)` keeps the capacity filled in."** It lets `NULL` pass: with no `NOT NULL`, a capacity `NULL` is accepted and a capacity 0 is refused. Add `NOT NULL`.
2.  **"`UNIQUE` allows one missing e-mail."** It allows several: the university's `students` has 9 students with `NULL` in `email`, all accepted.
3.  **"`DROP TABLE ... CASCADE` drops the tables that point to it."** It drops their foreign keys, and keeps the tables and their rows: on the small college, `professors` keeps its 3 rows and `sections` its 4.
4.  **"`NUMERIC(5, 2)` refuses a third decimal."** It rounds it, with no error: 3.456 is stored as 3.46.

## A frequent question

**Why not let the program check?** A server has many clients: a program, a script, a person typing in a console. The definition's rules hold for the changes of each client; a program's checks hold for its own changes. Programs check too, to give clear messages before they write; the definition is the last line.

## Exercises

- In the lab, after its four steps, you have three tasks: *the last seat* (Exercise 1), *who chairs a department* (Exercise 2) and *dropping a table* (Exercise 3).
- In the exercises with solutions, Exercises 2, 3 and 5 have a box where your SQL runs in PostgreSQL inside the page; the rest are to do by hand:
  - *Types and rules* (Exercises 1 and 2): what each column does with a value, and the shop's products.
  - *Deleting what others point to* (Exercises 3 and 4): order lines and their orders, and what one deletion does.
  - *What a constraint can state* (Exercises 5 and 6): one card for each customer, and which rules a constraint can state.
  - *Changing tables that have rows* (Exercise 7): changing the shop.
  - *In another place* (Exercise 8): a library's loans.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Database server, client** | tables that outlive a session, for several programs | a client connects by an address: system and driver, user and password, machine, database; a confirmed change stays, and other clients see it |
| **Data type** | every column | its first rule: refuses a date that does not exist, a text that does not read as the type, a text longer than `n`; rounds a decimal, half away from zero, then refuses one with more than $p - s$ digits before the point |
| **`NOT NULL`, `UNIQUE`** | a value that must be there; a value no two rows share | `NOT NULL` refuses a missing value; `UNIQUE` a repeat among the values that are not `NULL` |
| **`CHECK`** | a condition on one row | `CHECK (condition)` refuses a row where it is false, not one where a `NULL` makes it unknown |
| **`DEFAULT`** | a value for a column an `INSERT` leaves out | `DEFAULT v` is no rule; a given `NULL` stays `NULL` |
| **Constraint names** | a message, `DROP CONSTRAINT` | `_pkey`, `_key`, `_fkey`, `_check`, or `CONSTRAINT name`; a `NOT NULL` is named by its column |
| **`ON DELETE`** | deleting a row others point to | default: refused while a row that remains points to it; `CASCADE` deletes them; `SET NULL` gives them `NULL`; a refused statement changes no row |
| **Constraints on a line** | the marks keys do not hold | foreign key and `NOT NULL`: exactly one; `UNIQUE` foreign key: a 1:1's second maximum; `CHECK` on two columns |
| **What no constraint states** | counting rows, at least one, overlaps | held by the program that writes, in a transaction (Lesson 8), or by nobody |
| **`ALTER TABLE`** | changing a table that has rows | `ADD COLUMN`, `DROP COLUMN`, `ADD CHECK`, `ADD FOREIGN KEY`, `SET NOT NULL`, `DROP CONSTRAINT`; a new rule is checked against today's rows |
| **`DROP TABLE`** | removing a table | refused while a table not dropped points to it; `CASCADE` drops those foreign keys, not their tables or rows; `IF EXISTS` |

## Key points

- A column's type is its first rule. A value stored in it must fit: PostgreSQL refuses a date that does not exist or a text too long for `VARCHAR(n)` (spaces past n are cut); it rounds a decimal with no error, `NUMERIC(p, s)` to s decimals and `INTEGER` to a whole number, then refuses it if it has too many digits before the point.
- A foreign key also decides what deleting the row it points to does: by default it is refused while a row that remains points to it; `ON DELETE CASCADE` deletes those rows too; `ON DELETE SET NULL` leaves them with `NULL`. A refused deletion changes no row, not even those its actions would have changed.
- `ALTER TABLE` checks a new rule against the rows already there and refuses it if one breaks it. `DROP TABLE` is refused while a table it does not drop points to it; with `CASCADE` it drops those foreign keys, not the tables that hold them or their rows.
- A constraint looks at one row (`NOT NULL`, `CHECK`), at a column's values across its table (`UNIQUE`, a key) or at the row a foreign key points to. No constraint of this lesson states a rule that counts rows past one (the last seat), needs rows of another table to point to a row ("at least one"), or compares rows other than by equal values (overlapping dates): the program that writes holds it, with Lesson 8's transactions, or nobody does.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **Constraints:** PostgreSQL 16's Constraints, each constraint of section 2 and the `ON DELETE` choices of section 3, with their exact rules.
- **Types:** PostgreSQL 16's Data Types, the types of section 1 and many more.
- **Changing tables:** PostgreSQL 16's Modifying Tables, the forms of `ALTER TABLE` of section 4.
