# Lesson 5: Normalization: Anomalies, Functional Dependencies and 1NF to 3NF

## Learning objectives

By the end of this lesson you will be able to:

- **Find** the anomalies of a table that stores facts in copies: (a) name the update, insert and delete anomaly, each with its rows; (b) count the copies of a fact, and find copies that disagree, with a query. *(Analyze)*
- **Judge** a functional dependency: (a) state it from the organization's rules, and test it on the rows with a query; (b) decide what a refutation shows, a wrong row or a rule that does not hold, and see that a test passed proves nothing. *(Evaluate)*
- **Find** a table's normal form: (a) its candidate keys, from its dependencies; (b) the highest of 1NF, 2NF and 3NF it is in, and the dependency that breaks the next one (partial or transitive). *(Analyze)*
- **Normalize** a table to 3NF: (a) split it on each dependency that breaks 2NF or 3NF, leaving the determinant behind as a foreign key; (b) write the new tables with their keys, and fill them with `SELECT DISTINCT`. *(Apply)*
- **Put** a split back with a join, and judge the split: (a) write `JOIN ... ON` for two tables, and count its rows against the table's; (b) tell a split the join gives back from one that adds rows, and see which rows a `NULL` leaves out. *(Evaluate)*

> **Where this sits:** Lesson 4 turned a model drawn first into tables with keys. This lesson starts from a file and the organization's rules, and finds the tables that hold each fact once.

> **Practice:** Lab --- Normalization · · Exercises with solutions

> **In class and afterwards.** The class goes through sections 1 to 3, and the lab's Setup, Step 1 and Step 2. The lab's Step 3, its two exercises and **To read later** are for later; the common errors and the exercises are for studying on your own.

In Lesson 4 each table came from the model; here the tables come out of one wide table, and the rules decide where each column goes.

## Why this matters

**One file, many copies.** The registrar sends one file: the roster, with a row for each enrollment, 1,388 rows. Its columns are

    student_id, student_name, section_id, term,
    course_code, title, emp_id, professor, grade

A row holds everything about one enrollment: who the student is, which section, which course and title, which professor, and the grade. That makes the file easy to read, and easy to break. A course's title is written again in the row of each enrollment in it, and a student's name in each of the student's rows. When a fact changes, each of those copies must change; if one is missed, the file disagrees with itself. In this roster, one student's name has two spellings: Step 2 of the lab finds whose.

Lesson 4 met the same trouble in small: section `74`'s professor is in `teaching` and in `sections.emp_id`, two places for one fact, and they disagree (Step 3 of Lesson 4's lab). So which tables hold each fact once, and how do the rules tell? Lesson 4 answered from a model drawn first. This lesson answers from the organization's rules, written about the columns of the file. The answer has a price, named here and weighed in Lesson 6: once the facts are in several tables, a question about two of them needs a join to put them back together.

## 1. Copies and their anomalies

A wide table mixes facts of several things in each row. This section counts the copies that follow from it, and the three ways copies go wrong.

### The same fact in several rows

When a table stores one fact in several rows, each of those rows holds a **copy** of it. Take a small roster, invented for this page and small enough to work by hand. It is called `small_roster` where SQL needs a name:

| student_id | name     | section_id | course_code | title          | grade |
|------------|----------|------------|-------------|----------------|-------|
| 1          | Eva Ruiz | 10         | COMP3201    | Databases      | A     |
| 1          | Eva Ruiz | 20         | MATH3101    | Linear Algebra | B     |
| 2          | Juan Paz | 10         | COMP3201    | Databases      | B     |
| 3          | Rita Gil | 11         | COMP3201    | Databases      | A     |
| 3          | Rita Gil | 20         | MATH3101    | Linear Algebra | C     |

Its key is `{student_id, section_id}`: a student is in a section at most once. The university's rules say that a student has one name, a section is of one course, a course has one title, and a student has one grade in a section.

Count the copies. "Databases", COMP3201's title, is in 3 rows, one for each enrollment in a section of COMP3201 (sections `10` and `11`). Eva Ruiz's name is in 2 rows, one for each of her sections. Each row mixes four facts: a student's (`name`), a section's (`course_code`), a course's (`title`) and an enrollment's (`grade`). Only the last one belongs to the row's key.

The registrar's roster shows the same in its first rows, printed in the Setup of the lab: three students of section `1`, and each row repeats the section's term, its course BIOL1101 with the title General Biology, and its professor, Rafael Serrano.

### Three anomalies

Copies bring three problems, called **anomalies**. Each one shows on the small roster with its rows.

