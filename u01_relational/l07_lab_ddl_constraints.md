---
title: "Lab: Table Definitions in PostgreSQL: Types, Constraints, ALTER and DROP"
unit: "I"
lesson: 7
type: lab
runtime: colab
tags: [PostgreSQL, data types, constraints, NOT NULL, UNIQUE, CHECK, DEFAULT, ON DELETE, ALTER TABLE, DROP TABLE, SQL, university]
difficulty: introductory
duration: "80 mins"
---

# Lab: Table Definitions in PostgreSQL: Types, Constraints, ALTER and DROP

**Goal:** define the university's seven tables whole in PostgreSQL, each column with its type and its rules, load
Lesson 2's files into them, and try rows, deletions and changes that the definitions accept or refuse. This lab goes
with the concept page
[Table Definitions in PostgreSQL: Types, Constraints, ALTER and DROP](l07_concept_ddl_constraints.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. Step 1 defines two tables and tries rows on them, Step 2 has you write three definitions, Step 3 deletes rows that other rows point to, Step 4 changes tables that have rows, and the three exercises of *Your Turn* judge a rule, define a table of chairs and drop a table. Before each cell that tries statements, write in a text cell what you expect of each one: accepted, or refused and by which rule. Then run it. The tables live in a server, not in the notebook: they stay after a restart of the session, and the last cell of Setup drops them, so running the lab again from the top starts it over.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u01_relational/l07_lab_ddl_constraints.ipynb)

## Setup

This lab runs on Google Colab, which installs PostgreSQL and starts it. PostgreSQL is a database server: a program
that keeps the tables and answers the programs that connect to it, its clients. Here the server runs on the same
machine as the notebook, so its address is `localhost`; the notebook connects to its database `postgres` as the user
`postgres`, whose password is `postgres`.

The first cell installs `jupysql` and the server, starts the server, and gives the user `postgres` its password. Run
it once in each runtime: it takes about a minute.

```python
%pip install -q jupysql==0.11.1
!apt-get -y -qq install postgresql > /dev/null 2>&1
!service postgresql start > /dev/null
!sudo -u postgres psql -q -c "ALTER USER postgres PASSWORD 'postgres';"
```

The second cell brings the tools and opens two connections to the server: `engine`, which the helpers below use, and
`uni`, which every `%%sql` cell uses. The address is written out in both. It prints nothing.

```python
%%capture
import textwrap
from pathlib import Path

import requests
import sqlalchemy

engine = sqlalchemy.create_engine(
    "postgresql+psycopg2://postgres:postgres@localhost/postgres")
%load_ext sql
%config SqlMagic.feedback = 0
%config SqlMagic.displaycon = False
%sql postgresql+psycopg2://postgres:postgres@localhost/postgres --alias uni
```

The third cell defines two helpers and prints nothing. `show_error(sql)` is Lesson 2's, on its own connection: it
tries a statement, prints `accepted` or the first line of what the server answers when it refuses it, and then undoes
the statement in both cases, so the tables stay as they were. A statement the server refuses in a `%%sql` cell would
stop the notebook, so each statement that may be refused goes through `show_error`. `load(name)` fills the table
`name` from its file with PostgreSQL's `COPY`, and prints how many rows the table then holds. It first copies the file
into `/tmp`, a folder the server can read. Three Python forms in them are new:

- `with engine.connect() as db:` opens a connection, `db`, for the lines indented under it, and closes it after them;
- `with engine.begin() as db:` does the same, and at the end commits what those lines did, so that it stays;
- `.scalar()` takes the one value of an answer that has one row and one column.

```python
def show_error(sql):
    """Try a statement, print what the database says, and undo it."""
    with engine.connect() as db:
        try:
            db.execute(sqlalchemy.text(sql))
            print("accepted")
        except sqlalchemy.exc.DBAPIError as error:
            print(textwrap.fill(str(error.orig).splitlines()[0], 84))
        finally:
            db.rollback()

FOLDER = Path("data/university")
URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u01_relational/data/university"

def load(name):
    """Copy the file of the table `name` into it, and count its rows."""
    path = Path("/tmp") / f"{name}.csv"    # a folder the server can read
    if (FOLDER / f"{name}.csv").exists():
        path.write_bytes((FOLDER / f"{name}.csv").read_bytes())
    else:                                  # on Colab: from the course's site
        reply = requests.get(f"{URL}/{name}.csv", timeout=60)
        reply.raise_for_status()
        path.write_bytes(reply.content)
    with engine.begin() as db:
        db.execute(sqlalchemy.text(f"COPY {name} FROM '{path}' (FORMAT csv, HEADER)"))
        n = db.execute(sqlalchemy.text(f"SELECT COUNT(*) FROM {name}")).scalar()
    print(f"{name:15} {n} rows accepted")
```

The data are the university of Lesson 2, seven files in `data/university/`:

| Table | One row is | Columns |
|---|---|---|
| `departments` | a department | `dept_id`, `name`, `building` |
| `professors` | a professor | `emp_id`, `name`, `dept_id` |
| `courses` | a course | `course_code`, `title`, `credits`, `prereq_code` |
| `students` | a student | `student_id`, `name`, `email`, `dob` (date of birth) |
| `sections` | a section: a course offered in a term | `section_id`, `course_code`, `term`, `emp_id`, `capacity` |
| `enrollments` | an enrollment: a student in a section | `student_id`, `section_id`, `enrolled_on`, `grade` |
| `student_phones` | a telephone of a student | `student_id`, `phone_number`, `phone_type` |

