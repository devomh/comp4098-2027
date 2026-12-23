# Lesson 2: The Relational Model: Keys and References Between Tables

## Learning objectives

By the end of this lesson you will be able to:

- **Describe** a table as the relational model does: (a) name its parts, and say what a relation never has and an SQL table can have; (b) find the rows where a value is missing. *(Understand)*
- **Find** the keys of a small table by hand: (a) decide whether a set of columns is a superkey; (b) find its candidate keys. *(Apply)*
- **Write** queries that test whether a column, or several together, can be a key: (a) are values repeated? (b) are values missing? *(Apply)*
- **Choose** what identifies the rows of a table: (a) separate a column with no repeats today from one that the rules keep without them; (b) defend the choice of a primary key. *(Evaluate)*
- **Predict** what a database does with a change: (a) read the primary and foreign keys in a `CREATE TABLE`; (b) say which of them the change breaks, or that it breaks none. *(Analyze)*

> **Where this sits:** Lesson 1 took one set of data from its source to an answer, with queries on one table. Here the data is a university's, invented for this course, and it comes in several tables. Before we ask them anything, we need to know which row is which, and which rows go together.

> **Practice:** Lab --- The Relational Model · · Exercises with solutions

> **In class and afterwards.** The class goes through sections 1 to 3, and the lab's Setup, Step 1 and Step 2. This page also quotes results of the lab's Steps 3 and 4: you do not need to have run them. Those two steps, the lab's three exercises and **To read later** are for later; the common errors and the exercises are for studying on your own.

## Why this matters

**Which Ana Rivera?** The professor of section 74 sends the university a message: "Ana Rivera: A". But section 74 has two students called Ana Rivera, and the whole university has three. Step 1 of the lab asks for them:

``` text
+------------+------------+----------------------------+------------+
| student_id |    name    |           email            |    dob     |
+------------+------------+----------------------------+------------+
|    1025    | Ana Rivera | ana.rivera@campus.example  | 2003-11-16 |
|    1215    | Ana Rivera | ana.rivera2@campus.example | 2003-08-10 |
|    1296    | Ana Rivera |            None            | 2006-07-18 |
+------------+------------+----------------------------+------------+
```

They are three people, each with her own date of birth (`dob`). Who gets the A? The e-mail would settle it for two of them. The third has none yet: the lab's tables show `None` where a value is missing.

The name does not settle it, and using it can do harm. A query with `GROUP BY name` would join the three into one person, with no error.

So a table must be able to say which row is which. And a grade is in one table, while the student's name is in another: something must say which rows of the two go together. These are the two questions of the lesson. **What identifies a row? And how can one row point to another?**

## 1. A table is a set of rows

The **relational model** is the idea behind the tables of an SQL database. It sees a table as a **relation**: a set of **tuples**, its rows. Each tuple has at most one value for each **attribute**, a column. The value is taken from the attribute's **domain**: the values allowed there. When the value is missing, its place is marked `NULL`, which is the next idea of this section.

| In the model | In SQL | In the table `students` |
|----|----|----|
| relation | table | `students` |
| tuple | row | one student |
| attribute | column | `student_id`, `name`, `email`, `dob` |
| domain | the values allowed in a column | for `dob`, the dates |

The word "set" says two things:

- **No two rows are equal.** A set has an element or does not have it; it cannot have it twice.
- **The rows have no order.** "The third row of `students`" says nothing, unless an `ORDER BY` decides which one is third. A row is found by its values, never by its place.

An SQL table is a little different. With no declared key, it accepts two equal rows, and then nothing in them tells one from the other. Keys, the subject of section 2, are what prevents it.

"At most one value" also has a consequence. A student with two telephones does not fit in one cell. The university has another table for them, `student_phones`, with a row for each telephone of each student.

From here on we use the everyday words: table, row, column.

### When a value is missing

`NULL` marks a missing value. It is not 0, and it is not `''`, which is a text with no letters. It says that there is no value there.

Is a missing e-mail equal to another missing one? It is not known. That is how SQL answers too: a comparison with `NULL` is neither true nor false. And `WHERE` keeps only the rows whose condition is **true**.

