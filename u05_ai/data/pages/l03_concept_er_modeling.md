# Lesson 3: Entity-Relationship Modeling: Entities, Relationships and Cardinality

## Learning objectives

By the end of this lesson you will be able to:

- **Model** a description: (a) find its entity types, their attributes and the relationships between them, with the facts that belong to a relationship; (b) classify each attribute as key, composite, multivalued or derived. *(Apply)*
- **State** how many entities a relationship between two entity types allows: (a) ask both ways at least how many and at most how many, and name the ratio (1:1, 1:N, M:N); (b) read and write these numbers in crow's foot notation. *(Apply)*
- **Write** queries on one table that test a relationship on the rows of today: (a) the largest group of the column that holds the partner; (b) how many entities have no partner. *(Apply)*
- **Decide** whether an entity type is weak: (a) test whether its own attributes identify it; (b) name its owner, its partial key and what identifies it. *(Analyze)*
- **Judge** a model: (a) separate what the rows of today show about a relationship from what only its rules fix; (b) defend a choice: entity or attribute, relationship or entity, stored or derived, and whose fact it is. *(Evaluate)*

> **Where this sits:** Lesson 2 gave the university's tables their keys, and let a row point to a row of another table. But before any table, someone decided which tables there would be and what a row of each may hold. This lesson is that step: the model drawn before the tables.

> **Practice:** Lab --- Entity-Relationship Modeling · · Exercises with solutions

> **In class and afterwards.** The class goes through sections 1 to 3, and the lab's Setup, Step 1 and Step 2. This page also quotes results of the lab's Step 3: you do not need to have run it. That step, the lab's three exercises and **To read later** are for later; the common errors and the exercises are for studying on your own.

## Why this matters

**Two professors, one section.** Section 74 is Lesson 2's section of COMP3201, *Databases*, in the term 2026-08: the one with two students called Ana Rivera. In the file `sections` it has one row, and that row has one cell for its professor, `emp_id`: 101. Now suppose the department wants two professors to share it. Where does the second one go?

A second row for section 74? With Lesson 2's key on `section_id`, the database refuses it. A second column, `emp_id2`? Then what of a section with three professors? Each answer changes the table, yet none of them is a question about the table. It is a question about the university: may a section have two professors? The registrar's rule R3, in section 1, says no: at most one.

A table holds what its design allows, and its design is decided before its rows are written. A model drawn first is where those decisions are made on purpose, and where anyone can read them. So this lesson asks three questions. **What does the university keep data about? How many go with how many? And what can the rows show?**

## 1. Things, facts and links

A **conceptual model** says what an organization keeps data about, before there is any table. The **entity-relationship (ER) model** does it with entities, attributes and relationships, drawn as a diagram. An **entity** is one thing the organization keeps facts about and can tell apart from the others: one student. Its **entity type** is the kind, STUDENT, drawn as a box and named in the singular. An **attribute** is one fact about an entity, with its domain, the values it may take. A **key attribute**, or a set of them, identifies each entity of its type, as a candidate key identifies a row.

The model comes before the tables. A database is described at three levels: the **conceptual** one, what is kept (this lesson); the **logical** one, the tables and their keys (Lessons 2 and 4); the **physical** one, the files and how they are stored and read (Lesson 9).

Here is what the university's registrar says, as numbered rules:

- **R1.** A department employs any number of professors, also none (a new department). Each professor belongs to exactly one department.
- **R2.** A department is chaired by one of the professors, and has no chair while it has no professors. A professor chairs at most one department.
- **R3.** A course is offered in any number of sections, also none. A section is of exactly one course, in one term, and has a capacity. It is taught by at most one professor, who may not be assigned yet. A professor teaches any number of sections, also none.
- **R4.** A student enrolls in any number of sections, also none. A section has any number of students up to its capacity, also none (when it opens). An enrollment has its date and, after the term, a grade.
- **R5.** A course requires at most one other course.
- **R6.** The university keeps each student's name, e-mail, date of birth and telephones (a number and its type).

R2 is not in the files: the model holds what the tables do not hold yet.

Read rule by rule, the kinds of things the university tells apart give five entity types, each with the identifier the university gives it, its key: DEPARTMENT (`dept_id`), PROFESSOR (`emp_id`), COURSE (`course_code`), SECTION (`section_id`) and STUDENT (`student_id`). A noun is not always an entity. A *term* is one fact about a section: an attribute of SECTION. *The university* is the whole, and there is one of it. A thing is an entity type when the organization keeps facts or relationships of its own about it, and tells its instances apart.