The tables stay in the server after a restart of the session, so the last cell of Setup drops the tables an earlier
run left. Step 4 tries `DROP TABLE`; `IF EXISTS` lets the cell run when there is no table to drop. It prints nothing.

```python
%%sql
DROP TABLE IF EXISTS chairs, student_phones, enrollments, sections,
    students, courses, professors, departments
```

## Step 1: Two tables, defined whole

In Lesson 2 a table had its columns and its keys. A whole definition gives each column a type, its first rule for a
value stored in it, and then the column's other rules. The next cell defines `departments` and `professors`, one
column a line, and prints nothing.

```python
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

Read it line by line:

- `dept_id INTEGER PRIMARY KEY`: a whole number, and the key;
- `name VARCHAR(40) NOT NULL UNIQUE`: a text of at most 40 characters; `NOT NULL` makes it required, and `UNIQUE` lets
  no two departments share one;
- in `professors`, `dept_id INTEGER NOT NULL` makes a department required, and the foreign key, on its own line after
  the columns, makes it a department of `departments`.

The next cell loads the two files.

```python
for name in ["departments", "professors"]:
    load(name)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
departments     6 rows accepted
professors      24 rows accepted
~~~
</details>

The 6 departments and the 24 professors of the files are all in the tables: no row of the files breaks a rule of
these definitions.
<!-- #endregion -->

Each rule but `NOT NULL` has a name. PostgreSQL keeps the rules in its catalog, the table `pg_constraint`, and the
next cell lists those of the two tables; `'professors'::regclass` turns the table's name into the number the catalog
knows it by.

```python
%%sql
SELECT conname, contype
FROM pg_constraint
WHERE conrelid = 'departments'::regclass OR conrelid = 'professors'::regclass
ORDER BY conname
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+-------------------------+---------+
|         conname         | contype |
+-------------------------+---------+
|   departments_name_key  |    u    |
|     departments_pkey    |    p    |
| professors_dept_id_fkey |    f    |
|     professors_pkey     |    p    |
+-------------------------+---------+
~~~
</details>

Four rules, each named by PostgreSQL from the table, the column for `UNIQUE` and a foreign key, and an ending: `_pkey`
for a primary key (`p`), `_key` for `UNIQUE` (`u`), `_fkey` for a foreign key (`f`). The four `NOT NULL` rules are
not in the list: they have no name. When the server refuses a row, its message names the rule by these names.
<!-- #endregion -->

### Your part: five rows to try

**(a)** Before you run the next cell, write in a text cell, for each statement, accepted or refused:

1. `INSERT INTO professors VALUES (125, 'Ana Rivera', NULL)`
2. `INSERT INTO professors VALUES (125, 'Ana Rivera', 70)`
3. `INSERT INTO departments VALUES (70, 'Biology', 'Life Sciences')`
4. `INSERT INTO departments VALUES (70, 'Statistics', NULL)`
5. `INSERT INTO professors VALUES (125, 'Emilio Marrero', 10)`

**(b)** Then run it. Which rule refused each refused statement, and which words of the message name it?

```python
show_error("INSERT INTO professors VALUES (125, 'Ana Rivera', NULL)")
show_error("INSERT INTO professors VALUES (125, 'Ana Rivera', 70)")
show_error("INSERT INTO departments VALUES (70, 'Biology', 'Life Sciences')")
show_error("INSERT INTO departments VALUES (70, 'Statistics', NULL)")
show_error("INSERT INTO professors VALUES (125, 'Emilio Marrero', 10)")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
null value in column "dept_id" of relation "professors" violates not-null constraint
insert or update on table "professors" violates foreign key constraint
"professors_dept_id_fkey"
duplicate key value violates unique constraint "departments_name_key"
null value in column "building" of relation "departments" violates not-null
constraint
accepted
~~~
</details>

Refused, refused, refused, refused, accepted. The first is refused by the `NOT NULL` of `dept_id`: the message names
the column and says not-null constraint, since that rule has no name. The second is refused by the foreign key
`professors_dept_id_fkey`: there is no department 70. The third is refused by `departments_name_key`: department 30
is already Biology. The fourth is refused by the `NOT NULL` of `building`. The fifth is accepted.
<!-- #endregion -->

**(c)** Lesson 4 drew `DEPARTMENT ||..o{ PROFESSOR`. Which mark of that line does the first refusal hold, that Lesson
4's keys did not?

<!-- #region -->
<details><summary>Answer</summary>

The inner bar beside DEPARTMENT, the minimum of its "exactly one": each professor has a department. With the keys
alone, a foreign key on a column that may be `NULL`, a professor with no department was accepted; `NOT NULL` on
`dept_id` refuses him.
</details>
<!-- #endregion -->

**(d)** Is there an Emilio Marrero in `professors` already? Complete the query and run it. Why was the fifth statement
accepted?

