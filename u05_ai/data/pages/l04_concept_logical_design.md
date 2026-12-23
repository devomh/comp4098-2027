# Lesson 4: Logical Design: From an ER Diagram to Tables and Keys

## Learning objectives

By the end of this lesson you will be able to:

- **Turn** entity types into tables: (a) a strong one into a table, its key into the primary key, a composite attribute into a column for each part, a derived one into none; (b) a multivalued attribute or a weak entity type into a table keyed by the owner's key with the value or the partial key. *(Apply)*
- **Turn** relationships into keys: (a) a 1:N, also of a type with itself, into a foreign key in the table of the many side; (b) a M:N into a junction table keyed by its two foreign keys, with the relationship's attributes; (c) a 1:1 into one foreign key on a side you choose, or into a table of its own keyed by one side. *(Apply)*
- **Write** the tables in SQL: (a) `CREATE TABLE` with primary keys of one or several columns and foreign keys, each table after those it points to; (b) predict which given rows the tables accept and which they refuse. *(Apply)*
- **Judge** a set of tables against its diagram: (a) which marks its keys hold, and which need a rule of Lesson 7 or no key can hold; (b) defend a mapping: where a foreign key goes, and when a relationship needs a table of its own. *(Evaluate)*
- **Choose** a primary key: (a) tell a surrogate key from a natural one; (b) defend the choice by whether its value is always known, whether it changes, and what points to it. *(Evaluate)*

> **Where this sits:** Lesson 3 drew the university's model: boxes, lines and marks, before any table. This lesson turns that model into tables with primary and foreign keys, and writes them in SQL.

> **Practice:** Lab --- Logical Design · · Exercises with solutions

> **In class and afterwards.** The class goes through sections 1 to 3, and the lab's Setup, Step 1 and Step 2. The lab's Step 3, its three exercises and **To read later** are for later; the common errors and the exercises are for studying on your own.

In Lesson 2 the university's tables already had keys, and a row could point to a row of another table; this lesson shows where those keys come from.

## Why this matters