### Four kinds of attribute

Besides the key, three kinds of attribute have a name, and a diagram marks each one.

- A **composite** attribute has parts that are used apart. A student's `name` is a first name and a last name: a letter opens with the first, a class list is sorted by the last. The files keep the name whole, in one column. That is a choice, and the model can still say that it has parts.
- A **multivalued** attribute can hold several values for one entity. A student can have several telephones, and each one is composite too: a number and its type. The file `student_phones` holds them, one row for each telephone; Lesson 4 says why they have a file of their own.
- A **derived** attribute can be computed from other data when it is needed, so the model need not store it. A student's `age` comes from the date of birth, `dob`. Stored, it is wrong a year later; computed from `dob` when it is asked for, it cannot disagree with it. A section's `seats_left` comes from its capacity and its enrollments: the last idea of section 2.

Store or derive? Derive, unless reading the value is too slow; Lesson 6 weighs that.

### Relationships, and their own facts

A **relationship** links entities: this professor teaches this section. A **relationship type** links entity types and is named by a verb, read from the left box to the right one: PROFESSOR *teaches* SECTION. It holds each combination of entities at most once. A fact about the combination, and not about any one of its entities, is an attribute of the relationship. And one entity type can take part twice, in two **roles**.

Rules R1 to R5 give six relationship types: `employs` (R1), `chairs` (R2), `offers` and `teaches` (R3), `enrolls` (R4) and `requires` (R5).

Whose fact is a grade? Not STUDENT's: a student has many grades, one for each section. Not SECTION's: a section has many grades, one for each of its students. A grade is a fact about one student in one section, so it belongs to `enrolls`, with the date of the enrollment, `enrolled_on`. This works because a student is in a section at most once: Lesson 2 made `{student_id, section_id}` the key of `enrollments`. If a student could enroll twice in one section, each enrollment would be an entity of its own, with its own identifier.

`requires` links COURSE with COURSE: the same entity type twice, in two roles, the course and its prerequisite.

## 2. How many with how many

For a relationship between A and B, ask two questions, both ways. **For one A, at least how many B, and at most how many?** Then the same for one B. The maximum, one or many, is the **cardinality**. The two maxima give the ratio: **one-to-one (1:1)**, **one-to-many (1:N)** or **many-to-many (M:N)**. The minimum is the **participation**: **mandatory** if it is one (every A takes part), **optional** if it is zero.

A department's toy, by hand. Its professors are 301, 302 and 303, and these are its sections, each with its professor:

| `section_id` | `emp_id` |
|--------------|----------|
| 1            | 301      |
| 2            | 301      |
| 3            | 302      |
| 4            | `NULL`   |
| 5            | 301      |

For one professor: 301 has three sections, 302 has one, and 303 has none, so today the rows have from 0 to 3. For one section: each one has one row today, with one cell for its professor, and the one whose `section_id` is 4 has none, so today the rows have from 0 to 1. Professor first, then section: 0 to 3 sections, and 0 to 1 professor. That is what the rows have today, not yet a rule: What the rows can say says why.

The rules decide the rest. R3 says a professor teaches any number of sections, also none: zero or many. And a section has at most one professor, who may not be assigned yet: zero or one. The two maxima are many and one, so the line is **1:N**, and it is optional on both sides.

A 1:1 is `chairs` (R2). For one department: at most one professor, and none while the department has no professor. For one professor: at most one department, and none for a professor who chairs nothing. Both maxima are one: **1:1**, optional on both sides.

### The marks on the line

In **crow's foot notation** each end of a line carries two marks about the box beside it, counted for one entity of the box at the other end. The inner mark, toward the middle of the line, is the minimum: a circle for 0, a bar for 1. The outer mark, next to the box, is the maximum: a bar for 1, a crow's foot for many. So read an end by standing at the other box.