```python
# %%sql
# SELECT * FROM professors WHERE ____
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT * FROM professors WHERE name = 'Emilio Marrero'
~~~

~~~text
+--------+----------------+---------+
| emp_id |      name      | dept_id |
+--------+----------------+---------+
|  101   | Emilio Marrero |    10   |
+--------+----------------+---------+
~~~

Yes: professor 101, of department 10. The fifth row was accepted because its key, 125, was new, and no rule makes a
professor's name unique: two professors may have the same name.
</details>
<!-- #endregion -->

## Step 2: Your definitions

The university's rules for three more tables, in words:

| Table | Column | Its rules |
|---|---|---|
| `courses` | `course_code` | at most 8 characters; the key |
| | `title` | at most 60 characters; required |
| | `credits` | a whole number from 1 to 6; required |
| | `prereq_code` | a course of `courses`, never the course itself (the rule `not_its_own_prereq`); may be missing |
| `students` | `student_id` | a whole number; the key |
| | `name` | at most 60 characters; required |
| | `email` | at most 60 characters; no two students share one; may be missing |
| | `dob` | a date; required |
| `sections` | `section_id` | a whole number; the key |
| | `course_code` | a course of `courses`; required |
| | `term` | 7 characters at most, as `2026-08`; required |
| | `emp_id` | a professor of `professors`; may be missing, and becomes missing if the professor is deleted |
| | `capacity` | the seats: a whole number over 0; required |

The types of this lesson are `INTEGER` (a whole number), `NUMERIC(p, s)` (a number of `p` digits, `s` of them after
the point), `VARCHAR(n)` (a text of at most `n` characters), `DATE` and `BOOLEAN`; `TEXT` is a text of any length.
A rule of one column goes on its line; a foreign key, and a `CHECK` of several columns, go on lines after the columns.

**(a)** Write the three definitions: uncomment the cell, complete it and run it. Its first line drops the three tables
if an earlier try made them.

```python
# %%sql
# DROP TABLE IF EXISTS sections, students, courses;
# CREATE TABLE courses (
#     course_code VARCHAR(8) PRIMARY KEY,
#     title       ____,
#     credits     ____,
#     prereq_code VARCHAR(8),
#     FOREIGN KEY (prereq_code) REFERENCES ____,
#     CONSTRAINT not_its_own_prereq CHECK (____)
# );
# CREATE TABLE students (
#     ____
# );
# CREATE TABLE sections (
#     ____
# )
```

**Before going on,** run the next cell, whatever yours did: it drops your three tables and defines them as the rest
of the lab needs them, so it is also a solution of (a). Compare it with yours. The foreign key of `prereq_code`
points to `courses` itself; the `CHECK` of two columns has the name the rules give it; `ON DELETE SET NULL` goes after
its `REFERENCES` (Step 3). The cell prints nothing.

```python
%%sql
DROP TABLE IF EXISTS sections, students, courses;
CREATE TABLE courses (
    course_code VARCHAR(8) PRIMARY KEY,
    title       VARCHAR(60) NOT NULL,
    credits     INTEGER NOT NULL CHECK (credits >= 1 AND credits <= 6),
    prereq_code VARCHAR(8),
    FOREIGN KEY (prereq_code) REFERENCES courses (course_code),
    CONSTRAINT not_its_own_prereq CHECK (prereq_code <> course_code)
);
CREATE TABLE students (
    student_id INTEGER PRIMARY KEY,
    name       VARCHAR(60) NOT NULL,
    email      VARCHAR(60) UNIQUE,
    dob        DATE NOT NULL
);
CREATE TABLE sections (
    section_id  INTEGER PRIMARY KEY,
    course_code VARCHAR(8) NOT NULL,
    term        VARCHAR(7) NOT NULL,
    emp_id      INTEGER,
    capacity    INTEGER NOT NULL CHECK (capacity > 0),
    FOREIGN KEY (course_code) REFERENCES courses (course_code),
    FOREIGN KEY (emp_id) REFERENCES professors (emp_id) ON DELETE SET NULL
)
```

```python
for name in ["courses", "students", "sections"]:
    load(name)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
courses         24 rows accepted
students        300 rows accepted
sections        90 rows accepted
~~~
</details>

All the rows of the three files are accepted: each section's course and professor exist, and each course's
prerequisite is another course of the file.
<!-- #endregion -->

A type does more than accept or refuse: it may change a value given to it. `CAST(x AS type)` converts a number as a
column of that type does when it stores it.

```python
%%sql
SELECT CAST(3.5 AS INTEGER) AS a, CAST(2.5 AS INTEGER) AS b,
       CAST(-2.5 AS INTEGER) AS c, CAST(4.999 AS NUMERIC(5, 2)) AS d,
       CAST(12.345 AS NUMERIC(6, 2)) AS e
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+---+---+----+------+-------+
| a | b | c  |  d   |   e   |
+---+---+----+------+-------+
| 4 | 3 | -3 | 5.00 | 12.35 |
+---+---+----+------+-------+
~~~
</details>

An `INTEGER` rounds a number to the nearest whole number, and a half away from zero: 3.5 becomes 4, 2.5 becomes 3 and
-2.5 becomes -3. A `NUMERIC(5, 2)` keeps two digits after the point, rounded the same way: 4.999 becomes 5.00 and
12.345 becomes 12.35.
<!-- #endregion -->

### Your part: eight statements

**(b)** Before you run the next cell, write for each of its eight statements, in order, accepted or refused, and by
which rule.

```python
show_error("INSERT INTO courses VALUES ('MATH4101', 'Topology', 3, 'MATH4101')")
show_error("INSERT INTO courses VALUES ('MATH4101', 'Topology', 3.5, 'MATH3101')")
show_error("INSERT INTO students VALUES (1301, 'Lucia Ortiz', NULL, '2006-02-30')")
show_error("INSERT INTO students VALUES "
           "(1301, 'Lucia Ortiz', 'ana.rivera@campus.example', '2006-02-14')")