The table `students` has 300 rows. Here are three conditions on it (`<>` means "different from"):

| Condition                                    | Rows it keeps |
|----------------------------------------------|---------------|
| `WHERE email = NULL`                         | 0             |
| `WHERE email IS NULL`                        | 9             |
| `WHERE email <> 'ana.rivera@campus.example'` | 290           |

- The first one finds nothing, and gives no error. For each row, the comparison is neither true nor false.
- The second one finds the 9 students without an e-mail, the newest ones. To find missing values, write `IS NULL`. To find the others, `IS NOT NULL`.
- The third one is a trap. Only one student has that e-mail, so there are 299 others. The query gives 290. The 9 students without an e-mail are left out, again with no error: whether a missing e-mail is different from that one is not known either.

**Never = NULL**

To ask whether a value is missing, write `IS NULL` or `IS NOT NULL`. A condition with `= NULL` finds no row, even when values are missing.

## 2. What identifies a row

Now a smaller table. The library lends study rooms, and each row of `bookings` is one booking: this room, in this slot of time, for this student. The table holds one week of bookings, so a slot such as Mon 10:00 is one moment. None of the three is ever missing.

| room | slot      | student |
|------|-----------|---------|
| A    | Mon 10:00 | 1       |
| B    | Mon 10:00 | 2       |
| A    | Mon 11:00 | 2       |
| A    | Tue 10:00 | 1       |

It has two rules. A room has one booking at a time. A student books one room at a time.

A set of columns **identifies** the rows when each row has a value in each of those columns, and no two rows share the same combination of values: today, and with every row that the rules let in. We write a set of columns in braces, such as `{room, slot}`. A **superkey** is a set of columns that identifies the rows, or that contains one that does. So adding columns never spoils a superkey.

Try the sets one by one:

- `{room}`: A is repeated. Not a superkey.
- `{slot}`: Mon 10:00 is repeated. `{student}`: 1 is repeated, and so is 2. Not superkeys.
- `{room, slot}`: four different pairs. And the first rule keeps them so: two bookings of one room in one slot are forbidden. It is a superkey.
- `{slot, student}`: also four different pairs, and the second rule keeps them so. It is a superkey.
- `{room, student}`: (A, 1) appears twice. Student 1 took room A on Monday and again on Tuesday, which no rule forbids. Not a superkey.
- `{room, slot, student}`: it contains `{room, slot}`, which already identifies the rows. It is a superkey.

The superkeys are `{room, slot}`, `{slot, student}` and `{room, slot, student}`. Notice the two steps. The rows can rule a set out; for the ones that remain, we read the rules.

### With no column to spare

`{room, slot, student}` identifies the rows, but it has more than it needs. A **candidate key** is a superkey with no column to spare. To see whether a superkey is one, take out one column at a time. If none of the smaller sets is a superkey, it is a candidate key.

- `{room, slot, student}`: take out `student`, and `{room, slot}` remains, which is a superkey. So `student` was to spare, and this is not a candidate key.
- `{room, slot}`: take out `slot`, and `{room}` is not a superkey. Take out `room`, and `{slot}` is not one either. Both columns are needed: it is a candidate key.
- `{slot, student}`: neither `{slot}` nor `{student}` is a superkey. It is a candidate key too.

With three columns, there are seven sets of one, two or three:

| Set of columns          | Superkey? | Candidate key?               |
|-------------------------|-----------|------------------------------|
| `{room}`                | no        | no                           |
| `{slot}`                | no        | no                           |
| `{student}`             | no        | no                           |
| `{room, slot}`          | yes       | yes                          |
| `{slot, student}`       | yes       | yes                          |
| `{room, student}`       | no        | no                           |
| `{room, slot, student}` | yes       | no: `{room, slot}` is enough |

Being small is not the point. A candidate key can have two columns, if both are needed. And a table can have more than one: `bookings` has two, `{room, slot}` and `{slot, student}`.

### A query that asks the rows