This course writes a line in Mermaid's syntax. The toy's line is this one:

    PROFESSOR |o..o{ SECTION : teaches

*Figure: A section has zero or one professor; a professor, zero or more sections.*

Mark by mark. Beside PROFESSOR, `|o`: for one section, zero or one professor. Beside SECTION, `o{`: for one professor, zero or more sections. The two dots `..` say that it is a relationship, drawn dashed, and the label after the colon is its verb, read from the left box to the right one: a professor teaches a section. In the figure both circles are toward the middle of the line: both minima are 0. The bar beside PROFESSOR and the crow's foot beside SECTION, at the boxes, are the maxima.

Mermaid writes eight marks, four for each side. The one on the right is the mirror of the one on the left:

- zero or one: `|o` beside the left box, `o|` beside the right one;
- exactly one: `||` on either side;
- zero or more: `}o` on the left, `o{` on the right;
- one or more: `}|` on the left, `|{` on the right.

In each, the symbol next to the box is the maximum, and the one toward the middle is the minimum.

The common mistake is to write the line the wrong way round. `PROFESSOR }o..o| SECTION : teaches` puts the crow's foot beside PROFESSOR: for one section, zero or more professors. It says that a section can have many professors, and that a professor teaches at most one section. R3 says neither.

### The university in one diagram

The whole model fits in one figure: boxes with their attributes, lines with their marks and verbs. In a box the key comes first, underlined. A composite attribute lists its parts, `name (first, last)`; a multivalued one is in braces, `{phone (number, type)}`; a derived one is in italics, after a slash, `/age`. In the course's diagrams no attribute holds another entity's key: SECTION has no `emp_id`, because the line `teaches` already says who teaches it.

These are the six lines of the university's model:

    DEPARTMENT ||..o{ PROFESSOR : employs
    PROFESSOR |o..o{ SECTION : teaches
    COURSE ||..o{ SECTION : offers
    STUDENT }o..o{ SECTION : enrolls
    COURSE }o..o| COURSE : requires
    PROFESSOR |o..o| DEPARTMENT : chairs

*Figure: The university's model: five entity types, six relationships.*

The relationship `enrolls` has two attributes of its own, which the figure does not draw: `enrolled_on` and `grade`.

Their ratios, in the same order: 1:N, 1:N, 1:N, M:N, 1:N, 1:1. Read two of the lines aloud, both ways:

- `STUDENT }o..o{ SECTION : enrolls`: for one section, zero or more students (beside STUDENT); for one student, zero or more sections (beside SECTION). Both maxima are many: **M:N**, optional on both sides.
- `PROFESSOR |o..o| DEPARTMENT : chairs`: for one department, zero or one professor; for one professor, zero or one department. Both maxima are one: **1:1**, optional on both sides.

`chairs` is in the model and not in the files: no column of the lab's tables says who chairs a department. The lab tests the other five lines on the rows.

### What the rows can say

A cardinality and a participation are rules about every state that may come, as a key is. The rows of today can refute them, if the rows are right: two partners for one entity refute "at most one", and one entity with no partner refutes "mandatory". No count of today proves either. An empty table refutes no "at most one", and nothing about the entities it would hold; but each entity of the other side then has no partner, and any one of them refutes "mandatory" for that side: with no rows in `sections`, a single professor would refute "a professor must teach a section".

The test runs on one table, the one whose rows carry the partner's key. Group the rows by that column with `GROUP BY` and put the largest group first. A value, not `NULL`, with two or more rows refutes "at most one" on that side, if each row is a different entity or pair; the `NULL` group is the rows with no partner.

`WHERE x IS NULL` finds those rows. Step 1 of the lab counts the sections of each professor:

``` python
%%sql
SELECT emp_id, COUNT(*) AS n
FROM sections
GROUP BY emp_id
ORDER BY n DESC, emp_id
LIMIT 3
```

``` text
+--------+----+
| emp_id | n  |
+--------+----+
|  101   | 10 |
|  122   | 8  |
|  102   | 7  |
+--------+----+
```

Each row of `sections` is a different section, so professor 101 has 10 sections. If the rows are right, "a professor teaches at most one section" is refuted at once. R3 never said it: the line has a crow's foot beside SECTION. The same step looks for sections with no professor:

``` python
%%sql
SELECT COUNT(*) AS n
FROM sections
WHERE emp_id IS NULL
```

``` text
+---+
| n |
+---+
| 4 |
+---+
```

Four sections have no professor, so "every section has a professor" is refuted: for a section, the professor is optional, as R3's "may not be assigned yet" says. The circle beside PROFESSOR stays.

And "a section has at most one professor"? With Lesson 2's key on `section_id`, `sections` keeps one row for each section, with one column for its professor: the design decides "at most one" before any row is written. The lab's files declare no key, so there a second row could add a second professor; the rows can refute "at most one", never prove it.

The lab's Setup counts 90 rows in `sections` and 300 in `students`, one row for each section and one for each student. Step 2 of the lab counts who is in `enrollments`:

``` python
%%sql
SELECT COUNT(*) AS n, COUNT(DISTINCT student_id) AS students,
       COUNT(DISTINCT section_id) AS sections
FROM enrollments
```

``` text
+------+----------+----------+
|  n   | students | sections |
+------+----------+----------+
| 1388 |   292    |    90    |
+------+----------+----------+
```

Every one of the 90 sections has a student today. That proves nothing: a section opened tomorrow has none, and R4 allows it ("also none, when it opens"). R4's "optional" stands. The students tell the other side. Every `student_id` of `enrollments` is among the 300 of `students`, so $300 - 292 = 8$ students have no enrollment. If the rows are right, "every student enrolls in a section" is refuted, as R4's "also none" allows.

**The rows refute; the rules fix**

If the rows are right, two partners for one entity refute "at most one", and one entity with none refutes "mandatory". No count of today proves either: the next row may be the one that breaks it.

### A many with a limit

A crow's foot says "many". A section has many students, but no more than its capacity, and the line has no mark for a limit. So the limit is a rule written beside the diagram: *a section holds at most `capacity` students*. Step 3 of the lab looks at two sections of the term 2026-08:

``` python
%%sql
SELECT section_id, course_code, term, emp_id, capacity
FROM sections
WHERE section_id = 74 OR section_id = 86
ORDER BY section_id
```

``` text
+------------+-------------+---------+--------+----------+
| section_id | course_code |   term  | emp_id | capacity |
+------------+-------------+---------+--------+----------+
|     74     |   COMP3201  | 2026-08 |  101   |    13    |
|     86     |   MATH3201  | 2026-08 |  None  |    16    |
+------------+-------------+---------+--------+----------+
```

``` python
%%sql
SELECT section_id, COUNT(*) AS taken
FROM enrollments
WHERE section_id = 74 OR section_id = 86
GROUP BY section_id
ORDER BY section_id
```

``` text
+------------+-------+
| section_id | taken |
+------------+-------+
|     74     |   12  |
|     86     |   16  |
+------------+-------+
```

Seats left is derived: the capacity minus the enrollments. Section 74 has $13 - 12 = 1$ seat left, and section 86 has $16 - 16 = 0$: one seat left in one, none in the other. If two students want the last seat of section 74 at the same moment, only one of them may have it: Lesson 8. Stored as a column, `seats_left` would have to change with every enrollment and every withdrawal; derived, it is counted when it is asked for.

## 3. Entities that borrow a key

The university starts to keep its rooms. A building was one attribute of DEPARTMENT. Now it has a relationship of its own, since rooms belong to it, so BUILDING becomes an entity type, with its name as its key. These are its rooms:

| building      | number | seats |
|---------------|--------|-------|
| Science Hall  | 101    | 40    |
| Science Hall  | 102    | 24    |
| Life Sciences | 101    | 30    |
| Humanities    | 205    | 24    |

The number 101 is in two buildings, so `{number}` is not a key: a repeated value refutes it, as Lesson 2's test showed. Nor is `{number, seats}`, though it has no repeat in these four rows: nothing stops a room 101 with 40 seats in another building. A room's own attributes do not identify it. Inside one building, though, each room has its own number, so the pair `{building, number}` identifies a room: Science Hall's room 101.

A **weak** entity type has no key among its own attributes. Its **partial key** identifies an entity only inside its **owner**, so the entity is identified by the owner's key plus the partial key, through the **identifying relationship**, in which it has exactly one owner. ROOM is weak: its owner is BUILDING, its partial key is `number`, and a room is identified by its building's `name` together with its `number`. An entity type with a key of its own is **strong**, as BUILDING is.

An identifying relationship is written with two dashes, `--`, and drawn solid:

    BUILDING ||--o{ ROOM : has

*Figure: A room is identified by its building and its number.*

The double border marks ROOM as weak, and its `number` is underlined with "(partial key)": a key only together with its owner's. The two bars beside BUILDING say that each room has exactly one building; the crow's foot and the circle beside ROOM, that a building has zero or more rooms.

### Needing another is not being weak

What makes a type weak is how its entities are identified, not that they need another entity to exist. The test: do its own attributes identify it, in every state the rules allow?

A section cannot exist without its course (R3: exactly one course), yet `section_id` identifies it: SECTION is strong. Suppose instead that the university had no `section_id`, and numbered its sections 1, 2, ... inside each course and term. Then the number alone would repeat from one course to the next, and SECTION would be weak: owner COURSE, partial key `{term, number}`. The same sections, two models: the identifier chosen decides.

## To read later

**Three details.** First, another notation. Chen's notation, from 1976, draws entities in rectangles, relationships in diamonds and attributes in ovals; a multivalued attribute is a double oval, a derived one a dashed oval, and a weak entity a double rectangle. Crow's foot keeps the attributes inside the box.

Second, a relationship can link three entity types at once: a professor teaches a course in a room. This course keeps to two.

Third, many texts, with Chen's notation, call the participation *total* (mandatory) or *partial* (optional).

## Common errors

1.  **Reading the marks at the wrong end.** `PROFESSOR |o..o{ SECTION` does not say that a professor has zero or one section. The marks beside a box count that box's entities, for one entity of the box at the other end: stand at SECTION to read the marks beside PROFESSOR.
2.  **"No professor has two sections today, so it is 1:1."** The rows can refute "at most one", never prove it. The rule decides, and R3 allows a professor many sections.
3.  **Putting `emp_id` inside SECTION.** The line `teaches` already says who teaches a section, and in the model no box holds another entity's key. Lesson 4 adds the column, when it turns the model into tables.
4.  **Putting a relationship's fact in an entity,** such as `grade` in STUDENT. A student has many grades, one for each section: the grade belongs to `enrolls`.
5.  **"A section cannot exist without its course, so it is weak."** Weak is about how an entity is identified, and `section_id` identifies a section.

## A frequent question

**I analyze data. Why draw this?** Because a count depends on how many go with how many. Sum the capacity of each row's section over the rows of `enrollments`, and each section is counted once for each of its students. Average the students per section over the groups of `enrollments` by `section_id`, and a section with no student is left out: it has no group. Today there is none (Step 2: all 90 sections are in `enrollments`), so the average agrees; with a new, empty section it would not. Before you combine tables (Lesson 5), know each ratio, and whose rules fix it.

## Exercises

- In the lab, after its three steps, you have three tasks: *courses and their sections* (Exercise 1), *a course and its prerequisite* (Exercise 2), and *telephones* (Exercise 3).
- In the exercises with solutions, Exercises 4, 5 and 6 have a box where your query runs inside the page; the rest are to do by hand:
  - *From a description to a model* (Exercise 1): a shop, as a model.
  - *Lines and marks* (Exercises 2 and 3): five lines read both ways, and rules turned into marks.
  - *What the rows say* (Exercises 4, 5 and 6): who orders most, customers who never ordered, products and orders.
  - *Weak entities, what the rows show, and choices* (Exercises 7, 8 and 9): weak or strong, what the rows show, and where each fact goes.
  - *In another place* (Exercise 10): bikes for hire.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Entity, entity type** | a thing the organization keeps facts about and tells apart from the others | a box named in the singular (STUDENT); one student is an entity |
| **Attribute** and its kinds | one fact about an entity | the key underlined; composite `name (first, last)`; multivalued `{phone}`; derived *`/age`*, computed when needed |
| **Relationship** | entities linked, and the facts about the combination | a verb on a line, read from the left box; each combination once; attributes of its own (`grade`) |
| **Cardinality** | for one A, at most how many B, asked both ways | one or many; the two maxima give 1:1, 1:N or M:N |
| **Participation** | for one A, at least how many B, asked both ways | mandatory if one, optional if zero |
| **Crow's foot** | the two numbers at each end of a line | the inner mark is the minimum (circle 0, bar 1); the outer one, the maximum (bar 1, crow's foot many) |
| **Weak entity** | its own attributes hold no key | the owner's key plus the partial key; a double border and a solid line; needing another to exist is not being weak |

## Key points

- Read a crow's foot line from each end: for one entity at the far end, the two marks beside a box say at least how many (circle 0, bar 1) and at most how many (bar 1, crow's foot many) of that box's entities go with it. Ask both ways: the two maxima give 1:1, 1:N or M:N.
- A cardinality and a participation are rules about every row that may come. If the rows are right, two partners for one refute "at most one", and one entity with no partner refutes "mandatory"; no count of today proves either. With a declared key on the entity's id, one row for each entity and one column for its partner decide "at most one"; with no key, a second row can add a second partner.
- A weak entity has no key among its own attributes: its partial key identifies it only inside its owner, so it is identified by the owner's key plus the partial key. Needing another entity to exist does not make one weak: a section needs a course, and its own section_id identifies it.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **The syntax of the lines:** Mermaid's page on entity relationship diagrams, where the marks this course writes come from.
- **The model and its notations:** Wikipedia's article Entity-relationship model, with Chen's notation and crow's foot side by side.