- **Update anomaly.** Changing a fact means changing each copy of it. COMP3201 was called "Database Systems" until it was renamed "Databases", the title printed above. The rename changes three rows, and the `UPDATE` must reach all three:

  ``` sql
  UPDATE small_roster SET title = 'Databases' WHERE course_code = 'COMP3201'
  ```

  A copy missed leaves two versions of the title, and the table accepts them.

- **Insert anomaly.** A fact cannot be recorded without a row of another fact it does not depend on. A new course that nobody has taken has a code and a title, but no row to hold them: the row would need a `student_id`, and there is none, so `student_id` would be `NULL`. A column of the primary key refuses `NULL`.

- **Delete anomaly.** Deleting the last row of one fact loses another fact stored in it. Juan Paz has one row, (2, Juan Paz, 10) in the columns `student_id`, `name`, `section_id`. Delete that enrollment, and the table no longer knows that student 2 is Juan Paz. Rita Gil's row in section `11` is section `11`'s only row: delete it, and the table no longer knows that section `11` is a section of COMP3201.

No key sees copies that disagree. Two rows of COMP3201 with different titles are two enrollments, each with its own value of the key, so the key accepts both.

On the registrar's roster the copies are many. Step 1 of the lab counts the rows of each course and title:

``` python
%%sql
SELECT course_code, title, COUNT(*) AS n
FROM roster
GROUP BY course_code, title
ORDER BY n DESC, course_code
LIMIT 3
```

``` text
+-------------+--------------+----+
| course_code |    title     | n  |
+-------------+--------------+----+
|   MATH2101  |  Calculus I  | 83 |
|   BIOL3101  |   Ecology    | 80 |
|   CHEM3101  | Biochemistry | 79 |
+-------------+--------------+----+
```

The title Calculus I is in 83 rows: renaming MATH2101 means 83 changes, and each one missed is a second version of the title.

The same step tries the insert anomaly. `show_error`, the helper of Lesson 2's lab, tries a statement, prints what the database says, and undoes it:

``` python
show_error("INSERT INTO roster (section_id, course_code, title) "
           "VALUES (91, 'PHYS3201', 'Astronomy')")
```

``` text
Constraint Error: NOT NULL constraint failed: roster.student_id
```

The course PHYS3201 cannot be recorded: its row has no student, and `student_id` is a column of the roster's primary key.

## 2. Dependencies and normal forms

The university's rules ("a course has one title") have a name and a test. With them, a table's design can be judged before any copy goes wrong.

### Functional dependencies

A key is a rule about rows (Lesson 2): no two rows agree on it. A **functional dependency** is a rule of the same kind about two sets of columns. `X -> Y` holds in a table when, in every state the rules allow, two rows that agree on each column of X agree on each column of Y. X is the dependency's **determinant**. Several columns are written in braces, on either side:

    X -> Y                              two rows that agree on X agree on Y
    {student_id, section_id} -> grade   a determinant of two columns
    X -> {A, B}                         X -> A and X -> B, on one line

Like a key, a dependency is a rule of the organization, not a fact about the rows of today. The small roster's rules, read aloud:

- `student_id -> name`: a student has one name;
- `section_id -> course_code`: a section is of one course;
- `course_code -> title`: a course has one title;
- `{student_id, section_id} -> grade`: a student has one grade in a section.

A dependency has a direction. `name -> student_id` would say that two students never share a name. The rules do not say it, and two students with one name break it.

A superkey determines every column: in every state the rules allow, no two rows agree on it, so no two rows agree on it and differ elsewhere. The key `{student_id, section_id}` determines each column of the small roster: `grade` by its rule, `name` through `student_id`, `course_code` through `section_id`, and `title` through `course_code`.

The dependencies also give the candidate keys. `student_id` and `section_id` are on the right of no dependency: no other columns determine them, so every superkey holds both. Together they determine each column, so `{student_id, section_id}` is a superkey, and no smaller set is one: it is the only candidate key.

The registrar's roster has these rules, also printed in the lab's Setup:

    student_id -> student_name, section_id -> {term, course_code, emp_id},
    course_code -> title, emp_id -> professor, {student_id, section_id} -> grade

### Testing a dependency on the rows

Rows cannot prove a rule, but they can refute one, as with a key in Lesson 2. The test of `X -> Y` groups the rows by X and counts the different values of a column y of Y in each group, the largest count first:

``` sql
SELECT x, COUNT(DISTINCT y) AS n FROM t GROUP BY x ORDER BY n DESC, x LIMIT 3
```