By hand you can check four rows. For 300, write a query. Two things can stop a column from identifying the rows of today: a value that is repeated, and a value that is missing. One comparison looks for both:

- `COUNT(*)` counts the rows.
- `COUNT(DISTINCT x)` counts the **different** values of the column `x`, and does not count `NULL`.

If the two numbers are equal, no value is repeated and none is missing. We say that the column **passes the test**.

Try it by hand on the three Ana Rivera rows of *Why this matters*. `COUNT(*)` is 3. `COUNT(DISTINCT name)` is 1, since the name is the same. `COUNT(DISTINCT email)` is 2: the missing e-mail is not counted. On those rows, neither `name` nor `email` passes.

Step 1 of the lab tests three columns of `students` at once (`%%sql` tells the notebook that the rest of the cell is SQL):

``` python
%%sql
SELECT COUNT(*) AS n, COUNT(DISTINCT student_id) AS ids,
       COUNT(DISTINCT name) AS names, COUNT(DISTINCT email) AS emails
FROM students
```

``` text
+-----+-----+-------+--------+
|  n  | ids | names | emails |
+-----+-----+-------+--------+
| 300 | 300 |  293  |  291   |
+-----+-----+-------+--------+
```

`student_id` passes: 300 rows, 300 different numbers. The names and the e-mails fall short, and these counts do not say why. Are values repeated, or missing? A `GROUP BY` on the column tells you, with the largest group first:

``` python
%%sql
SELECT email, COUNT(*) AS n
FROM students
GROUP BY email
ORDER BY n DESC, email
LIMIT 3
```

``` text
+---------------------------------+---+
|              email              | n |
+---------------------------------+---+
|               None              | 9 |
|  adriana.aponte@campus.example  | 1 |
| adriana.figueroa@campus.example | 1 |
+---------------------------------+---+
```

The missing values make one group, of 9 rows: `GROUP BY` puts every `NULL` in one group, although `NULL = NULL` is not true. The next group has 1 row, and no group after it can be larger. So no e-mail is repeated; some are missing. The same query by `name` starts with another kind of group: Ana Rivera, with three rows. That is a repeat.

**For two columns together,** `GROUP BY a, b` makes a group for each pair of values. If no group has more than one row, no pair is repeated. Ask for the largest group. On `bookings`, with `room` and `student`:

``` sql
SELECT room, student, COUNT(*) AS n
FROM bookings
GROUP BY room, student
ORDER BY n DESC
LIMIT 1
```

| room | student | n   |
|------|---------|-----|
| A    | 1       | 2   |

The pair (A, 1) is in two rows: a repeat. If the first group had `n` equal to 1, no pair would be repeated. The missing values would still need their own query, whose `WHERE` must find nothing:

``` sql
SELECT room, student
FROM bookings
WHERE room IS NULL OR student IS NULL
```

`OR` keeps a row when at least one of its two conditions is true.

When both hold, that is, when no group has more than one row and this query finds nothing, the pair passes the test. On `bookings`, `{room, student}` does not pass: it has a repeat.

### Unique today is not a key

Go back to `bookings` when it had only its first 3 rows:

| room | slot      | student |
|------|-----------|---------|
| A    | Mon 10:00 | 1       |
| B    | Mon 10:00 | 2       |
| A    | Mon 11:00 | 2       |

Here `{room, student}` passes the test: three rows, three different pairs, none missing. Then the fourth row arrives: the same student, in the same room, on another day. It breaks no rule. And the pair no longer passes.

The query was not wrong. It answered about the rows of that day, and a key is a rule about every row that may come. So the test can say no, but never yes:

- **It passes.** No row of today is against it, and that is all. In a table with no rows, everything passes.
- **It fails because of a repeat.** If the rows are right, that set of columns is not a superkey.
- **It fails only because of a `NULL`.** If the rows are right, a single column is not a superkey either. A set of several columns is not a candidate key, but it may still contain one. In `students`, `{student_id, email}` fails by the 9 missing e-mails alone. It contains `{student_id}`, which the university gives to each student once: so it is a superkey, and not a candidate key.