show_error("INSERT INTO students VALUES (1301, 'Lucia Ortiz', NULL, '2006-02-14')")
show_error("INSERT INTO sections VALUES (91, 'COMP2101', '2026-08', NULL, 0)")
show_error("INSERT INTO courses VALUES ('DATA2101', 'Data Wrangling', 3, 'DATA1101'), "
           "('DATA1101', 'Data Basics', 3, NULL)")
show_error("INSERT INTO courses VALUES ('DATA2101', 'Data Wrangling', 3, 'DATA1101')")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
new row for relation "courses" violates check constraint "not_its_own_prereq"
accepted
date/time field value out of range: "2006-02-30"
duplicate key value violates unique constraint "students_email_key"
accepted
new row for relation "sections" violates check constraint "sections_capacity_check"
accepted
insert or update on table "courses" violates foreign key constraint
"courses_prereq_code_fkey"
~~~
</details>

1. Refused by `not_its_own_prereq`: Topology would require itself.
2. Accepted: 3.5 is a number, and the type stores it as a whole number.
3. Refused by the type `DATE`: date/time field value out of range, for there is no 30 February.
4. Refused by `students_email_key`: Ana Rivera, student 1025, has that e-mail.
5. Accepted: an e-mail may be missing.
6. Refused by `sections_capacity_check`: 0 seats is not over 0.
7. Accepted: the foreign key is checked once the whole statement has run, and by then DATA1101 is there.
8. Refused by `courses_prereq_code_fkey`: alone, it points to a course that does not exist.
<!-- #endregion -->

**(c)** What credits would Topology, the second statement, have had?

<!-- #region -->
<details><summary>Answer</summary>

4: the column `credits` is an `INTEGER`, which rounds 3.5 to 4, as `CAST(3.5 AS INTEGER)` showed. The row is not in
the table: `show_error` undid it.
</details>
<!-- #endregion -->

**(d)** Fourth and fifth statements: `UNIQUE` refused a shared e-mail and accepted a missing one. Count the students
and their different e-mails, then the students with no e-mail. Why does `UNIQUE` let missing e-mails through?

```python
# %%sql
# SELECT COUNT(*) AS n, COUNT(DISTINCT ____) AS emails FROM students
```

```python
# %%sql
# SELECT COUNT(*) AS n FROM students WHERE ____
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT COUNT(*) AS n, COUNT(DISTINCT email) AS emails FROM students
~~~

~~~text
+-----+--------+
|  n  | emails |
+-----+--------+
| 300 |  291   |
+-----+--------+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n FROM students WHERE email IS NULL
~~~

~~~text
+---+
| n |
+---+
| 9 |
+---+
~~~

300 students, 291 different e-mails and 9 students with none: 291 and 9 make 300, so the 291 e-mails given are each
one student's. `COUNT(DISTINCT email)` leaves out `NULL`. `UNIQUE` compares the values given, and a `NULL` is no value:
for `UNIQUE`, PostgreSQL counts no two `NULL`s as equal, so the nine missing e-mails break no rule.
</details>
<!-- #endregion -->

## Step 3: Deleting rows that others point to

An enrollment points to its student and its section, a telephone to its student. A foreign key also decides what
deleting the row it points to does:

- With nothing said, the deletion is refused while a row points to it.
- With `ON DELETE CASCADE`, the rows that point to it are deleted with it.
- With `ON DELETE SET NULL`, their column becomes `NULL`.

In the next cell a telephone has `CASCADE`: it means nothing once its student is gone. An enrollment keeps the
default: it holds a grade, which no deletion of a student or a section should erase. The cell prints nothing.

```python
%%sql
CREATE TABLE enrollments (
    student_id  INTEGER,
    section_id  INTEGER,
    enrolled_on DATE NOT NULL,
    grade       VARCHAR(1) CHECK (grade IN ('A', 'B', 'C', 'D', 'F')),
    PRIMARY KEY (student_id, section_id),
    FOREIGN KEY (student_id) REFERENCES students (student_id),
    FOREIGN KEY (section_id) REFERENCES sections (section_id)
);
CREATE TABLE student_phones (
    student_id   INTEGER,
    phone_number VARCHAR(12),
    phone_type   VARCHAR(6) NOT NULL CHECK (phone_type IN ('home', 'mobile')),
    PRIMARY KEY (student_id, phone_number),
    FOREIGN KEY (student_id) REFERENCES students (student_id) ON DELETE CASCADE
)
```

```python
for name in ["enrollments", "student_phones"]:
    load(name)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