A group whose X has a value, not `NULL`, with a count of two or more holds two rows that agree on X and differ on y: if the rows are right, it refutes `X -> Y`.

By hand, on the small roster after a rename that missed one copy: COMP3201 was renamed from "Database Systems" to "Databases" row by row, and Juan Paz's row was missed.

| student_id | name     | section_id | course_code | title            | grade |
|------------|----------|------------|-------------|------------------|-------|
| 1          | Eva Ruiz | 10         | COMP3201    | Databases        | A     |
| 1          | Eva Ruiz | 20         | MATH3101    | Linear Algebra   | B     |
| 2          | Juan Paz | 10         | COMP3201    | Database Systems | B     |
| 3          | Rita Gil | 11         | COMP3201    | Databases        | A     |
| 3          | Rita Gil | 20         | MATH3101    | Linear Algebra   | C     |

The test of `course_code -> title`:

``` sql
SELECT course_code, COUNT(DISTINCT title) AS n
FROM small_roster
GROUP BY course_code
ORDER BY n DESC, course_code
LIMIT 3
```

The group of COMP3201 has the titles Databases, Database Systems, Databases: 2 different ones. The group of MATH3101 has Linear Algebra twice: 1. So the result is

| course_code | n   |
|-------------|-----|
| COMP3201    | 2   |
| MATH3101    | 1   |

and COMP3201 refutes `course_code -> title`.

A refutation shows one of two things: a wrong row, or a rule that does not hold. The organization's rules tell which. Here the university's rule stands (a course has one title), so a row is wrong: a copy the update missed. Had `name -> student_id` been tested and refuted by two students with one name, the rows would be right and the rule wrong: the university has no such rule. Step 2 of the lab meets both kinds on the roster.

The same step tests `section_id -> course_code`:

``` python
%%sql
SELECT section_id, COUNT(DISTINCT course_code) AS n
FROM roster
GROUP BY section_id
ORDER BY n DESC, section_id
LIMIT 3
```

``` text
+------------+---+
| section_id | n |
+------------+---+
|     1      | 1 |
|     2      | 1 |
|     3      | 1 |
+------------+---+
```

The largest count is 1: the test passes. A pass proves nothing. It says that today's rows do not refute the rule, and cannot show that tomorrow's rows will keep it; the rule itself comes from the registrar.

One more limit: `COUNT(DISTINCT y)` skips `NULL`. A group with one known value and one `NULL` counts 1, so a missing value beside a known one is not seen.

### First normal form

A **normal form** is a condition on a table's design, stated with its keys and dependencies. A table is in **first normal form (1NF)** when each cell holds one value from its column's domain (not a list, nor a text that lists several) and a primary key keeps its rows apart.

A column `phones` with the cell "787-555-0101, 939-555-0102" holds two values in one cell: that table is not in 1NF. The fix is Lesson 4's: a multivalued attribute becomes a table of its own, `student_phones`, with a row for each number. Columns `phone1` and `phone2` hold one value in each cell, so with its key that table is in 1NF, and Lesson 4's problem stays: a third telephone has no column. 1NF does not see it.

The small roster is in 1NF: each cell holds one value, and `{student_id, section_id}` keeps its rows apart.

### Second normal form: the whole key

A **non-key column** belongs to no candidate key. A **partial dependency** makes a non-key column depend on some of the columns of a candidate key, not all. A table is in **second normal form (2NF)** when it is in 1NF and has no partial dependency. A key of one column has no part that is some of its columns and not all, so a table whose candidate keys each have one column has no partial dependency: if it is in 1NF, it is in 2NF.

On the small roster, the only candidate key is `{student_id, section_id}`, and `name`, `course_code`, `title` and `grade` are its non-key columns. `name` depends on `student_id` alone; `course_code` and `title` depend on `section_id` alone (`title` through `course_code`); only `grade` needs both columns of the key. The small roster is in 1NF and not in 2NF, and the first dependency that breaks 2NF is `student_id -> name`. That is where the copies come from: Eva Ruiz's name sits in each row of hers, because the row's key is about the enrollment, not about her.

Taking each fact to the part of the key it depends on gives three tables:

    students(student_id PK, name)
    sections(section_id PK, course_code, title)
    enrollments(student_id PK FK -> students, section_id PK FK -> sections, grade)

Among the registrar's rules, these break 2NF in the roster:

    student_id -> student_name, section_id -> {term, course_code, emp_id}

### Third normal form: nothing but the key

