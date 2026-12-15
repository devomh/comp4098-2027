---
title: "Lab: Entity-Relationship Modeling: Entities, Relationships and Cardinality"
unit: "I"
lesson: 3
type: lab
tags: [entity-relationship model, entity, attribute, relationship, cardinality, participation, "crow's foot", SQL, university, duckdb]
difficulty: introductory
duration: "80 mins"
---

# Lab: Entity-Relationship Modeling: Entities, Relationships and Cardinality

**Goal:** hold the registrar's rules for the university against the rows of its seven files. Each Step counts on one
table and reads one line of the diagram: which mark the rows refute, and which they cannot fix. This lab goes with the
concept page [Entity-Relationship Modeling: Entities, Relationships and Cardinality](l03_concept_er_modeling.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. Steps 1 to 3 test the rules on professors, students and sections, and the three exercises of *Your Turn* test three more of the rules. Write your answers in a text cell below each question. In class you run Setup, Step 1 and Step 2; Step 3 and *Your Turn* are for afterwards.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u01_relational/l03_lab_er_modeling.ipynb)

## Setup

The first cell installs `jupysql`, which lets a cell hold SQL. Run it once in each session.

```python
%pip install -q jupysql==0.11.1
```

The second cell brings the tools and opens a DuckDB database, `con`. It prints nothing.

```python
%%capture
from pathlib import Path

import duckdb
import requests

con = duckdb.connect()          # a database in memory: it ends with the session
%load_ext sql
%config SqlMagic.feedback = 0
%config SqlMagic.displaycon = False
%sql con --alias uni
```

The third cell brings the course's helper `er_diagram`, which draws lines of a diagram as the concept page draws them.
It prints nothing.

```python
import sys

HELPER = Path("../lib/er_lines.py")      # the course's copy
if not HELPER.exists():                   # on Colab: from the course's site
    reply = requests.get("https://raw.githubusercontent.com/devomh/comp4098-2027/main/lib/er_lines.py", timeout=60)
    reply.raise_for_status()
    HELPER = Path("er_lines.py")
    HELPER.write_bytes(reply.content)
sys.path.insert(0, str(HELPER.parent))
from er_lines import er_diagram
```

A line is written as Mermaid writes it, `LEFT <marks>..<marks> RIGHT : verb`, and the verb is read from the left box to
the right one. The marks beside a box count that box's entities, for one entity of the box at the other end: the inner
mark is the minimum (at least), the outer one the maximum (at most).

- Beside the left box: `|o` zero or one, `||` exactly one, `}o` zero or more, `}|` one or more.
- Beside the right box: `o|` zero or one, `||` exactly one, `o{` zero or more, `|{` one or more.

`..` is a relationship, drawn dashed. If a mark is not one of these, `er_diagram` stops the cell, and its message lists
the marks it accepts.

The fourth cell reads the seven files of Lesson 2, and makes each one a table with the file's name.