enrollments     1388 rows accepted
student_phones  149 rows accepted
~~~
</details>

The seven tables are full. Step 2's *Before going on* cell would now be refused: its `DROP TABLE` would drop
`students` and `sections`, which `enrollments` points to. To run the lab again, start from the last cell of Setup.
<!-- #endregion -->

The next cell adds a student, Lucia Ortiz, with two telephones, deletes the student, and counts her telephones. You
read `INSERT` and `DELETE` here; you write them in Lesson 8.

```python
%%sql
INSERT INTO students VALUES
    (1301, 'Lucia Ortiz', 'lucia.ortiz@campus.example', '2006-02-14');
INSERT INTO student_phones VALUES
    (1301, '787-555-0301', 'mobile'), (1301, '939-555-0302', 'home');
DELETE FROM students WHERE student_id = 1301;
SELECT COUNT(*) AS n FROM student_phones WHERE student_id = 1301
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~
</details>

The deletion of the student was accepted, and her two telephones went with it: she had 2, and 0 are left. The
foreign key of `student_phones`, with `ON DELETE CASCADE`, deleted the rows that pointed to her.
<!-- #endregion -->

### Your part: three deletions

**(a)** Count the enrollments and the telephones of student 1025, then of student 1186; then the sections of
HIST3101 and the courses that have it as their prerequisite. Change the table and the number in the cell, and run it
once for each count.

```python
# %%sql
# SELECT COUNT(*) AS n FROM ____ WHERE student_id = ____
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT COUNT(*) AS n FROM enrollments WHERE student_id = 1025
~~~

~~~text
+---+
| n |
+---+
| 4 |
+---+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n FROM student_phones WHERE student_id = 1025
~~~

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n FROM enrollments WHERE student_id = 1186
~~~

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n FROM student_phones WHERE student_id = 1186
~~~

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n FROM sections WHERE course_code = 'HIST3101'
~~~

~~~text
+---+
| n |
+---+
| 4 |
+---+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n FROM courses WHERE prereq_code = 'HIST3101'
~~~

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~
</details>

Student 1025 has 4 enrollments and 0 telephones; student 1186 has 0 enrollments and 0 telephones; HIST3101 has 4
sections, and no course requires it.
<!-- #endregion -->

Then write, for each of these deletions, accepted or refused, and by which rule, and run the cell:

1. `DELETE FROM students WHERE student_id = 1025`
2. `DELETE FROM courses WHERE course_code = 'HIST3101'`
3. `DELETE FROM students WHERE student_id = 1186`

```python
show_error("DELETE FROM students WHERE student_id = 1025")
show_error("DELETE FROM courses WHERE course_code = 'HIST3101'")
show_error("DELETE FROM students WHERE student_id = 1186")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
update or delete on table "students" violates foreign key constraint
"enrollments_student_id_fkey" on table "enrollments"
update or delete on table "courses" violates foreign key constraint
"sections_course_code_fkey" on table "sections"
accepted
~~~
</details>

Refused, refused, accepted. Student 1025 is refused by `enrollments_student_id_fkey`: four enrollments point to the
student, and that foreign key keeps the default. HIST3101 is refused by `sections_course_code_fkey`: four sections
point to it. Student 1186 is accepted: no enrollment and no telephone point to the student.
<!-- #endregion -->

**(b)** Count the sections that have no professor. Run your count once now and once after the next cell.

```python
# %%sql
# SELECT COUNT(*) AS n FROM sections WHERE ____
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT COUNT(*) AS n FROM sections WHERE emp_id IS NULL
~~~

~~~text
+---+
| n |
+---+
| 4 |
+---+
~~~
</details>
<!-- #endregion -->

The next cell deletes professor 108, who teaches section 83, and shows that section. `NULL` shows as `None`.

```python
%%sql
DELETE FROM professors WHERE emp_id = 108;
SELECT section_id, course_code, term, emp_id FROM sections WHERE section_id = 83
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+-------------+---------+--------+
| section_id | course_code |   term  | emp_id |
+------------+-------------+---------+--------+
|     83     |   MATH3101  | 2026-08 |  None  |
+------------+-------------+---------+--------+
~~~
</details>

The deletion was accepted, and `ON DELETE SET NULL` set the professor of section 83 to `NULL`: the section stays,
with no professor. `professors` now has 23 rows.
<!-- #endregion -->

<!-- #region -->
<details><summary>Your count, run again</summary>

~~~python
%%sql
SELECT COUNT(*) AS n FROM sections WHERE emp_id IS NULL
~~~

~~~text
+---+
| n |
+---+
| 5 |
+---+
~~~
</details>

4 sections had no professor before the deletion, and 5 after: section 83 is the one added.
<!-- #endregion -->

**(c)** Which `ON DELETE` should `enrollments.section_id` have, and why?

<!-- #region -->
<details><summary>Answer</summary>

The default, which refuses to delete a section that has enrollments. With `CASCADE`, deleting a section would erase
its students' enrollments and their grades.
</details>
<!-- #endregion -->

## Step 4: Changing tables that have rows

`ALTER TABLE` changes the definition of a table that may have rows: it adds or drops a column or a rule. PostgreSQL
checks a new rule against every row the table has, and refuses it when a row breaks it. The next cell adds to
`students` a column `status`, required, with the default `'active'`, and counts the students by status.

```python
%%sql
ALTER TABLE students ADD COLUMN status VARCHAR(10) NOT NULL DEFAULT 'active';
SELECT status, COUNT(*) AS n FROM students GROUP BY status
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+--------+-----+
| status |  n  |
+--------+-----+
| active | 300 |
+--------+-----+
~~~
</details>