**Where did the lines go?** Lesson 3 drew the university's model with five boxes and six lines:

    DEPARTMENT ||..o{ PROFESSOR : employs
    PROFESSOR |o..o{ SECTION : teaches
    COURSE ||..o{ SECTION : offers
    STUDENT }o..o{ SECTION : enrolls
    COURSE }o..o| COURSE : requires
    PROFESSOR |o..o| DEPARTMENT : chairs

The boxes hold these attributes, the key first:

- DEPARTMENT: `dept_id`, `name`, `building`;
- PROFESSOR: `emp_id`, `name`;
- COURSE: `course_code`, `title`, `credits`;
- SECTION: `section_id`, `term`, `capacity`, `/seats_left`;
- STUDENT: `student_id`, `name (first, last)`, `email`, `dob`, `/age`, `{phone (number, type)}`;

and the line `enrolls` has two attributes of its own, `enrolled_on` and `grade`.

Lesson 2's seven files hold no lines: only tables and their columns. Someone decided where each line went. The line `teaches` is the column `emp_id` of `sections`: each section names its professor. The line `enrolls` is a whole table, `enrollments`. The line `chairs` is in no file: the files cannot say who chairs a department. By the end of this lesson every line has a place:

| Line       | Where it goes                     |
|------------|-----------------------------------|
| `employs`  | the column `professors.dept_id`   |
| `teaches`  | the column `sections.emp_id`      |
| `offers`   | the column `sections.course_code` |
| `enrolls`  | a table, `enrollments`            |
| `requires` | the column `courses.prereq_code`  |
| `chairs`   | a table, `chairs`                 |

Where a line goes decides what the database can refuse. Take section 74, of COMP3201 in the term `2026-08`, taught by professor 101. The department now wants professor 122 to teach it too. `sections` has one row for each section, keyed by `section_id`, and one column for its professor: a second row for section 74 is refused. A table with one row for each pair of a section and a professor, keyed by the pair, takes the second professor without complaint.

Turning a model into tables is the **logical design**. Its result is a **schema**: each table, its columns, its primary key and its foreign keys. The tables are declared in SQL with `CREATE TABLE`. This lesson makes the design line by line, and then asks what the keys it gives can hold.

## 1. Entities become tables

Each box of the model becomes a table, and some of its attributes become tables of their own.

### An entity type becomes a table

A strong entity type becomes a table, named in the plural and in lowercase: STUDENT becomes `students`, with one row for each student. Each attribute becomes a column, named in the singular, and the entity type's key becomes the table's primary key. Two kinds of attribute need a decision. A **composite** attribute gives a column for each part, when the parts are used apart. A **derived** attribute gives no column, since it can be computed when it is needed, unless computing it is too slow (Lesson 6).

A table is written as a **schema line**: its name, then its columns in parentheses, with `PK` after each column of the primary key and `FK -> t` after a foreign key that points to the table `t`:

    students(student_id PK, name, email, dob)
    professors(emp_id PK, name, dept_id FK -> departments)

STUDENT has six attributes. Five of them go as follows:

- `student_id`, the key, becomes the primary key;
- `name (first, last)` is kept whole, as the files keep it. This is a choice: nothing here uses the first name apart from the last. A university that sorts its lists by last name would write two columns, `first_name` and `last_name`;
- `email` and `dob` become columns as they are;
- `/age` gets no column: a stored age is wrong by the student's next birthday, while `dob` gives the age on any day it is asked for.

The sixth, `{phone (number, type)}`, has several values, and is the next idea's. SECTION goes the same way: `section_id` is its primary key, and `/seats_left` gets no column, since it can be counted from `capacity` and the rows of `enrollments`.

### A fact with several values

A cell holds one value, so an attribute with several values cannot be one column. A **multivalued** attribute becomes a table of its own: each row holds the owner's key, as a foreign key, beside one value, and the two together are the primary key. When the value is composite, each part gets a column, and the part, or parts, that identify the value join the key; the other parts are plain columns.

STUDENT's `{phone (number, type)}` becomes

    student_phones(student_id PK FK -> students, phone_number PK, phone_type)

The number tells one telephone of a student from another; the type does not, since a student may have two telephones of one type. So `phone_number` joins the key and `phone_type` is a plain column. In SQL, a primary key of two columns is a line of its own after the columns (Step 2 of the lab):

``` python
%%sql
CREATE TABLE students (
    student_id INTEGER PRIMARY KEY,
    name       VARCHAR,
    email      VARCHAR,
    dob        DATE
);
CREATE TABLE student_phones (
    student_id   INTEGER,
    phone_number VARCHAR,
    phone_type   VARCHAR,
    PRIMARY KEY (student_id, phone_number),
    FOREIGN KEY (student_id) REFERENCES students (student_id)
);
DESCRIBE student_phones
```

``` text
+--------------+-------------+------+------+---------+-------+
| column_name  | column_type | null | key  | default | extra |
+--------------+-------------+------+------+---------+-------+
|  student_id  |   INTEGER   |  NO  | PRI  |   None  |  None |
| phone_number |   VARCHAR   |  NO  | PRI  |   None  |  None |
|  phone_type  |   VARCHAR   | YES  | None |   None  |  None |
+--------------+-------------+------+------+---------+-------+
```

`DESCRIBE` marks both key columns `PRI`, and shows `NO` under `null` for both: a column of a primary key refuses `NULL`. `phone_type` accepts it.

Why not two columns in `students`, `phone1` and `phone2`? A third telephone would have no column, and a search for a number would have to look in both. The table of its own also lets two students share a number. The lab counts the rows of each number:

``` python
%%sql
SELECT phone_number, COUNT(*) AS n
FROM student_phones
GROUP BY phone_number
ORDER BY n DESC, phone_number
LIMIT 3
```

``` text
+--------------+---+
| phone_number | n |
+--------------+---+
| 787-555-0135 | 2 |
| 939-555-0157 | 2 |
| 787-555-0100 | 1 |
+--------------+---+
```

Two numbers have two rows each. The key holds each pair of a student and a number at most once, so each of these numbers belongs to two students, a home telephone shared, for instance. A primary key on `phone_number` alone would refuse the second row of each; the pair accepts it.

### A weak entity and its owner's key

A weak entity type has no key among its own attributes. It becomes a table that holds its owner's key as a foreign key, and its primary key is the owner's key with the partial key. A table that points to it then needs both columns: a **foreign key of two columns**.

Lesson 3's rooms are weak: a room is known by its building and its number. Four rooms, as (building, number, seats): (Science Hall, 101, 40), (Science Hall, 102, 24), (Life Sciences, 101, 30), (Humanities, 205, 24). They become two tables:

    buildings(name PK)
    rooms(building PK FK -> buildings, number PK, seats)

with `name` and `building` of type `VARCHAR`, `number` and `seats` of type `INTEGER`. The number 101 is in two buildings, so `number` alone would refuse the second room 101; the pair `{building, number}` holds both. Now a section meets in a room. A table that says where points to `rooms` with both columns of its key:

    meetings(section_id PK FK -> sections, (building, room) FK -> rooms)

Its columns are `section_id` and `room`, of type `INTEGER`, and `building`, `VARCHAR`. The column `room` is a role name for `rooms.number`: in `meetings` the number is the room where the section meets. The three tables in SQL are in section 2.

## 2. Relationships become keys

A line is not a column, but most lines become one: a foreign key, in the right table.

### One-to-many: the key goes to the many side

In a 1:N relationship, **the many side** is the box at the end with a crow's foot. The relationship becomes a foreign key in the table of the many side, pointing to the other table's primary key, with one column for each column of that key. If the relationship has attributes of its own, they go beside it. The other way does not fit: one row of the one side would need several partners in one column, and a cell of a relation holds one value (Lesson 2).

`employs`, `DEPARTMENT ||..o{ PROFESSOR`, has its crow's foot at PROFESSOR, so `dept_id` goes in `professors`. A column in `departments` would have to hold every professor of the department at once. In the same way `teaches`, `PROFESSOR |o..o{ SECTION`, and `offers`, `COURSE ||..o{ SECTION`, give `emp_id` and `course_code` in `sections`.

The many side is read from the marks, whichever box is written first. `requires`, `COURSE }o..o| COURSE`, links COURSE with itself: a course requires at most one other course (the `o|` beside the second COURSE), and one course may be required by many (the `}o`). So each row of `courses` names its one prerequisite, in a column of its own named by its role, `prereq_code`, pointing to `course_code`:

    courses(course_code PK, title, credits, prereq_code FK -> courses)

### Many-to-many: a junction table

In a M:N relationship neither side can hold the other: a student is in many sections, and a section has many students, so a row on either side would need several partners in one column. A M:N relationship becomes a **junction table**: a foreign key to each side, the pair as its primary key, and the relationship's own attributes. The key holds each combination at most once.

`enrolls`, `STUDENT }o..o{ SECTION`, becomes

    enrollments(student_id PK FK -> students, section_id PK FK -> sections, enrolled_on, grade)

This is Lesson 2's table, now obtained from the model. `grade` is in it because it is the enrollment's fact, not the student's (Lesson 3): a student has a grade for each section.

Section 74 is the same case. With two professors for one section, `teaches` becomes M:N: a professor teaches many sections, and a section may have several professors. So `emp_id` leaves `sections` for a junction table, `teaching(section_id PK FK -> sections, emp_id PK FK -> professors)`, where section 74 has a row for professor 101 and another for professor 122. Step 3 of the lab does it.

### One-to-one: a side chosen, or a table of its own

A 1:1 relationship can become one foreign key on either side, or a table of its own. Put the foreign key on a side whose entities all take part: there every row has a partner, so the column needs no `NULL` (keys alone still accept one; refusing it is a rule of Lesson 7). When neither side's entities all take part, a table of its own, keyed by one side and with a foreign key to each, needs no `NULL`: it has a row only for the pairs that exist. A 1:1 has two maxima, at most one each way. When both entity types have keys of their own, the keys hold one of them, since a table has one primary key; the other needs a second key, a rule of Lesson 7.

`chairs`, `PROFESSOR |o..o| DEPARTMENT`, is optional at both ends: a department may have no chair, and most professors chair no department. A column `chair_id` in `departments` would be `NULL` for each department without a chair; a column `chairs_dept` in `professors` would be `NULL` for most professors. So `chairs` gets a table of its own, with one row for each department that has a chair:

    chairs(dept_id PK FK -> departments, emp_id FK -> professors)

Which of the two maxima its key holds, and which it leaves, Exercise 2 of the lab tries.

### The university's tables

The whole schema fits in one figure: a box for each table, the primary key underlined, and an arrow from each foreign key to the key it points to. In text, the eight tables are:

    departments(dept_id PK, name, building)
    professors(emp_id PK, name, dept_id FK -> departments)
    courses(course_code PK, title, credits, prereq_code FK -> courses)
    sections(section_id PK, course_code FK -> courses, term, emp_id FK -> professors, capacity)
    students(student_id PK, name, email, dob)
    enrollments(student_id PK FK -> students, section_id PK FK -> sections, enrolled_on, grade)
    student_phones(student_id PK FK -> students, phone_number PK, phone_type)
    chairs(dept_id PK FK -> departments, emp_id FK -> professors)

*Figure: The university's eight tables. An arrow goes from a foreign key to the table it points to.*

Read the figure against the model. Five entity types and one multivalued attribute, `{phone}`, give six tables; `enrolls` gives a seventh, and `chairs` an eighth. The other four lines became columns: `dept_id` in `professors`, `emp_id` and `course_code` in `sections`, `prereq_code` in `courses`. Count the arrows: there are 9, one for each foreign key column. No arrow leaves `departments` or `students`, and the one that leaves `courses` comes back to it: these tables point to no other table, which matters for the order in which they are created.

### The schema in SQL

Each table is one `CREATE TABLE`: its columns, a line each with its type, then its keys. A primary key of one column is written on its column; a key of several columns, and each foreign key, on a line of its own after the columns. A foreign key has the type of the key it points to:

``` sql
CREATE TABLE t (
    a INTEGER PRIMARY KEY,
    b VARCHAR,
    c INTEGER,
    FOREIGN KEY (c) REFERENCES u (c)
);
```

Step 1 of the lab creates `departments` first, then `professors`:

``` python
%%sql
CREATE TABLE departments (
    dept_id  INTEGER PRIMARY KEY,
    name     VARCHAR,
    building VARCHAR
);
CREATE TABLE professors (
    emp_id  INTEGER PRIMARY KEY,
    name    VARCHAR,
    dept_id INTEGER,
    FOREIGN KEY (dept_id) REFERENCES departments (dept_id)
);
DESCRIBE professors
```

``` text
+-------------+-------------+------+------+---------+-------+
| column_name | column_type | null | key  | default | extra |
+-------------+-------------+------+------+---------+-------+
|    emp_id   |   INTEGER   |  NO  | PRI  |   None  |  None |
|     name    |   VARCHAR   | YES  | None |   None  |  None |
|   dept_id   |   INTEGER   | YES  | None |   None  |  None |
+-------------+-------------+------+------+---------+-------+
```

`emp_id` is the primary key, `PRI`. `DESCRIBE` does not show the foreign key, and `dept_id` accepts `NULL`. A primary key of two columns, `PRIMARY KEY (student_id, phone_number)`, is in section 1. A foreign key of two columns lists both, in the same order on each side. These are the rooms and meetings of section 1:

``` sql
CREATE TABLE buildings (
    name VARCHAR PRIMARY KEY
);
CREATE TABLE rooms (
    building VARCHAR,
    number   INTEGER,
    seats    INTEGER,
    PRIMARY KEY (building, number),
    FOREIGN KEY (building) REFERENCES buildings (name)
);
CREATE TABLE meetings (
    section_id INTEGER PRIMARY KEY,
    building   VARCHAR,
    room       INTEGER,
    FOREIGN KEY (section_id) REFERENCES sections (section_id),
    FOREIGN KEY (building, room) REFERENCES rooms (building, number)
);
```

**The order matters.** A foreign key can point only to a table that exists, to columns with a declared key: in this lesson, its primary key. So the tables are created in the order of the arrows read backwards, each one after the tables it points to. Create `professors` before `departments`, and DuckDB answers "Catalog Error: Table with name departments does not exist!": the message names the missing table, not the one being created. One order that works for the eight tables is `departments`, `professors`, `courses`, `sections`, `students`, `enrollments`, `student_phones`, `chairs`. An arrow from a table to itself is no obstacle: `courses` can be declared with its `prereq_code` at once.

Rows are loaded in the same order: a professor's row goes in after its department's row. In a table that points to itself, each row goes in after the row it points to. DuckDB checks this even inside one `INSERT`: two rows in one statement, the second pointing to the first, are refused; the same rows in two statements, the pointed-to row first, are accepted.

## 3. What the keys hold, and which key

The model's marks are rules about every state the data may reach. Some of them the keys hold; for the others the tables need more.

### What the keys hold

Take a line between A and B, with a foreign key to B in A's table, and a declared key on A's id, so that the table has one row for each A. Then the keys hold:

- **at most one** B for each A: the row has one column, or one set of columns, for its partner;
- **one that exists**, when every column of the foreign key has a value: a value with no row in B is refused;
- in a junction table, **each pair at most once**: the pair is the primary key.

The keys do not hold the rest. A foreign key outside the primary key accepts `NULL`, so "exactly one" B for each A needs a rule of Lesson 7. And "at least one" for the entities of a table with no foreign key to the other side, no key holds.

`employs`, `DEPARTMENT ||..o{ PROFESSOR`, in Step 1 of the lab. There `show_error`, a helper of the lab, tries one statement, prints `accepted` or the database's message, and undoes it:

``` python
show_error("INSERT INTO professors VALUES (125, 'Rosa Pagan', 99)")
show_error("INSERT INTO professors VALUES (125, 'Rosa Pagan', NULL)")
show_error("INSERT INTO departments VALUES (70, 'Statistics', 'Science Hall')")
```

``` text
Constraint Error: Violates foreign key constraint because key "dept_id: 99" does not
exist in the referenced table
accepted
accepted
```

- A professor in department 99 is refused: there is no department 99, and the partner must exist.
- A professor with `NULL` for a department is accepted. So the inner `|` beside DEPARTMENT, at least one department for each professor, is not held by keys.
- Department 70 with no professor is accepted, as the `o` beside PROFESSOR allows. Were that mark `|{`, the tables would accept it all the same: `departments` holds no foreign key to `professors`, so no key can ask a department for a professor.

What holds is the outer `|` beside DEPARTMENT: `emp_id` is the primary key, so a professor has one row, and in it one `dept_id`.

Keys hold "at most one" on the side of the foreign key, that a partner named exists, and that a pair in a junction table is there once. "Exactly one" needs a rule of Lesson 7; "at least one" for the side without the foreign key, no key holds.

### Surrogate or natural?

A **natural key** is a candidate key whose values mean something outside the database. A **surrogate key** is a column the database adds only to identify the rows; its values mean nothing outside it. Which to declare? A primary key should always be known and never change, because every foreign key that points to it holds its value.

`course_code` is natural: it is printed in the catalog, and it says the department and the level. `section_id` is a surrogate: 74 means nothing else. If the university renames a course, every section of it holds the old code in `sections.course_code`; what DuckDB does then, Exercise 3 of the lab tries. With a surrogate key for `courses`, the code would be one column of one row. A surrogate key does not remove the natural one: `course_code` would still be a candidate key, but with no declared rule until Lesson 7, nothing would refuse two courses with one code.

## To read later

**Three details.** First, a relationship can link three entity types at once: a professor teaches a course in a room. It becomes a table with three foreign keys, one to each.

Second, a foreign key of two columns is checked only when both columns have a value: with one of them `NULL`, DuckDB accepts any value in the other. Take `meetings`, with no rows yet, and the four rooms of section 1. Each of these statements is tried alone, as `show_error` does:

``` sql
INSERT INTO meetings VALUES (74, 'Science Hall', 101);   -- accepted
INSERT INTO meetings VALUES (74, 'Humanities', 101);     -- refused
INSERT INTO meetings VALUES (74, NULL, NULL);            -- accepted
INSERT INTO meetings VALUES (74, 'Nowhere', NULL);       -- accepted
INSERT INTO meetings VALUES (74, NULL, 999);             -- accepted
```

The one refusal is the second: Humanities has no room 101. Each value exists, the pair is no room. The last two name a building that does not exist and a room that does not exist, and both are accepted. Fill both columns, or neither.

Third, names. Tables in the plural, columns in the singular, both in `snake_case`. A foreign key keeps the name of the key it points to (`dept_id`), or takes its role (`prereq_code`).

## Common errors

1.  **The foreign key on the one side,** such as a column `professor_ids` in `departments`. A department has many professors and a cell holds one value: put `dept_id` in `professors`, the many side.
2.  **`phone1`, `phone2` for a multivalued attribute.** A third telephone has no column, and a search looks in two. Give the attribute a table of its own, `student_phones`, keyed by the student and the number.
3.  **A junction table keyed by one of its foreign keys,** such as `enrollments` keyed by `student_id` alone: then a student could be in one section only. Key it by the pair.
4.  **A column for a derived attribute,** such as `age` in `students`. It is wrong by the next birthday; keep `dob` and compute the age.
5.  **A weak entity keyed by its partial key alone,** such as `rooms` keyed by `number`: the second room 101, in Life Sciences, is refused. Key it by the owner's key with the partial key, `(building, number)`.

## A frequent question

**DuckDB has lists. Why not a list of telephones?** A list in one cell, a column `phones VARCHAR[]` in `students`, is possible in DuckDB, but no key holds what is in it. No foreign key can point from inside a list: DuckDB refuses to declare one on a list column. No key stops a number from appearing twice in one list: DuckDB accepts the list. And "who has this number?" must open every student's list, while a table of its own answers it with a `WHERE` on `phone_number`. Lists have their place, in documents (Lesson 18).

## Exercises

- In the lab, after its three steps, you have three tasks: *a course with two prerequisites* (Exercise 1), *who chairs a department* (Exercise 2), and *a code that changes* (Exercise 3).
- In the exercises with solutions, Exercises 3, 4, 5 and 7 have a box where your table runs inside the page; the rest are to do by hand:
  - *From the model to tables* (Exercises 1 and 2): the shop's tables, and from tables back to lines.
  - *Tables in SQL* (Exercises 3, 4 and 5): customers' telephones, order lines, and who supplies what.
  - *What the keys hold, and which key* (Exercises 6, 7 and 8): what the shop's keys hold, one card for each customer, and which key.
  - *In another place* (Exercise 9): bikes for hire, in tables.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Strong entity type** | a thing with a key among its own attributes | a table in the plural, each attribute a column, its key the primary key: `students(student_id PK, name, email, dob)` |
| **Composite and derived attribute** | a fact made of parts; a fact computed from others | a column for each part, when the parts are used apart; no column for a derived one, unless computing it is too slow |
| **Multivalued attribute** | several values of one fact for one entity | a table: the owner's key as a foreign key and the value, together the primary key: `student_phones` |
| **Weak entity type** | no key among its own attributes | a table: the owner's key as a foreign key and the partial key, together the primary key; a table that points to it needs every column of that key |
| **1:N relationship** | one partner one way, many the other | a foreign key in the table of the many side, the relationship's attributes beside it: `professors.dept_id` |
| **M:N relationship** | many partners both ways | a junction table: a foreign key to each side, the pair as its primary key, the relationship's attributes: `enrollments` |
| **1:1 relationship** | at most one partner both ways | one foreign key on a side chosen, or a table of its own keyed by one side, with a foreign key to each: `chairs` |
| **Surrogate and natural key** | choosing a primary key | natural: its values mean something outside the database (`course_code`); surrogate: added only to identify (`section_id`); always known, never changed |

## Key points

- A one-to-many relationship becomes a foreign key in the table of the many side: one column, or one for each column of the other's key, naming its one partner. A many-to-many relationship becomes a junction table: a foreign key to each side, the pair as its primary key, and the relationship's own attributes beside them.
- What keys hold of a line: a foreign key column, in a table with one row for each entity, gives each entity at most one partner, and, when every column of the foreign key has a value, one that exists; a junction table's key holds each pair once. A foreign key outside the primary key accepts NULL, so "exactly one" needs a rule of Lesson 7; "at least one" for the entities of a table with no foreign key to the other side, no key holds.
- The table of a weak entity, or of a multivalued attribute, takes its owner's key as a foreign key and adds the partial key or the value (of a composite value, the parts that identify it): together they are its primary key. A table that points to a weak entity needs every column of that key.
- A natural key's values mean something outside the database; a surrogate key's values are added only to identify, and mean nothing outside it. A primary key should always be known and never change: that a key passes today's rows does not show that it will never be missing or repeated.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **The statement:** DuckDB's page on `CREATE TABLE`, with its primary and foreign keys.
- **The junction table elsewhere:** Wikipedia's article Associative entity, its name for the junction table.