```python
FOLDER = Path("data/university")
URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u01_relational/data/university"
TABLES = ["departments", "professors", "courses", "students",
          "sections", "enrollments", "student_phones"]

for name in TABLES:
    path = FOLDER / f"{name}.csv"
    if not path.exists():                # on Colab: from the course's site
        reply = requests.get(f"{URL}/{name}.csv", timeout=60)
        reply.raise_for_status()
        path = Path("/tmp") / f"{name}.csv"
        path.write_bytes(reply.content)
    con.read_csv(str(path)).create(name)
    print(f"{name:15}", con.sql(f"SELECT COUNT(*) FROM {name}").fetchone()[0], "rows")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
departments     6 rows
professors      24 rows
courses         24 rows
students        300 rows
sections        90 rows
enrollments     1388 rows
student_phones  149 rows
~~~
</details>

These are the same seven files as in Lesson 2, and here no key is declared on them. Keep these counts: the Steps
subtract from them.

**The registrar's rules.** The university describes what it keeps in six rules:

- **(R1)** A department employs any number of professors, also none (a new one); each professor belongs to exactly one
  department.
- **(R2)** A department is chaired by one of the professors, and has no chair while it has no professors; a professor
  chairs at most one.
- **(R3)** A course is offered in any number of sections, also none; a section is of exactly one course, in one term,
  has a capacity, and is taught by at most one professor, who may not be assigned yet; a professor teaches any number
  of sections, also none.
- **(R4)** A student enrolls in any number of sections, also none; a section has any number of students up to its
  capacity, also none (when it opens); an enrollment has its date and, after the term, a grade.
- **(R5)** A course requires at most one other course.
- **(R6)** The university keeps each student's name, e-mail, date of birth and telephones (a number and its type).

R2 is not in the files: the model holds what the tables do not yet. The whole diagram is in
[section 2 of the concept page](l03_concept_er_modeling.qmd); each Step below tests some of these rules against the rows.

**What the subtractions rest on.** Step 3 of Lesson 2 loaded these rows under declared keys and four references
(sections to courses and professors, enrollments to students and sections), and the database refused none. For
`prereq_code` and `dept_id` too, 0 values point to no row (a query over two tables, Lesson 5). So when a Step subtracts
"different ids in one table" from "rows in another", the difference counts entities with no partner.
<!-- #endregion -->

## Step 1: Professors and sections

R3 gives the line `PROFESSOR |o..o{ SECTION : teaches`. Ask both ways. For one professor: at least how many sections,
and at most how many? For one section: at least how many professors, and at most how many? If the rows are right, they
can refute "at most one" or a mandatory participation; they can never prove either.

First, the professors with the most sections, ties broken by `emp_id`.

```python
%%sql
SELECT emp_id, COUNT(*) AS n
FROM sections
GROUP BY emp_id
ORDER BY n DESC, emp_id
LIMIT 3
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+--------+----+
| emp_id | n  |
+--------+----+
|  101   | 10 |
|  122   | 8  |
|  102   | 7  |
+--------+----+
~~~
</details>

Professor 101 teaches 10 sections. A rule "a professor teaches at most one section" would be refuted by these rows; the
`{` beside SECTION, many, allows them.
<!-- #endregion -->

Now the sections, and how many different professors appear in them.

```python
%%sql
SELECT COUNT(*) AS n, COUNT(DISTINCT emp_id) AS profs
FROM sections
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+----+-------+
| n  | profs |
+----+-------+
| 90 |   20  |
+----+-------+
~~~
</details>

`COUNT(DISTINCT emp_id)` leaves out the missing values. With Setup's count, 24 - 20 = 4 professors teach no section in
the files' three terms. So "a professor must teach a section" falls: a professor's participation is optional, the `o`
of `o{` beside SECTION.
<!-- #endregion -->

And the sections with no professor.

```python
%%sql
SELECT COUNT(*) AS n
FROM sections
WHERE emp_id IS NULL
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+---+
| n |
+---+
| 4 |
+---+
~~~
</details>

Four sections have no professor yet, so "a section must have a professor" falls too: a section's participation is
optional, the `o` of `|o` beside PROFESSOR. The two counts are both 4, and that is chance: one counts professors without a section, the other
sections without a professor.

What the rows cannot fix is the `|` beside PROFESSOR, at most one. No `section_id` repeats in `sections` (Lesson 2
loaded these rows under a key on it), and each row has one `emp_id`, so these rows pass it; but these files declare no
key, and nothing in them keeps out a second row for a section, with another professor. The `|` is R3's.
<!-- #endregion -->

`er_diagram` draws the line, with the boxes and marks of the concept page.

```python
er_diagram(["PROFESSOR |o..o{ SECTION : teaches"])
```

<!-- #region -->
The marks beside SECTION, a circle and a crow's foot, answer the question asked from one professor: zero or more. The
marks beside PROFESSOR, a circle and a bar, answer it from one section: zero or one. The line is dashed: a relationship.
<!-- #endregion -->

### Your part: departments and professors

**(a)** The departments with the most professors: group `professors` by `dept_id`, largest first, ties broken by
`dept_id`, and keep one row.

```python
# %%sql
# SELECT dept_id, COUNT(*) AS n
# FROM professors
# GROUP BY ____
# ORDER BY ____
# LIMIT 1
```

How many different `dept_id` are there in `professors`, against Setup's count of departments? And how many professors
have no department?

```python
# %%sql
# SELECT ____ AS depts
# FROM professors
```

```python
# %%sql
# SELECT COUNT(*) AS n
# FROM professors
# WHERE ____
```

**(b)** Draw R1's line, `DEPARTMENT ||..o{ PROFESSOR : employs`. Which of its marks do the rows refute, and which can
they not fix?

```python
# er_diagram(["____"])
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
%%sql
SELECT dept_id, COUNT(*) AS n
FROM professors
GROUP BY dept_id
ORDER BY n DESC, dept_id
LIMIT 1
~~~

~~~text
+---------+---+
| dept_id | n |
+---------+---+
|    10   | 4 |
+---------+---+
~~~

~~~python
%%sql
SELECT COUNT(DISTINCT dept_id) AS depts
FROM professors
~~~

~~~text
+-------+
| depts |
+-------+
|   6   |
+-------+
~~~

~~~python
%%sql
SELECT COUNT(*) AS n
FROM professors
WHERE dept_id IS NULL
~~~

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~

Department 10 has 4 professors, but so do all six: without `LIMIT 1` the query shows six rows with 4 each, and
`LIMIT 1` hides the tie. The 6 different `dept_id` are Setup's 6 departments, and no professor lacks a department.

**(b)**

~~~python
er_diagram(["DEPARTMENT ||..o{ PROFESSOR : employs"])
~~~

Once run, the cell draws the line; it prints no text. None of its marks falls to the rows. The rows pass the `||` beside
DEPARTMENT: every professor has a `dept_id`, and no `emp_id` repeats in `professors`, so each professor has exactly one
department today. They cannot show the `o` beside PROFESSOR, a department's optional participation: today every
department has professors, yet a new department may start empty. Both marks are R1's.
</details>
<!-- #endregion -->

## Step 2: Students and sections

R4 gives the line `STUDENT }o..o{ SECTION : enrolls`. Each row of `enrollments` is one student in one section. First,
the students with the most enrollments, then the sections with the most, ties broken by the id.

```python
%%sql
SELECT student_id, COUNT(*) AS n
FROM enrollments
GROUP BY student_id
ORDER BY n DESC, student_id
LIMIT 3
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+---+
| student_id | n |
+------------+---+
|    1036    | 9 |
|    1034    | 8 |
|    1062    | 8 |
+------------+---+
~~~
</details>
<!-- #endregion -->

```python
%%sql
SELECT section_id, COUNT(*) AS n
FROM enrollments
GROUP BY section_id
ORDER BY n DESC, section_id
LIMIT 3
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+----+
| section_id | n  |
+------------+----+
|     22     | 24 |
|     1      | 23 |
|     53     | 22 |
+------------+----+
~~~
</details>

Student 1036 is in 9 sections, and section 22 has 24 students: many in each direction. The relationship is
many-to-many, M:N.
<!-- #endregion -->

Now, in one row: the enrollments, and how many different students and sections appear in them.

```python
%%sql
SELECT COUNT(*) AS n, COUNT(DISTINCT student_id) AS students,
       COUNT(DISTINCT section_id) AS sections
FROM enrollments
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------+----------+----------+
|  n   | students | sections |
+------+----------+----------+
| 1388 |   292    |    90    |
+------+----------+----------+
~~~
</details>

Against Setup's counts, 292 of 300 students appear: some students have no enrollment, so a student's participation is
optional. And all 90 sections appear: every section has at least one student today.
<!-- #endregion -->

### Your part: who is in no section

**(a)** How many students have no enrollment? Use the last result and Setup's count.

**(b)** The section with the fewest students, ties broken by `section_id`.

```python
# %%sql
# SELECT section_id, COUNT(*) AS n
# FROM enrollments
# GROUP BY ____
# ORDER BY ____
# LIMIT 1
```

**(c)** Every section has a student in these rows. Does that make a student mandatory for a section?

**(d)** Draw R4's line, `STUDENT }o..o{ SECTION : enrolls`. Does any of its marks fall to the rows? Whose facts are
`enrolled_on` and `grade`?

```python
# er_diagram(["____"])
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** 300 - 292 = 8 students have no enrollment.

**(b)**

~~~python
%%sql
SELECT section_id, COUNT(*) AS n
FROM enrollments
GROUP BY section_id
ORDER BY n, section_id
LIMIT 1
~~~

~~~text
+------------+---+
| section_id | n |
+------------+---+
|     75     | 6 |
+------------+---+
~~~

Section 75 has 6 students. The query sees only sections with at least one row in `enrollments`; all 90 are there, so
no section has fewer.

**(c)** No. The rows pass the rule "every section has a student", but a section opened tomorrow has none, and R4 allows
it.

**(d)**

~~~python
er_diagram(["STUDENT }o..o{ SECTION : enrolls"])
~~~

Once run, the cell draws the line; it prints no text. None of its marks falls: they allow the most, zero or more each way.
The rows refute stricter rules: "at most one" in each direction (student 1036, section 22) and "a student must be in a
section" (the 8 of (a)). The `o` beside STUDENT, a section with no student, is R4's alone: the rows show no such
section today.

`enrolled_on` and `grade` belong to the enrollment, the relationship. One student has many enrollments and one section
has many, so neither box can hold a single date or grade.
</details>
<!-- #endregion -->

## Step 3: The last seat

R3 gives each section a capacity, and R4 caps its students by it. Two sections of `2026-08`: 74 is the section of
Lesson 2 with two students named Ana Rivera, and 86 is a section of MATH3201.

```python
%%sql
SELECT section_id, course_code, term, emp_id, capacity
FROM sections
WHERE section_id = 74 OR section_id = 86
ORDER BY section_id
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+-------------+---------+--------+----------+
| section_id | course_code |   term  | emp_id | capacity |
+------------+-------------+---------+--------+----------+
|     74     |   COMP3201  | 2026-08 |  101   |    13    |
|     86     |   MATH3201  | 2026-08 |  None  |    16    |
+------------+-------------+---------+--------+----------+
~~~
</details>

`None` is how a missing value shows: section 86 has no professor yet.
<!-- #endregion -->

```python
%%sql
SELECT section_id, COUNT(*) AS taken
FROM enrollments
WHERE section_id = 74 OR section_id = 86
GROUP BY section_id
ORDER BY section_id
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
+------------+-------+
| section_id | taken |
+------------+-------+
|     74     |   12  |
|     86     |   16  |
+------------+-------+
~~~
</details>

Seats left are the capacity minus the enrollments: section 74 has 13 - 12 = 1 seat left, and section 86 has
16 - 16 = 0; as pairs (section, seats left), (74, 1) and (86, 0). No table holds this number: it is derived, computed from a column and a count whenever it is needed.
<!-- #endregion -->

`er_diagram` takes, after the lines, the attributes of each box. SECTION's box gets its key, its capacity and the derived
seats left. In the list, a name followed by `PK` is the box's key, drawn underlined, and a leading `/` marks a derived
attribute.

```python
lines = ["STUDENT }o..o{ SECTION : enrolls"]
er_diagram(lines, {"SECTION": ["section_id PK", "capacity", "/seats_left"]})
```

<!-- #region -->
In SECTION's box `section_id` is underlined, the key, and `/seats_left` is in italics, derived: the diagram says the
fact exists, not that a table stores it.
<!-- #endregion -->

### Your part: another section of MATH3201

**(a)** Section 85 is MATH3201's other section in `2026-08`. Find its capacity and its enrollments, a query each. How many
seats are left? Can a student who finds section 86 full take MATH3201 that term?

```python
# %%sql
# SELECT section_id, course_code, term, capacity
# FROM sections
# WHERE ____
```

```python
# %%sql
# SELECT COUNT(*) AS taken
# FROM enrollments
# WHERE ____
```

**(b)** A colleague proposes a column `seats_left` in `sections`. What must happen to it at each enrollment and each
withdrawal? And if one is missed?

**(c)** Where, in the last drawing, is the capacity?

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
%%sql
SELECT section_id, course_code, term, capacity
FROM sections
WHERE section_id = 85
~~~

~~~text
+------------+-------------+---------+----------+
| section_id | course_code |   term  | capacity |
+------------+-------------+---------+----------+
|     85     |   MATH3201  | 2026-08 |    30    |
+------------+-------------+---------+----------+
~~~

~~~python
%%sql
SELECT COUNT(*) AS taken
FROM enrollments
WHERE section_id = 85
~~~

~~~text
+-------+
| taken |
+-------+
|   11  |
+-------+
~~~

Capacity and enrollments are (30, 11), so 30 - 11 = 19 seats are left. Yes: a student enrolls in a section, not in a course, and section 85 has room.

**(b)** It must change with each enrollment and each withdrawal, in the same step. If one is missed, the column
disagrees with the count, and nothing says which one is right. Derive it instead.

**(c)** In SECTION's box, as an attribute. The line says only "many" students for a section; the limit is a rule beside
it, which Lessons 7 and 8 have the database enforce.
</details>
<!-- #endregion -->

## Your Turn

### Exercise 1: Courses and their sections

R3 gives the line `COURSE ||..o{ SECTION : offers`.

**(a)** Group `sections` by `course_code` and `term`, largest first, ties broken by both, and keep one row.

**(b)** How many different `course_code` are there in `sections`? With Setup's count of `courses`, how many courses are
never offered?

**(c)** How many sections have no course?

**(d)** Draw the line. Which stricter rules do (a) and (b) refute, and which marks come from R3 alone?

```python
# TODO: your query for (a)
```

```python
# TODO: your query for (b)
```

```python
# TODO: your query for (c), then draw the line for (d)
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
%%sql
SELECT course_code, term, COUNT(*) AS n
FROM sections
GROUP BY course_code, term
ORDER BY n DESC, course_code, term
LIMIT 1
~~~

~~~text
+-------------+---------+---+
| course_code |   term  | n |
+-------------+---------+---+
|   BIOL1101  | 2025-08 | 2 |
+-------------+---------+---+
~~~

BIOL1101 has 2 sections in `2025-08`: a course has several sections in one term. Other pairs also have 2, and the
ties are broken by code, then term.

**(b)**

~~~python
%%sql
SELECT COUNT(DISTINCT course_code) AS offered
FROM sections
~~~

~~~text
+---------+
| offered |
+---------+
|    22   |
+---------+
~~~

24 - 22 = 2 courses have no section in the files' three terms.

**(c)**

~~~python
%%sql
SELECT COUNT(*) AS n
FROM sections
WHERE course_code IS NULL
~~~

~~~text
+---+
| n |
+---+
| 0 |
+---+
~~~

**(d)**

~~~python
er_diagram(["COURSE ||..o{ SECTION : offers"])
~~~

The result of (a) refutes "a course has at most one section"; (b) refutes "a course must have a section": a course's
participation is optional, the `o` of `o{`. The `||` beside COURSE is R3's. The rows pass it: (c) finds no section
without a course, and no `section_id` repeats, so each section has one `course_code`; but no key keeps out a second
row for a section, with another course.
</details>
<!-- #endregion -->

### Exercise 2: A course and its prerequisite

R5 gives a line from COURSE to COURSE, a loop: `COURSE }o..o| COURSE : requires`.

**(a)** How many courses have no prerequisite, and how many different courses are the prerequisite of some course?

**(b)** The prerequisite of most courses: keep the rows `WHERE prereq_code IS NOT NULL`, group them by it, largest
first, ties broken by the code, and keep one row.

**(c)** Draw the line. Which COURSE is the prerequisite, the left one or the right one? Which marks do (a) and (b) bear
on?

**(d)** Mathematics asks that Linear Algebra require both Calculus I and Programming I. Can `courses` hold it? Draw its
line.

```python
# TODO: your queries for (a)
```

```python
# TODO: your query for (b)
```

```python
# TODO: draw the lines for (c) and (d)
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
%%sql
SELECT COUNT(*) AS n
FROM courses
WHERE prereq_code IS NULL
~~~

~~~text
+---+
| n |
+---+
| 6 |
+---+
~~~

~~~python
%%sql
SELECT COUNT(DISTINCT prereq_code) AS prereqs
FROM courses
~~~

~~~text
+---------+
| prereqs |
+---------+
|    12   |
+---------+
~~~

6 courses have no prerequisite, and 12 different courses are the prerequisite of some course.

**(b)**

~~~python
%%sql
SELECT prereq_code, COUNT(*) AS n
FROM courses
WHERE prereq_code IS NOT NULL
GROUP BY prereq_code
ORDER BY n DESC, prereq_code
LIMIT 1
~~~

~~~text
+-------------+---+
| prereq_code | n |
+-------------+---+
|   BIOL2101  | 2 |
+-------------+---+
~~~

BIOL2101 is the prerequisite of 2 courses; other codes tie with it, and the code breaks the tie.

**(c)**

~~~python
er_diagram(["COURSE }o..o| COURSE : requires"])
~~~

The right one: the verb reads from left to right, a course requires a course. (b) bears on the left end: one
prerequisite is required by two courses, so that end must allow many, and its `}` does. (a)'s courses with none agree
with the `o` of `o|`. And 24 - 12 = 12 courses are the prerequisite of no course: no course requires them, the `o` of
`}o`. The `|` of `o|`, at most one prerequisite, is R5's.

**(d)** No. With `course_code` the key, a course has one row, and its one column `prereq_code` holds one prerequisite.
The line becomes:

~~~python
er_diagram(["COURSE }o..o{ COURSE : requires"])
~~~

M:N, and the table must change (Lesson 4). The rule is the university's to choose; the rows cannot decide it.
</details>
<!-- #endregion -->

### Exercise 3: Telephones

R6 keeps each student's telephones, a number and its type, in `student_phones`.

**(a)** Group `student_phones` by `student_id`, largest first, ties broken by `student_id`, and keep one row.

**(b)** How many students have no telephone?

**(c)** The university starts to keep, for each telephone number, who pays its bill and whether it takes text
messages. What does `phone` become, and why?

```python
# TODO: your query for (a)
```

```python
# TODO: your query for (b)
```

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)**

~~~python
%%sql
SELECT student_id, COUNT(*) AS n
FROM student_phones
GROUP BY student_id
ORDER BY n DESC, student_id
LIMIT 1
~~~

~~~text
+------------+---+
| student_id | n |
+------------+---+
|    1002    | 2 |
+------------+---+
~~~

Student 1002 has 2 telephones; other students tie with it, and the id breaks the tie.

**(b)**

~~~python
%%sql
SELECT COUNT(DISTINCT student_id) AS students
FROM student_phones
~~~

~~~text
+----------+
| students |
+----------+
|   122    |
+----------+
~~~

122 of Setup's 300 students have a telephone (every `student_id` in `student_phones` is a student, as a query over two
tables shows in Lesson 5), so 300 - 122 = 178 have none.

**(c)** An entity type, PHONE. A telephone now has facts of its own, and a line to STUDENT. Until then a multivalued
attribute, `{phone (number, type)}`, was enough.
</details>
<!-- #endregion -->

## Summary

- A line of the diagram answers two questions, one from each box: at least how many, and at most how many.
- Counts on one table can refute "at most one" or a mandatory participation, if the rows are right: professor 101's 10
  sections, the 4 professors and the 4 sections without a partner, the 8 students in no section.
- They cannot fix a rule. Every section has a student today, yet a new section starts empty; one `emp_id` per row is
  not "at most one professor" without a declared key. Those marks come from the description.
- Seats left are derived: capacity minus a count, computed when needed rather than stored.
- A fact of two entities, such as a grade, belongs to their relationship; an attribute with facts of its own becomes an
  entity type.
- Lesson 4 turns the diagram into tables, and shows how a table holds an M:N line such as `enrolls`.