Each of the 300 students got the default, `'active'`, so the new column keeps its `NOT NULL`. Without a default the
300 rows would have no status, and the change would be refused.
<!-- #endregion -->

### Your part: seven changes

**(a)** Write for each change, tried alone, accepted or refused, and by which rule; then run the cell.

1. `ALTER TABLE students ALTER COLUMN email SET NOT NULL`
2. `ALTER TABLE sections ADD CHECK (capacity >= 16)`
3. `ALTER TABLE sections ADD CHECK (capacity <= 30)`
4. `ALTER TABLE enrollments ADD CHECK (grade IS NOT NULL)`
5. `ALTER TABLE courses DROP CONSTRAINT not_its_own_prereq`
6. `DROP TABLE students`
7. `DROP TABLE student_phones`

```python
show_error("ALTER TABLE students ALTER COLUMN email SET NOT NULL")
show_error("ALTER TABLE sections ADD CHECK (capacity >= 16)")
show_error("ALTER TABLE sections ADD CHECK (capacity <= 30)")
show_error("ALTER TABLE enrollments ADD CHECK (grade IS NOT NULL)")
show_error("ALTER TABLE courses DROP CONSTRAINT not_its_own_prereq")
show_error("DROP TABLE students")
show_error("DROP TABLE student_phones")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
column "email" of relation "students" contains null values
check constraint "sections_capacity_check1" of relation "sections" is violated by
some row
accepted
check constraint "enrollments_grade_check1" of relation "enrollments" is violated by
some row
accepted
cannot drop table students because other objects depend on it
accepted
~~~
</details>

1. Refused: some e-mails are `NULL`.
2. Refused by the new rule, which PostgreSQL named `sections_capacity_check1`, as `sections_capacity_check` is taken:
   some section has fewer than 16 seats.
3. Accepted: no section has more than 30 seats.
4. Refused by `enrollments_grade_check1`: some enrollments have no grade.
5. Accepted: dropping a rule leaves every row as it was.
6. Refused: other objects depend on `students`.
7. Accepted.

`show_error` undid each change, the accepted ones too: the tables are as they were.
<!-- #endregion -->

**(b)** Find the rows behind the refusals: the students with no e-mail; the sections under 16 seats (their
`section_id`, `term` and `capacity`); the enrollments of each term, then those with no grade, by term. An enrollment's
term is its section's.

```python
# %%sql
# SELECT COUNT(*) AS n FROM students WHERE ____
```

```python
# %%sql
# SELECT section_id, term, capacity FROM sections
# WHERE ____
# ORDER BY section_id
```

```python
# %%sql
# SELECT sections.term, COUNT(*) AS n
# FROM enrollments
# JOIN sections ON ____ = ____
# GROUP BY sections.term
# ORDER BY sections.term
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT COUNT(*) AS n FROM students WHERE email IS NULL
~~~

~~~text
+---+
| n |
+---+
| 9 |
+---+
~~~

~~~python
%%sql
SELECT section_id, term, capacity FROM sections
WHERE capacity < 16
ORDER BY section_id
~~~

~~~text
+------------+---------+----------+
| section_id |   term  | capacity |
+------------+---------+----------+
|     74     | 2026-08 |    13    |
+------------+---------+----------+
~~~

~~~python
%%sql
SELECT sections.term, COUNT(*) AS n
FROM enrollments
JOIN sections ON enrollments.section_id = sections.section_id
GROUP BY sections.term
ORDER BY sections.term
~~~

~~~text
+---------+-----+
|   term  |  n  |
+---------+-----+
| 2025-08 | 499 |
| 2026-01 | 458 |
| 2026-08 | 431 |
+---------+-----+
~~~

~~~python
%%sql
SELECT sections.term, COUNT(*) AS n
FROM enrollments
JOIN sections ON enrollments.section_id = sections.section_id
WHERE enrollments.grade IS NULL
GROUP BY sections.term
ORDER BY sections.term
~~~

~~~text
+---------+-----+
|   term  |  n  |
+---------+-----+
| 2026-08 | 431 |
+---------+-----+
~~~
</details>

9 students have no e-mail. One section has under 16 seats: section 74, of 2026-08, with 13. The 431 enrollments with
no grade are all of 2026-08, and so are all 431 of that term: no enrollment of 2026-08 has a grade yet, and every
enrollment of the two earlier terms has one.
<!-- #endregion -->

**(c)** The registrar wants an e-mail for each student. What must happen before the first change is accepted?

**(d)** The third change was accepted. Find the largest capacity with `SELECT MAX(capacity) FROM sections`. Is 30 the
right limit?

**(e)** Why is `DROP TABLE students` refused, and `DROP TABLE student_phones` accepted?

<!-- #region -->
<details><summary>Answers</summary>