To say yes, you need to know the rule. Take the university's professors. Could `name` be their key? Exercise 2 of the lab counts. Whatever it finds, no rule stops the university from hiring two people with the same name.

### One is chosen

The **primary key** is the candidate key that we choose to identify the rows. A table has at most one, and it can have one column or several. Three questions help to choose:

1.  Is it always known?
2.  Can it change?
3.  Does a rule keep it from repeating?

For `students`, the answer is `student_id`. The university gives one to each student, once. `name` repeats. `email` is missing at first, and it can change.

For `enrollments`, where each row says that a student is in a section, the primary key is `{student_id, section_id}`. A student is in a section once, so the rule keeps the pair from repeating. One column is not enough: a student can be in many sections, and a section can have many students.

We can also **declare** the primary key, in the definition of the table. Then DuckDB and PostgreSQL refuse a row whose primary key is already in the table, and one whose primary key has a `NULL`. The rule no longer depends on our care.

Step 4 of the lab tries the same new row in two tables: `students_file`, as the file gave it, with no declared key, and `students`, with `student_id` declared as the primary key. The lab's helper `show_error` tries a statement, prints the database's answer, and undoes it. `INSERT INTO` adds a row, with its values in the order of the columns:

``` python
show_error("INSERT INTO students_file VALUES (1025, 'Someone Else', NULL, NULL)")
show_error("INSERT INTO students VALUES (1025, 'Someone Else', NULL, NULL)")
```

``` text
accepted
Constraint Error: Duplicate key "student_id: 1025" violates primary key constraint.
```

The first table accepts a second student 1025, and from then on that number would name two people. The second table refuses it, and the message says which key and which value.

## 3. Rows that point to other rows

Student 1025 is in section 74. In `enrollments` that is one row. It does not repeat her name, nor the section's course. It holds two values that point to other rows: its `student_id`, 1025, to one row of `students`, and its `section_id`, 74, to one row of `sections`. Here are the three rows, each under its table's name.

`enrollments`:

| student_id | section_id | enrolled_on | grade  |
|------------|------------|-------------|--------|
| 1025       | 74         | 2026-07-16  | `NULL` |

`students`:

| student_id | name       | email                     | dob        |
|------------|------------|---------------------------|------------|
| 1025       | Ana Rivera | ana.rivera@campus.example | 2003-11-16 |

`sections`:

| section_id | course_code | term    | emp_id | capacity |
|------------|-------------|---------|--------|----------|
| 74         | COMP3201    | 2026-08 | 101    | 13       |

The value 1025 in the enrollment is the key of a row of `students`, and the value 74 is the key of a row of `sections`.

Each of those two columns is a **foreign key**: a column whose value must be in the key it points to. Unless the table forbids it, a foreign key

- **can repeat:** many enrollments point to the same student;
- **can be `NULL`:** a section without a professor yet has `NULL` in its `emp_id`, and points to nobody.

**Referential integrity** is the rule that ties the tables together: every foreign key that is not `NULL` points to a row that exists.

*Figure: Five tables of the university. Below each name, its primary key. Each arrow is a foreign key, and reads "points to".*

Read it from the left. An enrollment points to a student and to a section. The section points to its course and to its professor. In `enrollments`, the same two columns do two jobs: each one is a foreign key, and the pair is the primary key.

### The rules, written down

Keys are declared in the definition of the table, `CREATE TABLE`. It has a line for each column, with its name and its type; then come the rules. Here you only read it. You will write it from Lesson 4 on. This is the definition of `enrollments`, from Step 3 of the lab:

``` sql
CREATE TABLE enrollments (
    student_id  INTEGER,
    section_id  INTEGER,
    enrolled_on DATE,
    grade       VARCHAR,
    PRIMARY KEY (student_id, section_id),
    FOREIGN KEY (student_id) REFERENCES students (student_id),
    FOREIGN KEY (section_id) REFERENCES sections (section_id)
);
```