2NF looks at the parts of a key. A non-key column can also depend on another non-key column. A table is in **third normal form (3NF)** when it is in 2NF and, for each dependency `X -> A` of a non-key column A not in X, X is a superkey. In William Kent's words (1983), each non-key column depends on the key, the whole key and nothing but the key. A **transitive dependency** breaks 3NF: the key determines X, X is not a superkey, and X determines A.

Take `sections(section_id, course_code, title)` from the 2NF split. Its key has one column, so it is in 2NF. But `course_code` determines `title`, and it is not a superkey of `sections`: COMP3201 has two sections, 10 and 11. The chain is

    section_id -> course_code -> title

so `sections` is in 2NF and not in 3NF, and the dependency that breaks 3NF is `course_code -> title`. Its copy: "Databases" is written once for each section of COMP3201.

A determinant that is a candidate key breaks nothing. In `departments(dept_id, name, building)`, if no two departments share a name, `name` is a candidate key, and `name -> building` has a superkey for determinant: the table can be in 3NF with it.

In the registrar's roster, these break 3NF:

    course_code -> title, emp_id -> professor

## 3. Splitting and joining

A dependency that breaks 2NF or 3NF tells how to split the table. A join puts the pieces back, and counting its rows tells whether the split was lossless.

### Splitting a table

To remove a dependency `X -> Y` that breaks 2NF or 3NF, split the table in two (formally, a **decomposition**):

- a new table of X and every non-key column X determines, directly or through another, keyed by X;
- the old table without those columns, where X stays as a foreign key to the new table.

A new table that holds a transitive dependency is split again the same way, until each table is in 3NF.

On the small roster: `student_id -> name` gives `students`. `section_id -> course_code` gives a table of `section_id`, `course_code` and `title` (`title` through `course_code`), which holds `course_code -> title` and is split again into `courses` and `sections`. What stays is `enrollments`:

    students(student_id PK, name)
    courses(course_code PK, title)
    sections(section_id PK, course_code FK -> courses)
    enrollments(student_id PK FK -> students, section_id PK FK -> sections, grade)

Each new table is filled with `SELECT DISTINCT` of its columns, which keeps one row of each combination. For `courses`:

``` sql
CREATE TABLE courses (
    course_code VARCHAR PRIMARY KEY,
    title       VARCHAR
);
INSERT INTO courses SELECT DISTINCT course_code, title FROM small_roster
```

The three rows of COMP3201 give one. Here every row has a `course_code`; a row without one would bring a `NULL` key, so a table is filled from the rows whose X has a value. The four tables hold 3, 2, 3 and 5 rows:

| students: student_id | name     |
|----------------------|----------|
| 1                    | Eva Ruiz |
| 2                    | Juan Paz |
| 3                    | Rita Gil |

| courses: course_code | title          |
|----------------------|----------------|
| COMP3201             | Databases      |
| MATH3101             | Linear Algebra |

| sections: section_id | course_code |
|----------------------|-------------|
| 10                   | COMP3201    |
| 11                   | COMP3201    |
| 20                   | MATH3101    |

| enrollments: student_id | section_id | grade |
|-------------------------|------------|-------|
| 1                       | 10         | A     |
| 1                       | 20         | B     |
| 2                       | 10         | B     |
| 3                       | 11         | A     |
| 3                       | 20         | C     |

"Databases" is now stored once. The key refuses a second version of a fact: on the small roster of Testing a dependency, with the copy the update missed, `SELECT DISTINCT course_code, title` gives two rows for COMP3201, and the primary key of `courses` refuses the second. Copies that disagree are fixed first.

The registrar's rules split the roster into Lesson 4's tables, with the roster's columns:

    students(student_id PK, name)
    courses(course_code PK, title)
    professors(emp_id PK, name)
    sections(section_id PK, term, course_code FK -> courses, emp_id FK -> professors)
    enrollments(student_id PK FK -> students, section_id PK FK -> sections, grade)

A design mapped from a good ER model is usually in 3NF already. Step 3 of the lab splits the roster, and meets the two spellings.

### Putting it back: the join

After the split, a question about facts in two tables needs both again. A **join** pairs their rows:

``` sql
SELECT ... FROM a JOIN b ON a.x = b.x
```

pairs each row of `a` with each row of `b` that has the same value in `x`, one row for each pair. A row with no partner, or with `NULL` in `x`, is left out: this join is the **inner join**, and Lesson 11's outer joins keep such rows. A column whose name is in both tables is written `table.column`.

Each enrollment with the student's name:

``` sql
SELECT enrollments.student_id, name, section_id, grade
FROM enrollments JOIN students ON enrollments.student_id = students.student_id
```

`student_id` is in both tables, so it is written `enrollments.student_id`; `name`, `section_id` and `grade` are each in one. Row by row: the enrollment (1, 10, A) meets the one student with `student_id` 1, Eva Ruiz; so does (1, 20, B); (2, 10, B) meets Juan Paz; (3, 11, A) and (3, 20, C) meet Rita Gil. Each enrollment has one partner, so the join gives 5 rows, each with its name, in an order the query does not fix:

| student_id | name     | section_id | grade |
|------------|----------|------------|-------|
| 1          | Eva Ruiz | 10         | A     |
| 1          | Eva Ruiz | 20         | B     |
| 2          | Juan Paz | 10         | B     |
| 3          | Rita Gil | 11         | A     |
| 3          | Rita Gil | 20         | C     |

Now add to `sections` a section `12` whose course is not set yet: (12, `NULL`). The join

``` sql
SELECT section_id, title
FROM sections JOIN courses ON sections.course_code = courses.course_code
```

gives 3 rows, against the 4 of `sections`: section `12` has `NULL` in `course_code`, which equals no value, so it has no partner and is left out. Exercise 1 of the lab meets sections with no professor.

This is the price of normalizing: a student's name beside a grade now takes a join. Lesson 6 weighs it.

### A split that adds rows

A split is **lossless** when the join of its parts gives back the table's rows, no more and no fewer. Joined on X, the parts (each column of the table in one part or both) give back the table's rows when X is a key of one part in its rows, and each row has a value in X. A key declared on that part makes sure of it, since its fill refuses a second version. On a column that is a key of neither part, the join can add rows that were never in the table. So count both: more rows than the table shows an added one, fewer a lost one.

Take the small roster's pairs with their course, `enrolled(student_id, section_id, course_code)`, and split it on `course_code` into two parts; each column is in a part:

    took(student_id, course_code)
    offered(course_code, section_id)

| enrolled: student_id | section_id | course_code |
|----------------------|------------|-------------|
| 1                    | 10         | COMP3201    |
| 1                    | 20         | MATH3101    |
| 2                    | 10         | COMP3201    |
| 3                    | 11         | COMP3201    |
| 3                    | 20         | MATH3101    |

| took: student_id | course_code |
|------------------|-------------|
| 1                | COMP3201    |
| 1                | MATH3101    |
| 2                | COMP3201    |
| 3                | COMP3201    |
| 3                | MATH3101    |

| offered: course_code | section_id |
|----------------------|------------|
| COMP3201             | 10         |
| COMP3201             | 11         |
| MATH3101             | 20         |

`enrolled` has 5 rows, `took` 5 and `offered` 3. `course_code` is a key of neither part: COMP3201 has three students in `took` and two sections in `offered`. The join

``` sql
SELECT took.student_id, offered.section_id, took.course_code
FROM took JOIN offered ON took.course_code = offered.course_code
```

pairs each of COMP3201's three students with each of its two sections, 6 rows, and MATH3101's two students with its one section, 2 rows: 8 rows, against 5. The pairs (`student_id`, `section_id`) that were never enrolled are (1, 11), (2, 11) and (3, 10): COMP3201 has two sections, so each of its students meets both.

The split of Splitting a table is the other kind. There `enrollments` and `sections` are joined on `section_id`, the key of `sections`: each enrollment meets one section, and the join gives back the 5 rows.

## To read later

**Three details.** First, 3NF can still hold a copy, when a column of a candidate key depends on columns that are not a superkey. Boyce-Codd normal form (BCNF) removes that case, and fourth and fifth normal form (4NF, 5NF) go further. They are named here, not taught.

Second, a surrogate key does not remove a copy. Add a column `row_id` to the roster as its primary key: `{student_id, section_id}` is still a candidate key, since a student is still in a section at most once, and `student_id -> student_name` is still a partial dependency of it. The names are still copied.

Third, a determinant of several columns is tested with `GROUP BY` on all its columns, for instance for `{student_id, section_id} -> grade`:

``` sql
SELECT student_id, section_id, COUNT(DISTINCT grade) AS n
FROM roster
GROUP BY student_id, section_id
ORDER BY n DESC, student_id, section_id
LIMIT 3
```

A group with `NULL` in X refutes nothing: `NULL` is no value, so its rows do not agree on X.

## Common errors