**(c)** The nine students with no e-mail must each get one first (changing rows is Lesson 8's); until then the change
is refused. Or the registrar gives up the rule.

**(d)** The rows do not say: `SELECT MAX(capacity) FROM sections` gives 30, today's largest section, so a limit of
30 breaks no row today. Whether a section may have 35 seats is the university's rule to decide, not the data's.

~~~python
%%sql
SELECT MAX(capacity) FROM sections
~~~

~~~text
+-----+
| max |
+-----+
|  30 |
+-----+
~~~

**(e)** Two tables point to `students`, `enrollments` and `student_phones`, so dropping it is refused; no table
points to `student_phones`.
</details>
<!-- #endregion -->

## Your Turn

Three exercises. Write each answer first, in a code cell or a text cell; then open the solution.

### Exercise 1: The last seat

The university's rule: a section never has more enrollments than seats. Section 73 is COMP3101 in 2026-08.

**(a)** Find its capacity and the number of its enrollments.

**(b)** Predict, then try with `show_error` a 17th enrollment, and the rule as a `CHECK`:

~~~
INSERT INTO enrollments VALUES (1186, 73, '2026-08-01', NULL)
ALTER TABLE sections ADD CHECK (capacity >= (SELECT COUNT(*) FROM enrollments
    WHERE enrollments.section_id = sections.section_id))
~~~

**(c)** Which rows of which tables does the rule read? Can a constraint of this lesson state it?

**(d)** Who must hold the rule, then, and when?

```python
# TODO: (a) two queries, (b) two calls of show_error
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT section_id, course_code, term, capacity FROM sections WHERE section_id = 73
~~~

~~~text
+------------+-------------+---------+----------+
| section_id | course_code |   term  | capacity |
+------------+-------------+---------+----------+
|     73     |   COMP3101  | 2026-08 |    16    |
+------------+-------------+---------+----------+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n FROM enrollments WHERE section_id = 73
~~~

~~~text
+----+
| n  |
+----+
| 16 |
+----+
~~~

~~~python
show_error("INSERT INTO enrollments VALUES (1186, 73, '2026-08-01', NULL)")
show_error("ALTER TABLE sections ADD CHECK (capacity >= (SELECT COUNT(*) "
           "FROM enrollments WHERE enrollments.section_id = sections.section_id))")
~~~

~~~text
accepted
cannot use subquery in check constraint
~~~

**(a)** 16 seats and 16 enrollments: the section is full. **(b)** The 17th enrollment is accepted: no rule of the
definitions counts enrollments. The `CHECK` is refused: cannot use subquery in check constraint.

**(c)** The rule compares `sections.capacity` with the count of the section's rows in `enrollments`: it counts rows
of another table. A constraint of this lesson looks at one row, at a column's values across its table, each at most
once, or at the row a foreign key points to; none counts rows past one, so none can state it.

**(d)** The program that enrolls students, at each enrollment: it counts the section's enrollments and inserts the new
one as one transaction, so that no other enrollment comes in between (Lesson 8).
</details>
<!-- #endregion -->

### Exercise 2: Who chairs a department

Lesson 4 drew `PROFESSOR |o..o| DEPARTMENT : chairs`, and gave it a table of its own, `chairs(dept_id, emp_id)`.

**(a)** Define `chairs` in a `%%sql` cell: a department has at most one chair, a professor chairs at most one
department, and a row always names a professor; both columns point to their tables.

```python
# TODO: CREATE TABLE chairs (...)
```

**Before going on,** run the next cell, whatever yours did: it drops your table, defines `chairs` again, one solution
of (a), and inserts Lesson 4's five rows. Exercise 3 needs its rules' names.

```python
%%sql
DROP TABLE IF EXISTS chairs;
CREATE TABLE chairs (
    dept_id INTEGER PRIMARY KEY,
    emp_id  INTEGER NOT NULL UNIQUE,
    FOREIGN KEY (dept_id) REFERENCES departments (dept_id),
    FOREIGN KEY (emp_id) REFERENCES professors (emp_id)
);
INSERT INTO chairs VALUES (10, 101), (20, 102), (30, 103), (40, 104), (50, 105);
SELECT COUNT(*) AS n FROM chairs
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+---+
| n |
+---+
| 5 |
+---+
~~~
</details>
<!-- #endregion -->

**(b)** Predict each of these, then run the cell:

1. `INSERT INTO chairs VALUES (10, 106)`
2. `INSERT INTO chairs VALUES (60, 101)`
3. `INSERT INTO chairs VALUES (60, 130)`
4. `INSERT INTO chairs VALUES (60, NULL)`
5. `INSERT INTO chairs VALUES (60, 106)`

```python
show_error("INSERT INTO chairs VALUES (10, 106)")
show_error("INSERT INTO chairs VALUES (60, 101)")
show_error("INSERT INTO chairs VALUES (60, 130)")
show_error("INSERT INTO chairs VALUES (60, NULL)")
show_error("INSERT INTO chairs VALUES (60, 106)")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
duplicate key value violates unique constraint "chairs_pkey"
duplicate key value violates unique constraint "chairs_emp_id_key"
insert or update on table "chairs" violates foreign key constraint
"chairs_emp_id_fkey"
null value in column "emp_id" of relation "chairs" violates not-null constraint
accepted
~~~
</details>

Refused by `chairs_pkey` (department 10 has a chair), by `chairs_emp_id_key` (professor 101 chairs department 10), by
`chairs_emp_id_fkey` (there is no professor 130), by the `NOT NULL` of `emp_id`; the fifth is accepted.
<!-- #endregion -->

**(c)** Which marks of `PROFESSOR |o..o| DEPARTMENT` does each rule hold?

**(d)** Would `ON DELETE SET NULL` suit `chairs.emp_id`?

<!-- #region -->
<details><summary>Answers</summary>

**(c)** The key `dept_id`: at most one chair for a department, the bar beside PROFESSOR. `UNIQUE` on `emp_id`: at
most one department for a professor, the bar beside DEPARTMENT. The foreign keys: the department and the professor of
a row exist. The two `o`s, a department with no chair and a professor who chairs nothing, need no rule: they are what
a missing row means.

**(d)** No. Deleting a professor who chairs a department would be refused: `SET NULL` would put `NULL` in `emp_id`,
which is `NOT NULL`. `ON DELETE CASCADE`, which deletes the chair's row, or the default, which refuses the deletion
while the row is there, suits it.
</details>
<!-- #endregion -->

### Exercise 3: Dropping a table

**(a)** Predict, then try `show_error("DROP TABLE departments")`. Then run the cell after the solution, which drops
`departments` with `CASCADE`, and say what remains of `professors` and `chairs`: their rows (count them) and their
rules.

**(b)** Try with `show_error` the second statement of Step 1, a professor of department 70:

~~~
INSERT INTO professors VALUES (125, 'Ana Rivera', 70)
~~~

**(c)** Run Step 1's `CREATE TABLE departments` again, that table only, then `load("departments")`, and write in a
`%%sql` cell the `ALTER TABLE` that gives `professors` its foreign key back.

```python
# TODO: (a) show_error
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
show_error("DROP TABLE departments")
~~~

~~~text
cannot drop table departments because other objects depend on it
~~~

Refused: `professors` and `chairs` point to `departments`.
</details>
<!-- #endregion -->

```python
%%sql
DROP TABLE departments CASCADE;
SELECT conname FROM pg_constraint
WHERE conrelid = 'professors'::regclass OR conrelid = 'chairs'::regclass
ORDER BY conname
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+--------------------+
|      conname       |
+--------------------+
| chairs_emp_id_fkey |
| chairs_emp_id_key  |
|    chairs_pkey     |
|  professors_pkey   |
+--------------------+
~~~
</details>
<!-- #endregion -->

```python
# TODO: (a) count the rows; (b) show_error; (c) CREATE TABLE, load, ALTER TABLE
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
%%sql
SELECT COUNT(*) AS n FROM professors
~~~

~~~text
+----+
| n  |
+----+
| 23 |
+----+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n FROM chairs
~~~

~~~text
+---+
| n |
+---+
| 5 |
+---+
~~~

**(a)** `CASCADE` dropped `departments` and the two foreign keys that pointed to it, `professors_dept_id_fkey` and
`chairs_dept_id_fkey`, and nothing else: `professors` keeps its 23 rows (24, less Step 3's professor 108) and `chairs`
its 5, with their other rules.

~~~python
show_error("INSERT INTO professors VALUES (125, 'Ana Rivera', 70)")
~~~

~~~text
accepted
~~~

**(b)** Accepted: with its foreign key gone, `professors.dept_id` may name a department that does not exist.

~~~python
%%sql
CREATE TABLE departments (
    dept_id  INTEGER PRIMARY KEY,
    name     VARCHAR(40) NOT NULL UNIQUE,
    building VARCHAR(40) NOT NULL
)
~~~

~~~python
load("departments")
~~~

~~~text
departments     6 rows accepted
~~~

~~~python
%%sql
ALTER TABLE professors ADD FOREIGN KEY (dept_id) REFERENCES departments (dept_id)
~~~

**(c)** The `%%sql` cells print nothing. The `ALTER TABLE` is accepted: each of the 23 professors names one of the 6
departments loaded again. `chairs` gets its foreign key to `departments` back the same way.
</details>
<!-- #endregion -->

## Summary

- PostgreSQL is a server: its tables live outside the notebook, and the notebook is one of its clients.
- A definition gives each column a type, its first rule, and then its constraints: `PRIMARY KEY`, `NOT NULL`,
  `UNIQUE`, `CHECK`, `DEFAULT`, and foreign keys. The server checks them at each change and refuses a row that breaks
  one, naming the rule, or for `NOT NULL` its column; each rule but `NOT NULL` has a name.
- A type may convert a value: an `INTEGER` rounds 3.5 to 4.
- A foreign key decides what deleting the row it points to does: refused by default, `ON DELETE CASCADE`, or
  `ON DELETE SET NULL`.
- `ALTER TABLE` adds or drops a column or a rule on a table that has rows; a new rule that a row breaks is refused.
  `DROP TABLE` is refused while other tables point to the table; `CASCADE` drops their foreign keys with it.
- A rule that counts rows of another table, as the last seat of a section, is no constraint of this lesson: the program
  that enrolls holds it. Lesson 8 writes `INSERT`, `UPDATE` and `DELETE`, and the transaction that holds the last seat.