- **The first four lines are the columns.** The types are `INTEGER`, `DATE` and `VARCHAR`, which is text.
- **`PRIMARY KEY (student_id, section_id)`** is one key of two columns. It is not two keys. Each column can repeat by itself; the pair cannot.
- **`FOREIGN KEY (student_id) REFERENCES students (student_id)`** says which column points, and where: to the column `student_id` of the table `students`.
- **`FOREIGN KEY (section_id) REFERENCES sections (section_id)`** does the same with the section.

When the key has one column, `PRIMARY KEY` can go beside it. The definition of `sections` begins that way: `section_id INTEGER PRIMARY KEY`.

Can `grade` be missing? Yes: no rule forbids it. Can `section_id`? No, because it is part of the primary key. The lab asks the database for a description of the table, and it says the same in the column `null`:

``` text
+-------------+-------------+------+------+---------+-------+
| column_name | column_type | null | key  | default | extra |
+-------------+-------------+------+------+---------+-------+
|  student_id |   INTEGER   |  NO  | PRI  |   None  |  None |
|  section_id |   INTEGER   |  NO  | PRI  |   None  |  None |
| enrolled_on |     DATE    | YES  | None |   None  |  None |
|    grade    |   VARCHAR   | YES  | None |   None  |  None |
+-------------+-------------+------+------+---------+-------+
```

`PRI` is beside two columns, and there is still one primary key: the pair.

### What the database refuses, and what it cannot see

Once the keys are declared, DuckDB and PostgreSQL check them at each change. For the foreign keys, there are three moments.

**A new row.** It is refused if a foreign key has a value that is not in the key it points to. In Step 4 of the lab, student 1025 asks for section 999:

``` python
show_error("INSERT INTO enrollments VALUES (1025, 999, DATE '2026-08-01', NULL)")
```

``` text
Constraint Error: Violates foreign key constraint because key "section_id: 999" does
not exist in the referenced table
```

No section has that number. The message names the key, `section_id`, and the value, 999.

**A change in a row.** It is refused if it would leave a foreign key like that one. Moving an enrollment of student 1025 to section 999, for example, would be refused for the same reason.

**The deletion of a row that others point to.** It is refused, unless the definition says what else to do. `DELETE FROM` takes out the rows for which the condition of its `WHERE` is true:

``` python
show_error("DELETE FROM students WHERE student_id = 1025")
```

``` text
Constraint Error: Violates foreign key constraint because key "student_id: 1025" is
still referenced by a foreign key in a different table. If this is an unexpected
constraint violation, please refer to our foreign key limitations in the
documentation
```

Without her row, the enrollments of student 1025 would keep a value that is in no row of `students`. The message names the key, `student_id`, and the value, 1025, which is "still referenced". Its last sentence is general text of DuckDB's, for refusals that nobody expects. This one is expected: it is the foreign key doing its job.

**And what does it not see?** Student 1025 asks for section 75, and at the desk the secretary writes 1215, the other Ana Rivera. Step 4's last trial sends that row to the database, and the answer is `accepted`. Student 1215 exists, section 75 exists, and the pair was not in the table. No declared rule is broken, so the row goes in, and it is the wrong person's.

**The database checks rules, not the truth**

It knows only the rules that were declared. This is the C of ACID, from Lesson 1's four promises: consistency is about the declared rules, and a row can follow them all and be false.

## To read later

**A candidate key that was not chosen can be declared too.** The word is `UNIQUE`: the values of that column do not repeat. In DuckDB and in PostgreSQL it accepts several `NULL`s, so it promises less than a primary key. A foreign key can also point to a `UNIQUE` column.

**A foreign key can point to its own table.** In `courses`, the column `prereq_code` could be declared so: it holds the code of another course, the one to take first. It is `NULL` when there is none.

**Systems differ.** What this page says of the declared keys holds in DuckDB and in PostgreSQL. SQLite accepts `NULL` in a primary key of text, unless told not to. And it checks no foreign key until that is switched on, with `PRAGMA foreign_keys = ON`. Deletions differ too. PostgreSQL can be told to delete the rows that point to the deleted one, or to leave their foreign key `NULL`. DuckDB, in our labs' version, only refuses.

## Common errors