1.  **A dependency read the wrong way,** `title -> course_code` for `course_code -> title`. The determinant is the side whose value fixes the other: "a course has one title" is `course_code -> title`. `title -> course_code` would say that two courses never share a title.
2.  **A test passed taken as proof.** A pass says that today's rows do not refute the rule. The rule comes from the organization.
3.  **A fact of the pair moved with one side,** such as `grade` into `students`. A grade belongs to a student in a section: Eva Ruiz has an A and a B, and one row of `students` has one cell for it. `grade` stays in `enrollments`, with `{student_id, section_id} -> grade`.
4.  **A split on a column that is a key of neither part,** as `took` and `offered` on `course_code`. Split on the determinant of a dependency, which becomes the key of its new table, and count the join's rows against the table's.
5.  **A join whose `ON` pairs columns that mean different things.** On the split, `enrollments.section_id = students.student_id` gives 0 rows, with no error: no section number equals a student number there. Pair the foreign key with the key it points to, `enrollments.student_id = students.student_id`.

## A frequent question

**Isn't a foreign key a copy?** No. `course_code` in each section of a course is a reference to one row of `courses`; the title is stored once, in that row. What a reference costs is Lesson 4's question about natural keys: a changed code must change in each row that points to it. A surrogate key, which never changes, avoids it.

## Exercises

- In the lab, after its three steps, you have two tasks: *put it back with joins* (Exercise 1) and *a split that adds rows* (Exercise 2).
- In the exercises with solutions, Exercises 2, 3, 6 and 7 have a box where your query runs inside the page; the rest are to do by hand:
  - *Copies and anomalies* (Exercises 1 and 2): anomalies in the shop's sales, and two versions of one town.
  - *Dependencies and normal forms* (Exercises 3, 4 and 5): is the price paid a copy, what the tests show, and which normal form.
  - *Splitting and joining* (Exercises 6, 7 and 8): the shop in third normal form, each order and its town, and which split comes back.
  - *In another place* (Exercise 9): a vet clinic's visits.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Copy and anomalies** | one fact stored in several rows | update: each copy must change; insert: a fact needs a row of another; delete: the last row of one fact loses another |
| **Functional dependency** | a rule of the organization about columns | `X -> Y`: two rows that agree on X agree on Y, in every state the rules allow; X is the determinant |
| **The test** | a dependency against the rows | `GROUP BY` X, `COUNT(DISTINCT y)`, largest first: 2 or more, X not `NULL`, refutes it if the rows are right; no count proves it |
| **1NF** | each cell and each row | one value in each cell, from its column's domain, and a primary key |
| **2NF** | a candidate key of several columns | 1NF, and no non-key column depends on some of a candidate key's columns and not all |
| **3NF** | a non-key column determined by another non-key column | 2NF, and each `X -> A` of a non-key A not in X has a superkey X |
| **Split** | a dependency that breaks 2NF or 3NF | a table of X and every non-key column X determines, keyed by X; X stays as a foreign key; filled with `SELECT DISTINCT` |
| **Join** | a question about facts in two tables | `a JOIN b ON a.x = b.x`: one row for each pair with the same x; no partner, or `NULL` in x: left out |
| **Lossless split** | judging a split | joined on a key of one part, with a value in every row; on a key of neither, rows can be added: count both |

## Key points

- A table that stores one fact in several rows holds copies, and three anomalies follow: a change must reach each copy (update); a fact cannot be recorded without a row of another (insert); deleting the last row of one fact loses another (delete).
- A functional dependency `X -> Y` is a rule: two rows that agree on X agree on Y. A test on the rows can refute it, never prove it; a refutation shows a wrong row or a rule that does not hold, and the organization's rules tell which.
- 1NF: one value in each cell, and a key. 2NF: no non-key column depends on some of the columns of a candidate key and not all. 3NF: each dependency `X -> A` of a non-key column A not in X has a superkey X as determinant: the key, the whole key and nothing but the key.
- Split on `X -> Y`, a table keeps X and every non-key column X determines, keyed by X, and X stays behind as a foreign key; joined on X, the parts give back the table's rows when X is a key of its part in the rows (declared, the fill refuses a second version), but for rows with `NULL` in X. Joined on a column that is a key of neither part, they can give rows that were never there.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **The normal forms, in plain words:** William Kent, A Simple Guide to Five Normal Forms in Relational Database Theory (1983), the source of "the key, the whole key and nothing but the key", and of the forms beyond the third.
- **The join in DuckDB:** DuckDB's page on `FROM` and joins, with the inner join and the others of Lesson 11.
