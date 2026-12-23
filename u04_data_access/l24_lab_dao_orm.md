---
title: "Lab: Implementation Patterns: DAOs, Repositories and SQLAlchemy's ORM"
unit: "IV"
lesson: 24
type: lab
runtime: colab
tags: [DAO, repository, ORM, SQLAlchemy, session, lazy loading, selectinload, PostgreSQL]
difficulty: intermediate
duration: "80 mins"
---

# Lab: Implementation Patterns: DAOs, Repositories and SQLAlchemy's ORM

**Goal:** write the portal's data access on the university's database in two patterns, DAOs and a repository; then
map its tables to classes with SQLAlchemy's ORM, change rows through a session, and look at the SQL the ORM sends and
count its statements. This lab goes with the concept page
[Implementation Patterns: DAOs, Repositories and SQLAlchemy's ORM](l24_concept_dao_orm.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. The Setup installs PostgreSQL, makes the university's database and the portal's role; Steps 1 and 2 write the portal's data access as DAOs and as a repository over `app`, Step 3 maps the tables to classes, Step 4 changes rows through the ORM's session, and Step 5 shows the SQL the ORM sends and counts its statements; the two exercises of *Your Turn* ask one question three ways, then judge four patterns for four uses. In class: the Setup and Steps 1 to 5; afterwards: the two exercises of *Your Turn*. Each Step runs a given cell: predict its part (a) first, in a text cell, then run it, then write your part in a new cell.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u04_data_access/l24_lab_dao_orm.ipynb)

<!-- #region -->
**Start here:** run the Setup first, at the start of class: it installs PostgreSQL, starts the server and loads the
university's files in about 40 seconds. The server stays on this Colab runtime and ends with the session. Step 1
enrolls student 1002 in section 74, which fills it; Step 4 gives student 1001 an A in section 75 and enrolls student
1003 in section 75. Every other change the Steps try is refused and rolled back. To start over, run the Setup again.
<!-- #endregion -->

## Setup

PostgreSQL is installed on this runtime (PostgreSQL 16.16, about 30 seconds), and nothing else: Colab already has
SQLAlchemy (2.1.10) and the driver psycopg2 (2.9.13). As the administrator, `postgres`, the Setup makes the database
`university`, its four tables loaded from Lesson 2's files by Lesson 7's `load`, and Lesson 22's role `portal`, with
what the portal's statements need: `SELECT` on the four tables; `INSERT`, `DELETE` and `UPDATE` of the column `grade`
on `enrollments`; and `UPDATE` of the column `capacity` on `sections`, which the lock `FOR UPDATE` needs (Lesson 23).
The role's password goes into the file `.env` and is printed nowhere; `SETTINGS` holds the four values read from
`.env`, and `app`, the portal's SQLAlchemy engine, is built from them with `sqlalchemy.URL.create`, as in Lesson 22.

The portal's sections: section 74 (COMP3201, term 2026-08) has capacity and enrollments $(13, 12)$, so one seat left;
section 75 is COMP3201's other section that term; the term 2026-08 has 30 sections.

```python
!apt-get -y -qq install postgresql > /dev/null 2>&1
!service postgresql start > /dev/null
!sudo -u postgres psql -q -c "ALTER USER postgres PASSWORD 'postgres';"
```

```python
import os
import secrets
import time
from contextlib import contextmanager
from dataclasses import dataclass
from datetime import date
from pathlib import Path

import psycopg2
import requests
import sqlalchemy
from dotenv import load_dotenv
from sqlalchemy import ForeignKey, func, select
from sqlalchemy.orm import (DeclarativeBase, Mapped, Session, mapped_column,
                            relationship, selectinload)

admin = psycopg2.connect("postgresql://postgres:postgres@localhost/postgres")
admin.autocommit = True                    # CREATE DATABASE runs alone
with admin.cursor() as cur:                # Setup run again: start over
    cur.execute("DROP DATABASE IF EXISTS university WITH (FORCE)")
    cur.execute("DROP ROLE IF EXISTS portal")
    cur.execute("CREATE DATABASE university")
engine = sqlalchemy.create_engine(
    "postgresql+psycopg2://postgres:postgres@localhost/university")
```

```python
TABLES = """
CREATE TABLE courses (
    course_code VARCHAR(8) PRIMARY KEY,
    title       VARCHAR(60) NOT NULL,
    credits     INTEGER NOT NULL,
    prereq_code VARCHAR(8)
);
CREATE TABLE students (
    student_id INTEGER PRIMARY KEY,
    name       VARCHAR(60) NOT NULL,
    email      VARCHAR(60),
    dob        DATE NOT NULL
);
CREATE TABLE sections (
    section_id  INTEGER PRIMARY KEY,
    course_code VARCHAR(8) NOT NULL REFERENCES courses (course_code),
    term        VARCHAR(7) NOT NULL,
    emp_id      INTEGER,
    capacity    INTEGER NOT NULL CHECK (capacity > 0)
);
CREATE TABLE enrollments (
    student_id  INTEGER REFERENCES students (student_id),
    section_id  INTEGER REFERENCES sections (section_id),
    enrolled_on DATE NOT NULL,
    grade       VARCHAR(1),
    PRIMARY KEY (student_id, section_id)
);
"""
with engine.begin() as db:
    db.execute(sqlalchemy.text(TABLES))
```

```python
FOLDER = Path("../u01_relational/data/university")   # in the course's folder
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
        db.execute(sqlalchemy.text(
            f"COPY {name} FROM '{path}' (FORMAT csv, HEADER)"))
        n = db.execute(sqlalchemy.text(f"SELECT count(*) FROM {name}")).scalar()
    print(f"{name:15} {n} rows accepted")

for name in ["courses", "students", "sections", "enrollments"]:
    load(name)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
courses         24 rows accepted
students        300 rows accepted
sections        90 rows accepted
enrollments     1388 rows accepted
~~~
</details>
<!-- #endregion -->

The next cell makes the role `portal` and grants it what its statements need, writes its password into `.env` without
printing it, and builds `SETTINGS` and `app` from that file.

```python
password = secrets.token_urlsafe(16)       # made here, never printed
with admin.cursor() as cur:
    cur.execute("CREATE ROLE portal LOGIN PASSWORD %s", (password,))
with engine.begin() as db:                 # what the portal's statements need
    db.execute(sqlalchemy.text("""
        GRANT SELECT ON courses, students, sections, enrollments TO portal;
        GRANT INSERT, DELETE, UPDATE (grade) ON enrollments TO portal;
        GRANT UPDATE (capacity) ON sections TO portal"""))   # for FOR UPDATE
for name in ["PORTAL_HOST", "PORTAL_DB", "PORTAL_USER", "PORTAL_PASSWORD"]:
    os.environ.pop(name, None)             # Setup again: read the new .env
Path(".env").write_text(
    "PORTAL_HOST=localhost\nPORTAL_DB=university\n"
    f"PORTAL_USER=portal\nPORTAL_PASSWORD={password}\n")
del password                               # only the file .env keeps it
load_dotenv(".env")
SETTINGS = {"host": os.environ["PORTAL_HOST"],
            "dbname": os.environ["PORTAL_DB"],
            "user": os.environ["PORTAL_USER"],
            "password": os.environ["PORTAL_PASSWORD"]}
app = sqlalchemy.create_engine(sqlalchemy.URL.create(
    "postgresql+psycopg2", username=SETTINGS["user"],
    password=SETTINGS["password"], host=SETTINGS["host"],
    database=SETTINGS["dbname"]))          # the portal's engine, and its pool
print("role portal made; SETTINGS and app from .env, and no cell prints them")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
role portal made; SETTINGS and app from .env, and no cell prints them
~~~
</details>
<!-- #endregion -->

The last cell of the Setup defines two helpers, used in Steps 1, 2, 4 and 5, in Exercise 1, and in
[section 1 of the concept page](l24_concept_dao_orm.qmd#c1-dao): `counting()` collects, in a list and in order,
the statements `app` sends inside its `with` block, and `verbs(sent)` keeps the first word of each one. Then it asks the
server which role `app` connects as.

```python
@contextmanager
def counting():
    """The statements app sends inside the block, in a list, in order."""
    sent = []

    def record(conn, cursor, statement, parameters, context, executemany):
        sent.append(" ".join(statement.split()))

    sqlalchemy.event.listen(app, "before_cursor_execute", record)
    try:
        yield sent
    finally:
        sqlalchemy.event.remove(app, "before_cursor_execute", record)

def verbs(sent):
    """The first word of each statement: SELECT, INSERT, UPDATE, DELETE."""
    return [statement.split()[0] for statement in sent]

with app.connect() as db:
    who = db.execute(sqlalchemy.text("SELECT current_user")).scalar()
print("app connects as", who)
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
app connects as portal
~~~
</details>

`app` connects as the role `portal`, so the server checks every statement of the Steps against that role's
privileges (Lesson 22).
<!-- #endregion -->

## Step 1: DAOs on one connection

The cell below writes three DAOs, one class for each table an enrollment touches. Each one is made on the connection
it is given (`self.db = db`) and holds that table's statements, written with SQLAlchemy's `text()`, each input a
parameter `:id` sent as a value (Lesson 22). `enroll` is Lesson 8's rule written over two of them: `app.begin()`
opens one transaction on one connection, `SectionDAO.lock` locks the section's row, `EnrollmentDAO.count` counts its
students, and `SectionFull`, the layer's own exception, refuses the seat; otherwise `EnrollmentDAO.add` inserts the
row. The cell prints section 74's row and section 999's, then enrolls students 1002 and 1003 in section 74.

**(a)** Before you run it: write the four lines it will print.

```python
class SectionFull(Exception):
    """The layer's own refusal: the section has no seat left."""

class SectionDAO:
    """The rows of sections, on the connection it is given."""

    def __init__(self, db):
        self.db = db

    def find(self, section_id):
        return self.db.execute(sqlalchemy.text(
            "SELECT * FROM sections WHERE section_id = :id"),
            {"id": section_id}).one_or_none()

    def lock(self, section_id):
        """The capacity, the row locked until the transaction ends."""
        return self.db.execute(sqlalchemy.text(
            "SELECT capacity FROM sections WHERE section_id = :id FOR UPDATE"),
            {"id": section_id}).scalar_one()

class EnrollmentDAO:

    def __init__(self, db):
        self.db = db

    def count(self, section_id):
        return self.db.execute(sqlalchemy.text(
            "SELECT count(*) FROM enrollments WHERE section_id = :id"),
            {"id": section_id}).scalar_one()

    def of_section(self, section_id):
        return self.db.execute(sqlalchemy.text(
            "SELECT student_id FROM enrollments WHERE section_id = :id"),
            {"id": section_id}).scalars().all()

    def add(self, student_id, section_id):
        self.db.execute(sqlalchemy.text(
            "INSERT INTO enrollments VALUES (:st, :se, DATE '2026-08-20', NULL)"),
            {"st": student_id, "se": section_id})

    def remove(self, student_id, section_id):
        return self.db.execute(sqlalchemy.text(
            "DELETE FROM enrollments WHERE student_id = :st AND section_id = :se"),
            {"st": student_id, "se": section_id}).rowcount

class StudentDAO:

    def __init__(self, db):
        self.db = db

    def find(self, student_id):
        return self.db.execute(sqlalchemy.text(
            "SELECT * FROM students WHERE student_id = :id"),
            {"id": student_id}).one_or_none()

def enroll(student, section):
    """Lesson 8's rule over two DAOs on one connection: one transaction."""
    with app.begin() as db:
        capacity = SectionDAO(db).lock(section)
        if EnrollmentDAO(db).count(section) >= capacity:
            raise SectionFull(section)     # begin() undoes it all
        EnrollmentDAO(db).add(student, section)

with app.connect() as db:
    print(SectionDAO(db).find(74))
    print(SectionDAO(db).find(999))
for student in [1002, 1003]:
    try:
        enroll(student, 74)
        print(f"Student {student} enrolled in section 74")
    except SectionFull:
        print("Section 74 is full")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
(74, 'COMP3201', '2026-08', 101, 13)
None
Student 1002 enrolled in section 74
Section 74 is full
~~~
</details>

`find` returns the row, whose fields can be read by position or by name (`row.name`), or `None` when no row has that
key: there is no section 999. Student 1002 took section 74's last seat, so for student 1003 the count equals the
capacity, 13, and `enroll` raised `SectionFull` before its `INSERT`. The code that calls `enroll` names no table and
no statement: the DAOs hold them.
<!-- #endregion -->

### Your part: a class list, through the DAOs and by one join

**(b)** In a new cell: section 74's class list through the DAOs. In `with counting() as sent, app.connect() as db:`,
take its students' ids with `EnrollmentDAO(db).of_section(74)` and each one's name with `StudentDAO(db).find`; keep
the names, sorted, in `names`. Print the number of names, the first two and the statements sent, in the form
`N students; first [...] | M statements`.

**(c)** Write `class_list(section)`, which returns a section's names, sorted, by one join of `enrollments` and
`students` (Lesson 23's query, with `:id` for the section), on a connection of its own. Count
`joined = class_list(74)` the same way, and print `N students | M statement | the same names: ...`, comparing
`joined` with `names`.

```python
# with counting() as sent, app.connect() as db:
#     ids = ____                           # 74's student ids
#     names = sorted(____)                 # each one's name, through StudentDAO
# print(len(names), "students; first", names[:2], "|", len(sent), "statements")
```

```python
# def class_list(section):
#     """A section's names, sorted: one join."""
#     with app.connect() as db:
#         return ____
#
# with counting() as sent:
#     joined = class_list(74)
# print(len(joined), "students |", len(sent), "statement | the same names:",
#       joined == names)
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
with counting() as sent, app.connect() as db:
    ids = EnrollmentDAO(db).of_section(74)
    names = sorted(StudentDAO(db).find(i).name for i in ids)
print(len(names), "students; first", names[:2], "|", len(sent), "statements")

def class_list(section):
    """A section's names, sorted: one join."""
    with app.connect() as db:
        return db.execute(sqlalchemy.text("""
            SELECT st.name FROM enrollments AS e
            JOIN students AS st ON st.student_id = e.student_id
            WHERE e.section_id = :id ORDER BY st.name"""),
            {"id": section}).scalars().all()

with counting() as sent:
    joined = class_list(74)
print(len(joined), "students |", len(sent), "statement | the same names:",
      joined == names)
~~~

~~~text
13 students; first ['Adriana Aponte', 'Ana Rivera'] | 14 statements
13 students | 1 statement | the same names: True
~~~
</details>

**(a)** The four lines of the expected output above. **(b)** The DAOs sent 14 statements: 1 for the ids, then 1 for
each of the 13 names. **(c)** The join sent 1, with the same 13 names. A DAO holds one table's statements, so a
question over two tables, asked through DAOs, is a statement on one table and then a statement for each row on the
other. [Section 1 of the concept page](l24_concept_dao_orm.qmd#c1-repository) and Step 2 put such a question in one
class, a repository.
<!-- #endregion -->

## Step 2: A repository

A repository is a class for one kind of object the application works with: it builds the whole object from several
tables, and saves it whole. Here the object is `Schedule`, a student's sections in one term, a `@dataclass`.
`ScheduleRepository.get` builds it from `students` (through `StudentDAO`) and from `enrollments` joined with
`sections`; `save` compares the schedule with the one stored, drops the sections it no longer has, and takes each new
one by Lesson 8's rule, with the DAOs' lock and count. The repository works on the connection it is given, so the
code that calls it decides the transaction: the cell saves inside one `app.begin()`. It prints student 1001's schedule
of 2026-08, moves 1001 from section 75 to section 74, and prints the schedule again.

**(a)** Before you run it: write the three lines it will print.

```python
@dataclass
class Schedule:
    """A student's sections in one term: what the portal works with."""
    student_id: int
    name: str
    term: str
    sections: list

class ScheduleRepository:
    """Schedules, read and saved whole, on the connection it is given."""

    def __init__(self, db):
        self.db = db

    def get(self, student_id, term):
        name = StudentDAO(self.db).find(student_id).name
        ids = self.db.execute(sqlalchemy.text("""
            SELECT e.section_id FROM enrollments AS e
            JOIN sections AS s ON s.section_id = e.section_id
            WHERE e.student_id = :st AND s.term = :term ORDER BY 1"""),
            {"st": student_id, "term": term}).scalars().all()
        return Schedule(student_id, name, term, list(ids))

    def save(self, schedule):
        """Drop the sections it no longer has; take new ones by Lesson 8's rule."""
        stored = self.get(schedule.student_id, schedule.term).sections
        sections, enrollments = SectionDAO(self.db), EnrollmentDAO(self.db)
        for section in stored:
            if section not in schedule.sections:
                enrollments.remove(schedule.student_id, section)
        for section in schedule.sections:
            if section not in stored:
                capacity = sections.lock(section)
                if enrollments.count(section) >= capacity:
                    raise SectionFull(section)
                enrollments.add(schedule.student_id, section)

with app.connect() as db:
    print(ScheduleRepository(db).get(1001, "2026-08"))
try:
    with app.begin() as db:                # one transaction for the whole save
        repo = ScheduleRepository(db)
        mine = repo.get(1001, "2026-08")
        mine.sections = [74]               # from section 75 to section 74
        repo.save(mine)
except SectionFull as full:
    print("refused: section", full, "is full")
with app.connect() as db:
    print(ScheduleRepository(db).get(1001, "2026-08"))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
Schedule(student_id=1001, name='Daniel Cruz', term='2026-08', sections=[75])
refused: section 74 is full
Schedule(student_id=1001, name='Daniel Cruz', term='2026-08', sections=[75])
~~~
</details>

Section 74 is full since Step 1, so `save` raised `SectionFull` at section 74, after it had deleted 1001's row in
section 75. The whole save was one transaction, so the delete was undone with it: student 1001 is still in
section 75. The code that moves the student (`mine.sections = [74]`, `repo.save(mine)`) changes a Python object and hands it
back; which rows that means is the repository's job.
<!-- #endregion -->

### Your part: a save refused late, and a second repository

**(b)** In a new cell: in one `with app.begin() as db:`, get 1001's schedule of 2026-08, set its sections to
`[75, 77, 74]` and save it; print the refusal as the cell does. Then read 1001's sections again, on a new connection,
and print them.

**(c)** Write `ClassList`, a `@dataclass` with `section_id`, `title`, `capacity` and `names`, and
`ClassListRepository(db)`, whose `get(section)` builds it with two queries: the section's capacity and its course's
title (a join of `sections` and `courses`), then the names, ordered by name, then by `student_id`. It returns `None`
when no section has that id, without the second query. In `with counting() as sent, app.connect() as db:`, take
`listed`, the class list of section 74, and `missing`, that of section 999; print
`TITLE | capacity C | N students; first [...]`, then `missing` and the statements sent.

```python
# try:
#     with app.begin() as db:
#         ____                             # 1001's schedule, [75, 77, 74], save
# except SectionFull as full:
#     print("refused: section", full, "is full")
# ____                                     # 1001's sections again
```

```python
# @dataclass
# class ClassList:
#     ____
#
# class ClassListRepository:
#
#     def __init__(self, db):
#         self.db = db
#
#     def get(self, section_id):
#         ____                             # two queries; None for no section
#
# with counting() as sent, app.connect() as db:
#     listed = ____
#     missing = ____
# ____                                     # the two lines
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
try:
    with app.begin() as db:
        repo = ScheduleRepository(db)
        mine = repo.get(1001, "2026-08")
        mine.sections = [75, 77, 74]
        repo.save(mine)
except SectionFull as full:
    print("refused: section", full, "is full")
with app.connect() as db:
    print(ScheduleRepository(db).get(1001, "2026-08").sections)

@dataclass
class ClassList:
    """A section's class list: what a roster page works with."""
    section_id: int
    title: str
    capacity: int
    names: list

class ClassListRepository:
    """Class lists, read whole, on the connection it is given."""

    def __init__(self, db):
        self.db = db

    def get(self, section_id):
        head = self.db.execute(sqlalchemy.text("""
            SELECT c.title, s.capacity FROM sections AS s
            JOIN courses AS c ON c.course_code = s.course_code
            WHERE s.section_id = :id"""), {"id": section_id}).one_or_none()
        if head is None:
            return None
        names = self.db.execute(sqlalchemy.text("""
            SELECT st.name FROM enrollments AS e
            JOIN students AS st ON st.student_id = e.student_id
            WHERE e.section_id = :id ORDER BY st.name, st.student_id"""),
            {"id": section_id}).scalars().all()
        return ClassList(section_id, head.title, head.capacity, list(names))

with counting() as sent, app.connect() as db:
    listed = ClassListRepository(db).get(74)
    missing = ClassListRepository(db).get(999)
print(listed.title, "| capacity", listed.capacity, "|", len(listed.names),
      "students; first", listed.names[:2])
print(missing, "|", len(sent), "statements")
~~~

~~~text
refused: section 74 is full
[75]
Databases | capacity 13 | 13 students; first ['Adriana Aponte', 'Ana Rivera']
None | 3 statements
~~~
</details>

**(a)** The three lines of the expected output above. **(b)** Section 77 had a seat, so `save` inserted 1001 there
before it reached section 74; the refusal at 74 undid that `INSERT` with the rest of the transaction, and 1001's
sections are `[75]` again: the save is all or nothing. **(c)** Section 74's class list took 2 statements, the section
with its title and then the names; `get(999)` took 1, since its first query found no row. The page that shows a class
list gets one object, built from four tables by the repository.
<!-- #endregion -->

## Step 3: Classes for the tables

SQLAlchemy's ORM maps each table to a class, a mapped class, and each row to an object of it. `Base`
(`DeclarativeBase`) is the classes' common base; each class names its table in `__tablename__`, and each column is
an attribute typed `Mapped[...]`, `Mapped[str | None]` for a column that may be `NULL`. `mapped_column(primary_key=True)`
marks the key and `ForeignKey(...)` a foreign key. A `relationship()` is an attribute that holds other objects:
`s.course` is a section's `Course`, `s.enrollments` its list of `Enrollment` objects, and `back_populates` ties the
two sides of one relationship (`Section.enrollments` and `Enrollment.section`). The classes describe tables that
already exist. A `Session(app)` borrows a connection from `app`'s pool: `session.get(Section, 74)` reads one row by
its key, and a `select` of the class reads many, run by `session.scalars`. The cell prints section 74 with its
course's title, its students' names, and COMP3201's sections of 2026-08.

**(a)** Before you run it: write the three lines it will print.

```python
class Base(DeclarativeBase):
    pass

class Course(Base):
    __tablename__ = "courses"
    course_code: Mapped[str] = mapped_column(primary_key=True)
    title: Mapped[str]
    credits: Mapped[int]
    prereq_code: Mapped[str | None]

class Student(Base):
    __tablename__ = "students"
    student_id: Mapped[int] = mapped_column(primary_key=True)
    name: Mapped[str]
    email: Mapped[str | None]
    dob: Mapped[date]
    enrollments: Mapped[list["Enrollment"]] = relationship(back_populates="student")

class Section(Base):
    __tablename__ = "sections"
    section_id: Mapped[int] = mapped_column(primary_key=True)
    course_code: Mapped[str] = mapped_column(ForeignKey("courses.course_code"))
    term: Mapped[str]
    emp_id: Mapped[int | None]
    capacity: Mapped[int]
    course: Mapped[Course] = relationship()
    enrollments: Mapped[list["Enrollment"]] = relationship(back_populates="section")

class Enrollment(Base):
    __tablename__ = "enrollments"
    student_id: Mapped[int] = mapped_column(
        ForeignKey("students.student_id"), primary_key=True)
    section_id: Mapped[int] = mapped_column(
        ForeignKey("sections.section_id"), primary_key=True)
    enrolled_on: Mapped[date]
    grade: Mapped[str | None]
    student: Mapped[Student] = relationship(back_populates="enrollments")
    section: Mapped[Section] = relationship(back_populates="enrollments")

with Session(app) as session:
    s74 = session.get(Section, 74)
    print(s74.section_id, s74.course.title, s74.term, s74.capacity)
    names = sorted(e.student.name for e in s74.enrollments)
    print(len(names), "students; first", names[:2])
    comp3201 = (select(Section)
                .where(Section.course_code == "COMP3201",
                       Section.term == "2026-08")
                .order_by(Section.section_id))
    print([s.section_id for s in session.scalars(comp3201)])
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
74 Databases 2026-08 13
13 students; first ['Adriana Aponte', 'Ana Rivera']
[74, 75]
~~~
</details>

The same section 74 as Step 1, now an object: its columns are attributes, and `s74.course.title` and `s74.enrollments`
reach the other tables without a join written in the cell. Reading `s74.course` and `s74.enrollments` for the first
time sent a query each; Step 5 counts them. Defining the four classes sent no statement: they create no table.
COMP3201 has two sections in 2026-08, 74 and 75.
<!-- #endregion -->

### Your part: a student's sections, and a select of your own

**(b)** In a new cell: student 1036's sections of 2026-08, through `session.get(Student, 1036)`, its `enrollments`
and each one's `section`. Print the `(section_id, course_code)` pairs, sorted.

**(c)** Write `small`, a `select` of the sections of 2026-08 with capacity 16 or less, ordered by `section_id`, and
print their ids.

```python
# with Session(app) as session:
#     student = ____
#     print(sorted(____))                  # (section_id, course_code) of 2026-08
```

```python
# with Session(app) as session:
#     small = ____
#     print([s.section_id for s in session.scalars(small)])
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
with Session(app) as session:
    student = session.get(Student, 1036)
    print(sorted((e.section.section_id, e.section.course_code)
                 for e in student.enrollments if e.section.term == "2026-08"))

with Session(app) as session:
    small = (select(Section)
             .where(Section.term == "2026-08", Section.capacity <= 16)
             .order_by(Section.section_id))
    print([s.section_id for s in session.scalars(small)])
~~~

~~~text
[(62, 'BIOL2101'), (87, 'PHYS1101'), (90, 'PHYS3101')]
[62, 63, 65, 73, 74, 77, 78, 81, 86]
~~~
</details>

**(a)** The three lines of the expected output above. **(b)** Lesson 23's schedule of student 1036: the same pairs
as a join of `enrollments` and `sections` gives, read here through two relationships, `student.enrollments` and then
each one's `section`. **(c)** Two conditions in one `where` are joined by `AND`; Step 5 shows the statement.
<!-- #endregion -->

## Step 4: The session

A session records changes instead of sending them. It keeps one object for each row it has read, its identity map:
`session.get` of a key it already holds returns that object. A change to an attribute, a `session.add` or a
`session.delete` is recorded, and sent at the next flush: at `commit()`, or before the session runs a query
(autoflush). The cell reads section 74 twice, sets a grade in student 1001's enrollment in section 75 and commits,
counting the statements at each print. Then `orm_enroll` writes Lesson 8's rule with the ORM, in
`with Session(app) as session, session.begin():`, one transaction that commits at the end of the block and rolls back
when `SectionFull` is raised: `session.get(..., with_for_update=True)` locks the section's row, a `select` of
`func.count()` counts its students, and `session.add` adds the new `Enrollment`. It enrolls student 1003 in section
75, then in section 74.

**(a)** Before you run it: how many statements at each print, and which ones.

```python
with counting() as sent, Session(app) as session:
    first = session.get(Section, 74)
    again = session.get(Section, 74)
    print("one object:", first is again, "| statements:", len(sent))
    row = session.get(Enrollment, (1001, 75))
    row.grade = "A"
    print("grade set | statements:", len(sent))
    session.commit()
    print("committed:", verbs(sent))

def orm_enroll(student, section):
    """Lesson 8's rule in the ORM: lock, count, add; one transaction."""
    with Session(app) as session, session.begin():
        capacity = session.get(Section, section, with_for_update=True).capacity
        taken = session.scalar(select(func.count()).select_from(Enrollment)
                               .where(Enrollment.section_id == section))
        if taken >= capacity:
            raise SectionFull(section)     # begin() rolls it all back
        session.add(Enrollment(student_id=student, section_id=section,
                               enrolled_on=date(2026, 8, 20)))

for student, section in [(1003, 75), (1003, 74)]:
    with counting() as sent:
        try:
            orm_enroll(student, section)
            print(f"Student {student} enrolled in section {section}:", verbs(sent))
        except SectionFull:
            print(f"Section {section} is full:", verbs(sent))
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
one object: True | statements: 1
grade set | statements: 2
committed: ['SELECT', 'SELECT', 'UPDATE']
Student 1003 enrolled in section 75: ['SELECT', 'SELECT', 'INSERT']
Section 74 is full: ['SELECT', 'SELECT']
~~~
</details>

The second `get` found section 74 in the identity map: one object, one statement. The second statement is the `get`
of the enrollment; setting its grade sent nothing, and the `UPDATE` went at `commit()`. `orm_enroll` sent the lock and
the count, then the `INSERT` when the block ended. For section 74, full since Step 1, it raised `SectionFull` after
the two `SELECT`s, and no `INSERT` was sent.
<!-- #endregion -->

### Your part: a move through the session

**(b)** In a new cell: write `orm_move(student, old, new)`, one `with Session(app) as session, session.begin():` that
deletes the student's `Enrollment` in `old` (`session.get`, then `session.delete`), then locks section `new`, counts
its students, and raises `SectionFull` or adds the new row, as `orm_enroll` does. Run `orm_move(1001, 75, 74)`
counted, and print the refusal with `verbs(sent)`. Then, in a new session, print `1001 in 75:` and whether
`session.get(Enrollment, (1001, 75))` is not `None`.

```python
# def orm_move(student, old, new):
#     """Leave old and take a seat in new: one transaction, through the session."""
#     with Session(app) as session, session.begin():
#         ____                             # delete the Enrollment in old
#         ____                             # lock new, count, SectionFull or add
#
# with counting() as sent:
#     try:
#         orm_move(1001, 75, 74)
#     except SectionFull:
#         print("Section 74 is full:", verbs(sent))
# with Session(app) as session:
#     print("1001 in 75:", ____)
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
def orm_move(student, old, new):
    """Leave old and take a seat in new: one transaction, through the session."""
    with Session(app) as session, session.begin():
        session.delete(session.get(Enrollment, (student, old)))
        capacity = session.get(Section, new, with_for_update=True).capacity
        taken = session.scalar(select(func.count()).select_from(Enrollment)
                               .where(Enrollment.section_id == new))
        if taken >= capacity:
            raise SectionFull(new)
        session.add(Enrollment(student_id=student, section_id=new,
                               enrolled_on=date(2026, 8, 20)))

with counting() as sent:
    try:
        orm_move(1001, 75, 74)
    except SectionFull:
        print("Section 74 is full:", verbs(sent))
with Session(app) as session:
    print("1001 in 75:", session.get(Enrollment, (1001, 75)) is not None)
~~~

~~~text
Section 74 is full: ['SELECT', 'DELETE', 'SELECT', 'SELECT']
1001 in 75: True
~~~
</details>

**(a)** The five lines of the expected output above. **(b)** The `DELETE` went second, before the lock's `SELECT`:
`session.get(..., with_for_update=True)` runs a query, and the session flushed the recorded delete first (autoflush).
The refusal rolled the transaction back, `DELETE` included, so student 1001 is still in section 75. The rule is still
Lesson 8's, kept by the lock inside one transaction; the session decides when each statement is sent.
<!-- #endregion -->

## Step 5: What the ORM sends

The ORM sends SQL: each `select` becomes a statement, which the cell shows by compiling it for `app`, as psycopg2 is
given it, with its values apart, as parameters (Lesson 22). A relationship is loaded lazily by default: the first
time a section's `enrollments` is read, the session sends a query for them. `student_counts` reads it for each of
2026-08's sections; with `selectinload(Section.enrollments)`, the session loads the enrollments of all the sections
with one more query, right after the sections. The cell counts both ways, compares their counts, and times them with
`best_of_three`, the shortest of three runs, printed as a verdict.

**(a)** Before you run it: how many statements each way.

```python
term = (select(Section).where(Section.term == "2026-08")
        .order_by(Section.section_id))
sql = term.compile(app)                    # as psycopg2 is given it
print(str(sql).splitlines()[-1])
print(sql.params)

def student_counts(statement):
    """Each section's number of students, through the ORM."""
    with Session(app) as session:
        return [len(s.enrollments) for s in session.scalars(statement)]

def best_of_three(run):
    """The shortest of three runs, in seconds."""
    times = []
    for _ in range(3):
        start = time.perf_counter()
        run()
        times.append(time.perf_counter() - start)
    return min(times)

eager = term.options(selectinload(Section.enrollments))
with counting() as sent_lazy:
    lazy_counts = student_counts(term)
with counting() as sent_eager:
    eager_counts = student_counts(eager)
print("lazy loading:", len(sent_lazy), "statements | selectinload:",
      len(sent_eager))
print("the same counts:", lazy_counts == eager_counts,
      "| first five:", lazy_counts[:5])
share = (best_of_three(lambda: student_counts(eager))
         / best_of_three(lambda: student_counts(term)))
print("selectinload:", "under half the time" if share < 0.5
      else "less time" if share < 1 else "no less time")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
WHERE sections.term = %(term_1)s ORDER BY sections.section_id
{'term_1': '2026-08'}
lazy loading: 31 statements | selectinload: 2
the same counts: True | first five: [11, 15, 15, 22, 14]
selectinload: under half the time
~~~
</details>

The value `'2026-08'` is not in the statement: psycopg2 gets the placeholder `%(term_1)s` and the value apart.
Lazily, 31 statements: 1 for the 30 sections, then 1 for each section's enrollments. With `selectinload`, 2: the
sections, then the enrollments of all of them at once, with the sections' ids in one `IN (...)`. The counts are the
same either way: `selectinload` changes the statements, not the rows that are loaded. On this runtime it also took
under half the time.
<!-- #endregion -->

### Your part: a statement, class lists, and one grouped query

**(b)** In a new cell: `small_ids`, a `select(Section.section_id)` with Step 3 (c)'s `where` and no `order_by`,
compiled for `app`; print its last line and its `params`.

**(c)** Write `class_lists(statement)`, which returns each section's names, sorted, read through `s.enrollments` and
each enrollment's `student`. Run it on `term`, lazily, and on
`both = term.options(selectinload(Section.enrollments).selectinload(Enrollment.student))`, counted each time, and
compare the lists. Then count, by one query, the distinct students enrolled in 2026-08
(`func.count(Enrollment.student_id.distinct())`), and print `N sections | M distinct students`.

**(d)** Write `grouped`, a `select` of each section's id and `func.count(Enrollment.student_id)`, with
`outerjoin(Section.enrollments)`, `group_by` and `order_by` on `section_id`, for 2026-08: the counts by one query. Run
it counted, in a session, and compare its counts with `lazy_counts`.

```python
# small_ids = ____
# sql = small_ids.compile(app)
# ____                                     # its last line, its params
```

```python
# def class_lists(statement):
#     """Each section's names, sorted, through the ORM."""
#     with Session(app) as session:
#         return ____
#
# both = ____
# ____                                     # lazily and with both, counted, compared
# ____                                     # sections, distinct students
```

```python
# grouped = ____
# with counting() as sent, Session(app) as session:
#     ____
# print("one query:", len(sent), "statement | the same counts:", ____)
```

<!-- #region -->
*Your answers, in this text cell:*

**(a)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

~~~python
small_ids = (select(Section.section_id)
             .where(Section.term == "2026-08", Section.capacity <= 16))
sql = small_ids.compile(app)
print(str(sql).splitlines()[-1])
print(sql.params)

def class_lists(statement):
    """Each section's names, sorted, through the ORM."""
    with Session(app) as session:
        return [sorted(e.student.name for e in s.enrollments)
                for s in session.scalars(statement)]

both = term.options(selectinload(Section.enrollments)
                    .selectinload(Enrollment.student))
with counting() as sent_lazy:
    lazy_lists = class_lists(term)
with counting() as sent_both:
    both_lists = class_lists(both)
print("lazy:", len(sent_lazy), "statements | two selectinloads:",
      len(sent_both), "| the same lists:", lazy_lists == both_lists)
with Session(app) as session:
    students = session.scalar(
        select(func.count(Enrollment.student_id.distinct()))
        .select_from(Enrollment).join(Enrollment.section)
        .where(Section.term == "2026-08"))
print(len(lazy_lists), "sections |", students, "distinct students")

grouped = (select(Section.section_id, func.count(Enrollment.student_id))
           .outerjoin(Section.enrollments)
           .where(Section.term == "2026-08")
           .group_by(Section.section_id)
           .order_by(Section.section_id))
with counting() as sent, Session(app) as session:
    counts = [n for _, n in session.execute(grouped)]
print("one query:", len(sent), "statement | the same counts:",
      counts == lazy_counts)
~~~

~~~text
WHERE sections.term = %(term_1)s AND sections.capacity <= %(capacity_1)s
{'term_1': '2026-08', 'capacity_1': 16}
lazy: 265 statements | two selectinloads: 3 | the same lists: True
30 sections | 234 distinct students
one query: 1 statement | the same counts: True
~~~
</details>

**(a)** 31 statements lazily, 2 with `selectinload`. **(b)** The two conditions joined by `AND`, each value a
parameter of its own. **(c)** Lazily, 265 statements: 1 for the 30 sections, 30 for their enrollments, and 234 for
the students, one for each distinct student. A student in two of these sections is loaded once: the identity map
already holds the object the second time. The two `selectinload`s sent 3, sections, enrollments and students, and the
lists are the same. **(d)** One statement for the 30 counts, against 31 lazily and 2 with `selectinload`: the database
counts, and the session makes no `Enrollment` object. The `outerjoin` keeps a section with no student, counted 0,
since `count` of a column skips `NULL`. In 2026-08 no section is empty, so a plain `join` gives the same counts here,
but not on a term with an empty section.
<!-- #endregion -->

## Your Turn

### Exercise 1: One question three ways

The registrar asks for the five sections of 2026-08 with the most students: each one's `section_id`, its course's
title and its number of students, ordered by students, descending, then by `section_id`. Answer it three ways:

- write the query once, as `QUESTION`, with `{mark}` where the term's placeholder goes;
- through psycopg2: `psycopg2.connect(**SETTINGS)` and `%s`, as in Lesson 23 (`by_driver`);
- through `text()` on `app`, with `:term` (`by_core`);
- through the ORM: `fullest`, a `select` with `join(Section.course)`, `outerjoin(Section.enrollments)`, `group_by`,
  `order_by(students.desc(), ...)` and `limit(5)` (`by_orm`).

Compare the three results as lists of tuples, count the statements of the last two, and print the ORM's rows as
`  section S: TITLE, N students`.

**Hint:** fill `QUESTION` with `QUESTION.format(mark="%s")` for psycopg2 and `QUESTION.format(mark=":term")` for
`text()`. In the ORM, label the count, `students = func.count(Enrollment.student_id).label("students")`, so that
`order_by` can use `students.desc()`.

```python
# TODO: QUESTION; by_driver, by_core, fullest and by_orm; compare, count, print
```

<!-- #region -->
<details><summary>Solution</summary>

~~~python
QUESTION = """
    SELECT s.section_id, c.title, count(e.student_id) AS students
    FROM sections AS s
    JOIN courses AS c ON c.course_code = s.course_code
    LEFT JOIN enrollments AS e ON e.section_id = s.section_id
    WHERE s.term = {mark}
    GROUP BY s.section_id, c.title
    ORDER BY students DESC, s.section_id
    LIMIT 5"""

db = psycopg2.connect(**SETTINGS)
try:
    with db.cursor() as cur:
        cur.execute(QUESTION.format(mark="%s"), ("2026-08",))
        by_driver = cur.fetchall()
finally:
    db.close()

with counting() as sent_core, app.connect() as db:
    by_core = [tuple(row) for row in db.execute(
        sqlalchemy.text(QUESTION.format(mark=":term")), {"term": "2026-08"})]

students = func.count(Enrollment.student_id).label("students")
fullest = (select(Section.section_id, Course.title, students)
           .join(Section.course)
           .outerjoin(Section.enrollments)
           .where(Section.term == "2026-08")
           .group_by(Section.section_id, Course.title)
           .order_by(students.desc(), Section.section_id)
           .limit(5))
with counting() as sent_orm, Session(app) as session:
    by_orm = [tuple(row) for row in session.execute(fullest)]

print("the same rows:", by_driver == by_core and by_core == by_orm,
      "| statements:", len(sent_core), len(sent_orm))
for section_id, title, n in by_orm:
    print(f"  section {section_id}: {title}, {n} students")
~~~

~~~text
the same rows: True | statements: 1 1
  section 64: Microbiology, 22 students
  section 79: Precalculus, 19 students
  section 66: Organic Chemistry, 18 students
  section 76: World History, 18 students
  section 89: Electricity, 18 students
~~~
</details>

The same five rows three ways, and one statement for each of the two counted; psycopg2's is not counted, since it
does not go through `app`. The ORM's `select` became one grouped query, like the SQL written by hand. What differs is
what you write: the SQL text with its driver's placeholder, or the classes' attributes. Sections 66, 76 and 89 tie
at 18 students, so `section_id` orders them.
<!-- #endregion -->

### Exercise 2: Four patterns, four uses

**(a)** Make a table of the four patterns of this lab: SQL through `text()`, DAOs, a repository, and the ORM. For each
one: what you wrote, and the statements it sent for section 74's class list or for 2026-08's counts, from the outputs
of Steps 1, 2 and 5. Then choose a pattern, with its reason, for each of these uses:

**(b)** the registrar's ranking of the sections by percent full, with `rank()`;

**(c)** the portal's schedule page, where a student adds and drops sections;

**(d)** an administrator's page that changes one section's capacity;

**(e)** a read-only page of 2026-08's sections, each with its students' names.

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**

**(c)**

**(d)**

**(e)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(a)**

| Pattern | What you write | Statements |
|---|---|---|
| SQL through `text()` | the query, its parameters, its rows | 74's class list: 1 (Step 1 (c)) |
| DAOs | a class for each table, a method for each statement | 74's class list: 14 (Step 1 (b)) |
| A repository | an object, with `get` and `save` over several tables | 74's class list: 2 (Step 2 (c)) |
| The ORM | mapped classes, a session, `get` and `select` | 2026-08's counts: 31 lazily, 2 with `selectinload` (Step 5) |

The ORM's class lists of 2026-08 took 265 statements lazily and 3 with two `selectinload`s; its counts, by one
grouped `select`, 1 (Step 5 (c), (d)). The repository's third statement in Step 2 (c) is `get(999)`.

**(b)** SQL through `text()`: one query, with `rank()` over the percent full. The answer is rows for a report, and no
object is changed.

**(c)** The repository: a schedule is one object the page reads and changes whole, and `save` drops and adds in one
transaction, with Lesson 8's lock (Step 2).

**(d)** The ORM: `session.get(Section, ..., with_for_update=True)`, the new `capacity`, `commit()`. One object, one
row, and its lock held until the commit, so no enrollment takes a seat in between.

**(e)** SQL through `text()`: one statement, `sections` with `LEFT JOIN`s to `enrollments` and `students`. The ORM
needs two `selectinload`s to do it in 3 statements (265 lazily), worth it only if the page also changed objects.
</details>

The ORM writes the SQL for you; how many statements it sends depends on how its relationships are loaded, as Step 5
counted. [Section 4 of the concept page](l24_concept_dao_orm.qmd#c4-choose) chooses by the code above the layer and
the work the database must do.
<!-- #endregion -->

## Summary

- A DAO is a class for one table, made on the connection it is given: several of them on one connection make one
  transaction, as `enroll` did. A question over two tables, asked through DAOs, took 14 statements in Step 1, against
  1 for a join.
- A repository builds a whole object from several tables and saves it whole; the transaction the caller opens makes
  the save all or nothing: in Step 2, the refusal at 74 undid the cell's `DELETE` in 75 and, in your part, the
  `INSERT` in 77.
- SQLAlchemy's ORM maps tables to classes and rows to objects; a session keeps one object for each row it has read
  and sends the changes it records at the flush. In Step 4 the autoflush sent the `DELETE` before the lock, and the
  rollback undid it.
- The ORM sends SQL: `compile` shows the statement and its parameters. Lazily, after the first query, the session
  sends a query for each object's list, and one for each distinct object a one-object relationship reaches (31 and
  265 statements in Step 5); with `selectinload`, one more for each relationship (2 and 3); a grouped query, 1. [Three more things on the concept page](l24_concept_dao_orm.qmd#to-read-later) and
  [the exercise page](l24_exercises_dao_orm.qmd) go on from here.