1.  **Writing `WHERE email = NULL`.** It finds no row, and gives no error. Write `WHERE email IS NULL`.
2.  **"The test passed, so it is a key."** The test reads the rows of today. A key is a rule about every row that may come: look for the rule.
3.  **Calling `student_id` "the primary key of `enrollments`".** It is half of one. By itself it repeats, once for each section that the student is in. The primary key is the pair `{student_id, section_id}`.
4.  **"A foreign key cannot repeat, since it is a key."** It is the key of the **other** table. Here many rows can point to the same one, such as the enrollments of one student.
5.  **Giving a superkey with columns to spare when a candidate key is asked for.** `{room, slot, student}` identifies the bookings, but `{room, slot}` is enough. Take out one column at a time before you answer.

## A frequent question

**"I only read a file. Do I need keys?"** Yes, to know what you are counting. A CSV file or a DataFrame brings no declared rule. Whoever made it may have had one, and you cannot see it there.

So test before you group or count, and ask who gives the numbers. A failed test can show, for example, that a file was loaded twice. In pandas, `df["email"].is_unique` is not the whole test: with one missing value it can still say `True`. Look also at `df["email"].isna().any()`, which says whether any value is missing.

## Exercises

- In the lab, after its four steps, you have three tasks: *two tables not used yet* (Exercise 1), *the new professor* (Exercise 2), and *ten requests* (Exercise 3).
- In the exercises with solutions, Exercises 2, 4, 5 and 6 have a box where your query runs inside the page; the rest are to do by hand:
  - *Tables and missing values* (Exercises 1 and 2): the same table printed twice, and the customers without an e-mail.
  - *What identifies a row* (Exercises 3 to 7): who works at which register, and what identifies the customers, the lines of an order and the products of a shop.
  - *Rows that point to rows* (Exercises 8 and 9): eight changes to predict, and an order for nobody.
  - *In another place* (Exercise 10): two clinics that put their patients in one file.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Relation** | to see a table as the model does | a set of tuples: no two equal, no order, at most one value a cell; an SQL table can hold equal rows unless a key forbids them |
| **`NULL`** | a value is missing; it is not 0, and not a text with no letters | never `= NULL`; use `IS NULL`, `IS NOT NULL` |
| **Superkey** | to say that some columns identify the rows, for every row that may come | a set of columns that identifies the rows, or that contains one that does |
| **Candidate key** | to identify them with the columns that are needed, for every row that may come | a superkey with no column to spare; a table can have several |
| **Primary key** | to choose one of the candidate keys, at most one for each table | `PRIMARY KEY (a, b)`; a repeated one, or one with a `NULL`, is refused |
| **Foreign key** | to point to a row, of another table or of the same one | `FOREIGN KEY (a) REFERENCES t (b)`; unless forbidden, it can repeat and it can be `NULL` |
| **Referential integrity** | at each change: a new row, a changed one, a deleted one | every foreign key that is not `NULL` points to a row that exists |

## Key points

- A column can identify the rows of a table only if every row has a value in it and no value is repeated. COUNT(\*) and COUNT(DISTINCT x) are equal exactly when both are true, because COUNT(DISTINCT x) does not count NULL. To find the missing ones, write IS NULL: no comparison with = NULL is ever true.
- A key is a rule about every row that may come. If the rows of today are right, a column with a repeated or a missing value is not a key; but they can never show that it is one. Among the candidate keys, the ones with no column to spare, we choose one: the primary key.
- A foreign key with a value points to a row that exists; with NULL, to nobody. With the keys declared, DuckDB and PostgreSQL refuse a repeated or missing primary key, a foreign key with a value that is not in the key it points to and, unless told otherwise, the deletion of a row that others point to. No database knows when a row points to the wrong one.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **Keys in PostgreSQL:** the chapter Constraints, with primary keys, foreign keys and what can happen on a deletion; and a short tutorial, Foreign Keys.
- **Keys in DuckDB:** its page on constraints, the system that the lab uses.
- **Where the model comes from:** the article by E. F. Codd that proposed it, in 1970. Its first pages read well.
