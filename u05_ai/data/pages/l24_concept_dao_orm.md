# Lesson 24: Implementation Patterns: DAOs, Repositories and SQLAlchemy's ORM

## Learning objectives

By the end of this lesson you will be able to:

- **Write** data access in two patterns: (a) DAOs, a class for each table made on the connection it is given, several of them in one transaction for an operation over several tables; (b) a repository that builds a whole object from several tables and saves it whole. *(Apply)*
- **Use** SQLAlchemy's ORM: (a) map the tables to classes with their relationships and read through a session (`get`, `select`, a relationship); (b) change rows through the session's unit of work, Lesson 8's rule kept by a lock in one transaction. *(Apply)*
- **Examine** the SQL the ORM sends: (a) the statement a `select` becomes, and its parameters; (b) the statements counted under lazy loading, `selectinload` and one grouped query, and why they differ. *(Analyze)*
- **Judge** SQL through `text()`, DAOs, a repository and the ORM for a use, by what each writes, the statements it sends and what was measured, and choose. *(Evaluate)*

> **Where this sits:** the last lesson of Module 4. Lesson 23 moved the portal's database code into a layer of operations, one transaction each, on a pool of connections. That layer can be written in more than one way. This lesson writes it by table (DAOs), by the objects the application works with (a repository), and through SQLAlchemy's ORM, which maps tables to classes and writes the SQL itself; and it counts the statements each way sends.

> **Practice:** Lab --- DAOs, repositories and SQLAlchemy's ORM · · Exercises with solutions

> **In class and afterwards.** Start the lab's Setup at the class's opening (about 40 seconds): it installs PostgreSQL on the Colab runtime, makes the database `university` with the four tables of Lesson 2, and Lesson 22's role `portal`, whose password goes to `.env` and is printed nowhere. The class goes through Why this matters and sections 1 to 4, with the lab's Steps 1 to 5. Before each Step, a line asks you to run it and to predict its (a) first; this page quotes whole the cells it needs. For afterwards: **Three more things**, the common errors and the frequent question; the lab's two exercises; and the exercise page.

Lesson 23's layer took Python values and returned Python values; how its functions are organized, and who writes their SQL, is what this lesson is about.

## Why this matters

**30 counts, 31 statements.** The portal shows each of 2026-08's 30 sections with its number of students. Written the plain ORM way, it sends 31 statements to the server; with one option changed, 2. The numbers shown are the same, and the version with 2 statements takes under half the time. Step 5 of the lab measures it.

An ORM writes the SQL for you; how it loads the related rows decides how many statements reach the server. Before the ORM, two ways to organize that code which keep the SQL in your hands. This lesson answers these questions: what a DAO and a repository are, and what each costs (section 1); how a mapped class stands for a table, and what a session does with its objects (section 2); what SQL the ORM sends, and how much of it (section 3); and which pattern suits which code (section 4).

## 1. DAOs and repositories

### A DAO for each table

**A toy college.** Each example on this page starts from these rows, as printed here: three sections, the first one full, three students and four enrollments. What one example changes, the next one does not see. `app` is the toy's engine on PostgreSQL, through psycopg2, made with `sqlalchemy.create_engine`.

``` sql
CREATE TABLE sections (section_id INTEGER PRIMARY KEY, course_code TEXT,
                       capacity INTEGER);
CREATE TABLE students (student_id INTEGER PRIMARY KEY, name TEXT);
CREATE TABLE enrollments (
    student_id INTEGER REFERENCES students (student_id),
    section_id INTEGER REFERENCES sections (section_id),
    PRIMARY KEY (student_id, section_id));
INSERT INTO sections VALUES (1, 'DB', 2), (2, 'DB', 3), (3, 'AI', 2);
INSERT INTO students VALUES (7, 'Ana'), (8, 'Ben'), (9, 'Cruz');
INSERT INTO enrollments VALUES (7, 1), (8, 1), (9, 2), (7, 3);
```

A **data access object (DAO)** is a class for one table. Its methods read and write that table's rows (`find`, `lock`, `count`, `add`, `remove`) through SQL with parameters, and they return rows or values, never a cursor. A DAO is made on the connection it is given: it never opens one of its own. That is Lesson 23's layer, organized by table.

``` python
import sqlalchemy

class SectionDAO:
    """The rows of sections, on the connection it is given."""

    def __init__(self, db):
        self.db = db

    def find(self, section_id):
        return self.db.execute(sqlalchemy.text(
            "SELECT * FROM sections WHERE section_id = :id"),
            {"id": section_id}).one_or_none()

    def lock(self, section_id):
        """The section's capacity, its row locked until the transaction ends."""
        return self.db.execute(sqlalchemy.text(
            "SELECT capacity FROM sections WHERE section_id = :id FOR UPDATE"),
            {"id": section_id}).scalar_one()

class StudentDAO:
    """The rows of students, on the connection it is given."""

    def __init__(self, db):
        self.db = db

    def find(self, student_id):
        return self.db.execute(sqlalchemy.text(
            "SELECT * FROM students WHERE student_id = :id"),
            {"id": student_id}).one_or_none()

class EnrollmentDAO:
    """The rows of enrollments, on the connection it is given."""

    def __init__(self, db):
        self.db = db

    def of_section(self, section_id):
        return self.db.execute(sqlalchemy.text(
            "SELECT student_id FROM enrollments WHERE section_id = :id"
            " ORDER BY student_id"), {"id": section_id}).scalars().all()

    def count(self, section_id):
        return self.db.execute(sqlalchemy.text(
            "SELECT count(*) FROM enrollments WHERE section_id = :id"),
            {"id": section_id}).scalar_one()

    def add(self, student_id, section_id):
        self.db.execute(sqlalchemy.text(
            "INSERT INTO enrollments VALUES (:st, :sec)"),
            {"st": student_id, "sec": section_id})

    def remove(self, student_id, section_id):
        self.db.execute(sqlalchemy.text(
            "DELETE FROM enrollments WHERE student_id = :st AND section_id = :sec"),
            {"st": student_id, "sec": section_id})

with app.connect() as db:
    print(SectionDAO(db).find(1))
    print(SectionDAO(db).find(4))
```

    (1, 'DB', 2)
    None

Each value goes in through SQLAlchemy's `:name` placeholder and a dictionary, Lesson 22's parameter. Each method ends by reading what `execute` returned: `.one_or_none()` gives the one row, or `None` when no row matches; `.scalar_one()` gives the value of the one row there must be, and raises an error when there is none; `.scalars().all()` gives the first column of every row, in a list. (`.rowcount`, on the exercise page, is the number of rows a statement changed.) `find(1)` returns section 1's row; there is no section 4, so `find(4)` returns `None`.

**An operation over several tables shares one connection.** Lesson 8's enrollment locks the section, counts its enrollments and adds one, all in one transaction. With DAOs, that is three DAO calls on the one connection `app.begin()` gives: `begin()` commits when the block ends, and undoes everything when an exception leaves it.

``` python
class SectionFull(Exception):
    """A section with no seat left: the layer's refusal."""

def enroll(student_id, section_id):
    """Lesson 8's rule: lock the section, count, add; one transaction."""
    with app.begin() as db:
        capacity = SectionDAO(db).lock(section_id)
        enrollments = EnrollmentDAO(db)
        if enrollments.count(section_id) >= capacity:
            raise SectionFull(section_id)
        enrollments.add(student_id, section_id)

def enroll_page(student, section):
    try:
        enroll(student, section)
        print(f"Student {student} enrolled in section {section}")
    except SectionFull:
        print(f"Section {section} is full")

enroll_page(9, 1)
enroll_page(9, 3)
```

    Section 1 is full
    Student 9 enrolled in section 3

Section 1 holds 2 students and has capacity 2, so Cruz (9) is refused there; section 3 holds 1 of 2, so Cruz is added.

**Counting what reaches the server.** Two helpers come from the lab's Setup. `counting()` is a `with` block that collects, in a list, every statement `app` sends inside it: SQLAlchemy's event `before_cursor_execute` hands its function `record` each statement just before it is sent. `verbs(sent)` gives each statement's first word (`SELECT`, `INSERT`, `UPDATE`, `DELETE`).

**A join belongs to no DAO.** Section 1's names, from the DAOs, take the section's student ids and then each student's row:

``` python
with counting() as sent, app.connect() as db:
    students = StudentDAO(db)
    names = [students.find(s).name for s in EnrollmentDAO(db).of_section(1)]
print(names, len(sent))

with counting() as sent, app.connect() as db:
    names = db.execute(sqlalchemy.text("""
        SELECT st.name FROM enrollments AS e
        JOIN students AS st ON st.student_id = e.student_id
        WHERE e.section_id = :section ORDER BY e.student_id"""),
        {"section": 1}).scalars().all()
print(names, len(sent))
```

    ['Ana', 'Ben'] 3
    ['Ana', 'Ben'] 1

Through the DAOs, the same two names cost 3 statements: one for the ids, then one for each student. The join gives them in one. A join reads two tables at once, so it belongs to neither table's DAO; built from DAOs, it costs a statement for each row joined in Python.

Run Step 1 of the lab now; predict its (a) first. There the portal's enrollment is written with DAOs on the university.

### A repository of whole objects

The code above a DAO still thinks in tables. A **repository** is a class for one kind of object the application works with, not for one table. Its `get` builds the whole object from the rows of several tables; its `save` writes it whole, removing and adding rows under the rules a write needs. The code above it changes objects and names no table.

The toy's object is a student's schedule. `@dataclass` makes `Schedule` a class of values: Python writes its `__init__` and the way it prints.

``` python
from dataclasses import dataclass

@dataclass
class Schedule:
    """A student's sections: what the application works with."""
    student_id: int
    name: str
    sections: list

class ScheduleRepository:
    """Schedules, read and saved whole, on the connection it is given."""

    def __init__(self, db):
        self.db = db

    def get(self, student_id):
        name = StudentDAO(self.db).find(student_id).name
        ids = self.db.execute(sqlalchemy.text(
            "SELECT section_id FROM enrollments WHERE student_id = :st"
            " ORDER BY 1"), {"st": student_id}).scalars().all()
        return Schedule(student_id, name, list(ids))

    def save(self, schedule):
        """Drop the sections it no longer has; take new ones by Lesson 8's rule."""
        stored = self.get(schedule.student_id).sections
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

with counting() as sent, app.connect() as db:
    print(ScheduleRepository(db).get(7))
print(len(sent))
```

    Schedule(student_id=7, name='Ana', sections=[1, 3])
    2

Ana's schedule takes 2 statements: her name through `StudentDAO`, her section ids by one query. Now Ana moves from section 3 to section 2, and Cruz tries to add section 1:

``` python
with counting() as sent, app.begin() as db:   # one transaction for the save
    repo = ScheduleRepository(db)
    ana = repo.get(7)
    ana.sections = [1, 2]
    repo.save(ana)
print(verbs(sent)[2:])                     # the save's, after get's two

try:
    with app.begin() as db:
        repo = ScheduleRepository(db)
        cruz = repo.get(9)
        cruz.sections = [2, 1]
        repo.save(cruz)
except SectionFull as full:
    print("refused: section", full, "is full")

with app.connect() as db:
    repo = ScheduleRepository(db)
    print(repo.get(7).sections, repo.get(9).sections)
```

    ['SELECT', 'SELECT', 'DELETE', 'SELECT', 'SELECT', 'INSERT']
    refused: section 1 is full
    [1, 2] [2]

Ana's `save` reads her stored schedule (2 `SELECT`s), drops section 3 (`DELETE`), then takes section 2 by Lesson 8's rule: the lock and the count (2 `SELECT`s), then the `INSERT`. Cruz's `save` raises `SectionFull` inside `app.begin()`, so his transaction is undone and his schedule is still `[2]`. The refusal undoes all of the save: had the save dropped a section before the refusal, that `DELETE` would be undone too.

| Pattern | A class for | Its methods |
|----|----|----|
| DAO | one table | that table's rows: `find`, `lock`, `count`, `add`, `remove` |
| Repository | one kind of object, over several tables | whole objects: `get` builds one, `save` writes it whole |

Run Step 2 of the lab now; predict its (a) first. Its repository keeps a student's schedule in one term:

``` python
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

``` text
Schedule(student_id=1001, name='Daniel Cruz', term='2026-08', sections=[75])
refused: section 74 is full
Schedule(student_id=1001, name='Daniel Cruz', term='2026-08', sections=[75])
```

Student 1001 asks to move from section 75 to section 74. The `save` first drops section 75, then finds section 74 full and raises `SectionFull`. Because the whole save ran inside one `app.begin()`, the `DELETE` it had already sent is undone: the schedule read afterwards still holds section 75.

## 2. The ORM and its session

### Classes for tables

DAOs and repositories still hold SQL written by hand. An **object-relational mapper (ORM)** maps a class to a table: each attribute stands for a column, each object for a row, and the ORM writes the SQL that reads and changes them. SQLAlchemy's ORM describes the toy's three tables as three **mapped classes**:

``` python
from sqlalchemy import ForeignKey
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, relationship

class Base(DeclarativeBase):                                       # <1>
    pass

class Student(Base):
    __tablename__ = "students"                                     # <2>
    student_id: Mapped[int] = mapped_column(primary_key=True)      # <3>
    name: Mapped[str]                                              # <4>

class Section(Base):
    __tablename__ = "sections"
    section_id: Mapped[int] = mapped_column(primary_key=True)
    course_code: Mapped[str]
    capacity: Mapped[int]
    enrollments: Mapped[list["Enrollment"]] = relationship(        # <5>
        back_populates="section")

class Enrollment(Base):
    __tablename__ = "enrollments"
    student_id: Mapped[int] = mapped_column(
        ForeignKey("students.student_id"), primary_key=True)       # <6>
    section_id: Mapped[int] = mapped_column(
        ForeignKey("sections.section_id"), primary_key=True)
    student: Mapped["Student"] = relationship()                    # <7>
    section: Mapped["Section"] = relationship(back_populates="enrollments")
```

1.  Every mapped class inherits from one `Base`, which keeps the list of tables they describe.
2.  The table the class stands for.
3.  A column, its Python type in `Mapped[...]`; `mapped_column(primary_key=True)` marks the key.
4.  A column with nothing more to say needs only its name and type.
5.  `relationship()` turns the foreign key of `enrollments` into an attribute of `Section`: `section.enrollments` holds a list of `Enrollment` objects. `back_populates` pairs it with `Enrollment.section`, its other side.
6.  `ForeignKey` names the column a value must be in, Lesson 2's foreign key; the key of `enrollments` is both columns.
7.  `enrollment.student` holds one `Student` object: a plain `relationship()`, with no other side on `Student`.

These classes describe tables that already exist: the toy's `CREATE TABLE` made them, as the lab's Setup made the university's.

| The database | The ORM | In the toy |
|----|----|----|
| table | mapped class | `sections` and `Section` |
| column | attribute | `capacity` |
| row | object | `session.get(Section, 1)` |
| foreign key | relationship attribute | `section.enrollments`, a list; `enrollment.student`, one object |

Reading goes through a session (the next section): `session.get(Section, 1)` returns the object of section 1's row, and its relationships are read like any attribute.

``` python
from sqlalchemy.orm import Session

with counting() as sent, Session(app) as session:
    section = session.get(Section, 1)
    print(section.section_id, section.course_code, section.capacity)
    print([e.student.name for e in section.enrollments])
print(len(sent))
```

    1 DB 2
    ['Ana', 'Ben']
    4

Four statements: the section's row, its enrollments when `section.enrollments` is first read, then each student when `e.student` is first read, Ana's and Ben's. No SQL was written, but the ORM wrote and sent four statements.

Rows chosen by a condition are read with a query. `select(Section).where(...)` builds one (The SQL behind a select shows its SQL); `session.scalars(query)` runs it and gives its objects, and `session.scalar(query)` gives the first column of its first row (a count, or an object for `select(Section)`), or `None` when there is no row. `select(func.count()).select_from(Enrollment)` is SQL's `SELECT count(*) FROM enrollments`, `func.count()` being `count(*)`.

Run Step 3 of the lab now; predict its (a) first. There the university's four tables become classes.

### One object a row; changes sent at the flush

`Session(app)` borrows a connection from the engine's pool for its first statement, as Lesson 23's layer did, and gives it back when the `with` block ends. The session keeps one object for each row it has loaded, by primary key: its **identity map**. Asked by `get`, later in the same transaction, for a row it holds, it returns the same object and sends nothing. Its first statement opens a transaction, which ends at `commit()` or `rollback()`, as psycopg2's does in Lesson 23.

The session also records changes instead of sending them, its **unit of work**: `session.add(obj)`, an attribute set and `session.delete(obj)` send nothing. A **flush** sends what was recorded, as `INSERT`, `UPDATE` and `DELETE` statements. It happens at `commit()`, and before the session runs a query (a `select`, or a `get` of a row not yet loaded), so that the query reads the changes; that second kind is **autoflush**. A statement sent is not yet committed: `rollback()`, or an exception inside `with session.begin():`, undoes it.

A trace on the toy, line by line, its first line taking Lesson 8's lock:

``` python
with counting() as sent, Session(app) as session:
    a = session.get(Section, 1, with_for_update=True)
    b = session.get(Section, 1)
    a.capacity = 3
    print(a is b, b.capacity)
    session.add(Enrollment(student_id=9, section_id=1))
    session.commit()
print(verbs(sent))
```

    True 3
    ['SELECT', 'UPDATE', 'INSERT']

| Line | Statements it sends |
|----|----|
| `a = session.get(Section, 1, with_for_update=True)` | `SELECT` (`... FOR UPDATE`) |
| `b = session.get(Section, 1)` | none: section 1 is in the identity map |
| `a.capacity = 3` | none: recorded |
| `print(a is b, b.capacity)` | none |
| `session.add(Enrollment(student_id=9, section_id=1))` | none: recorded |
| `session.commit()` | `UPDATE`, `INSERT`: the flush, then the commit |

`a` and `b` are the same object, so `b.capacity` is already 3, before anything was sent. Section 1 gets a third seat and Cruz takes it, both in the one transaction that the lock opened. After `commit()` or `rollback()`, the objects are read again from the database at their next use.

Run Step 4 of the lab now; predict its (a) first. It runs the session on the university, and then the last seat in the ORM:

``` python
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

``` text
one object: True | statements: 1
grade set | statements: 2
committed: ['SELECT', 'SELECT', 'UPDATE']
Student 1003 enrolled in section 75: ['SELECT', 'SELECT', 'INSERT']
Section 74 is full: ['SELECT', 'SELECT']
```

The second `get` of section 74 sends nothing: one object, one statement. The enrollment `(1001, 75)` is not yet loaded, so its `get` sends a second `SELECT`; setting its grade sends nothing, and `commit()` flushes it as one `UPDATE`.

`orm_enroll` is Lesson 8's rule in the ORM. `with Session(app) as session, session.begin():` makes the whole function one transaction: committed when the block ends, rolled back when an exception leaves it. Its `get` with `with_for_update=True` locks the section's row (`SELECT ... FOR UPDATE`); the count is a query; when the section is full it raises `SectionFull`, and `begin()` rolls it all back; otherwise `session.add` records the enrollment, and the commit at the block's end flushes it as the `INSERT`. Section 74 is full: two `SELECT`s, and nothing written.

## 3. What the ORM sends

### The SQL behind a select

A query or a flush in the ORM is SQL that the server receives. `select(Section)` is a statement, and printing it shows its SQL, a value compared in `where` shown as a placeholder:

``` python
from sqlalchemy import select

print(select(Section).where(Section.course_code == "DB"))
```

    SELECT sections.section_id, sections.course_code, sections.capacity
    FROM sections
    WHERE sections.course_code = :course_code_1

The ORM wrote the column list, the table and the condition; `"DB"` is not in the text. Compiled for the toy's engine, the placeholder becomes psycopg2's `%(name)s`, and SQLAlchemy keeps the value out of the statement's text, in its parameters:

``` python
sql = select(Section).where(Section.course_code == "DB").compile(app)
print(str(sql).splitlines()[-1])
print(sql.params)
```

    WHERE sections.course_code = %(course_code_1)s
    {'course_code_1': 'DB'}

psycopg2 then writes `'DB'` in as one literal, Lesson 22's parameter. Three values SQLAlchemy writes into the statement's text itself, as keywords: `None`, `True` and `False` compared with `==` become `IS NULL`, `= true` and `= false`. Every query the session runs, and every change a flush sends, is a statement like this one, which `counting()` sees.

### One statement, or one for each object

A relationship is loaded lazily by default, **lazy loading**: the first time it is read on an object, the session sends a `SELECT` for it, unless the one object it names is already in the identity map, or it names none. On many objects that adds up. The toy's three sections, each with its number of students and with its students' names, five ways:

``` python
from sqlalchemy import func
from sqlalchemy.orm import selectinload

sections = select(Section).order_by(Section.section_id)

def student_counts(statement):
    with Session(app) as session:
        return [len(s.enrollments) for s in session.scalars(statement)]

def student_names(statement):
    with Session(app) as session:
        return [[e.student.name for e in s.enrollments]
                for s in session.scalars(statement)]

def counts_by_query():
    with Session(app) as session:
        return session.scalars(
            select(func.count(Enrollment.student_id))
            .select_from(Section).outerjoin(Section.enrollments)
            .group_by(Section.section_id)
            .order_by(Section.section_id)).all()

ways = {
    "counts lazily": lambda: student_counts(sections),
    "counts with selectinload": lambda: student_counts(
        sections.options(selectinload(Section.enrollments))),
    "names lazily": lambda: student_names(sections),
    "names with two selectinloads": lambda: student_names(
        sections.options(selectinload(Section.enrollments)
                         .selectinload(Enrollment.student))),
    "counts by one query": counts_by_query,
}
for way, run in ways.items():
    with counting() as sent:
        answer = run()
    print(f"{way}: {answer}, {len(sent)} statements")
```

    counts lazily: [2, 1, 1], 4 statements
    counts with selectinload: [2, 1, 1], 2 statements
    names lazily: [['Ana', 'Ben'], ['Cruz'], ['Ana']], 7 statements
    names with two selectinloads: [['Ana', 'Ben'], ['Cruz'], ['Ana']], 3 statements
    counts by one query: [2, 1, 1], 1 statements

The answers are the same five times; the statements are not.

- **Lazily**, the counts take one statement for the sections, then one for each section whose `enrollments` is read. In general, in a new session, a list relationship (one-to-many) read on the $n$ objects of a query sends

  $$1 + n$$

  statements: here $n = 3$ and $1 + n = 4$. That is **the N+1 problem**: one query, then one more for each object.

- **The names lazily** also read `e.student`, a one-object relationship (many-to-one). It sends one statement for each distinct student it reaches that is not yet loaded, $m$ of them, so

  $$1 + n + m$$

  in all: here $m = 3$ (Ana, Ben and Cruz) and $1 + 3 + 3 = 7$. Ana is in two enrollments but is loaded once: the second time, she is in the identity map.

- **`.options(selectinload(Section.enrollments))`** loads the list relationship for all the sections at once, in one more statement: $1 + 1 = 2$, for any $n$ from 1 to 500. A second `selectinload`, for `Enrollment.student`, loads the students in one more again, when at least one enrollment names one ($m$ from 1 to 500): $1 + 1 + 1 = 3$.

- **One grouped query** gives the counts in 1 statement, since the question needs only a count.

The second statement `selectinload` sends names the sections' keys in one `IN` list. Its `FROM` and `WHERE` lines, as sent, the `IN` list broken here to fit:

    FROM enrollments
    WHERE enrollments.section_id IN (%(primary_keys_1)s, %(primary_keys_2)s,
                                     %(primary_keys_3)s)

`selectinload` changes the statements, not which rows are loaded. SQLAlchemy has a third way, `joinedload`, which loads a relationship in the same statement as its objects, with a join; this course does not use it.

Run Step 5 of the lab now; predict its (a) first. It measures the hook of this page on the university's 30 sections of 2026-08:

``` python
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

``` text
WHERE sections.term = %(term_1)s ORDER BY sections.section_id
{'term_1': '2026-08'}
lazy loading: 31 statements | selectinload: 2
the same counts: True | first five: [11, 15, 15, 22, 14]
selectinload: under half the time
```

The term is a placeholder, `%(term_1)s`, its value `'2026-08'` in the parameters. With $n = 30$ sections, lazy loading sends $1 + n = 31$ statements and `selectinload` 2, and the counts are the same. Each statement is a round trip to the server, so the 29 statements saved show in the time: with `selectinload`, under half of it.

## 4. Choosing a pattern

### Which pattern for which code

Choose by the code above the layer and the work the database must do. On the toy, each way, with the statements it sent on this page:

| Pattern | What you write | Statements on the toy | Where it fits |
|----|----|----|----|
| SQL through `text()` | the SQL | 1: section 1's names | an answer one query gives: a report, a ranking |
| DAOs | a class a table | 3: section 1's ids, then Ana, Ben | operations on one table's rows |
| Repository | a class a kind of object | 2, for another question: Ana's schedule | objects changed whole, over several tables |
| The ORM | mapped classes | 4, lazily: section 1, its enrollments, Ana, Ben | objects read and changed one at a time, loading chosen |

In each of them, Lesson 8's rule keeps its lock and its one transaction: `lock` in the DAOs, the repository's `save` in one `app.begin()`, `with_for_update=True` in the ORM. They are four ways to write Lesson 23's layer, and an application may use several of them on one engine: the ORM for the pages that change objects, SQL through `text()` for its reports. Exercise 2 of the lab asks you to choose for the portal's uses. The final project's data access layer is written in one of these patterns, chosen the same way.

## Three more things

**1. The ORM does not lock what it reads.** Two sessions each read section 2 (capacity 3) and each set `capacity = capacity + 1` in Python; the first commits first. The capacity ends at 4, not 5: the second session wrote 4 over the first's 4, and one change was lost. The fix is Lesson 8's: lock the row when reading it (`session.get(Section, 2, with_for_update=True)`), or let the server add, in one `UPDATE sections SET capacity = capacity + 1 WHERE section_id = 2`.

**2. `selectinload` works in batches.** Its `IN` list holds at most 500 keys, so it sends one `IN` statement for each 500 objects. Add sections 4 to 600 to the toy, with no enrollments: the counts with `selectinload` take 3 statements for the 600 sections, one for the sections and two `IN` statements.

**3. A class must match its table.** SQLAlchemy does not compare a class with its table when the class is defined. A class that maps `sections` with an attribute `seats` where the table has `capacity` is accepted; the first `get` through it raises `ProgrammingError`, whose first line is `column sections.seats does not exist`. `Base.metadata.create_all(app)` would make tables from the classes, but the portal's role `portal` may not create tables: here the classes describe tables that Setup made.

## Common errors

1.  **A DAO method that opens its own transaction.** If `EnrollmentDAO.remove` ran in its own `with app.begin()`, the repository's `save` would be two transactions, like Lesson 23's `move_apart`. Cruz moving from section 2 to the full section 1 would lose section 2 (its `DELETE` committed) and be refused section 1: left with no section at all. *Fix:* a DAO uses the connection it is given; the operation opens the one transaction.
2.  **`enroll` in the ORM without `with_for_update`.** Two sessions read section 3 (one seat left), both count 1 of 2, and both add a student: 3 students in a section of 2, Lesson 8's two sessions again. *Fix:* `session.get(Section, section, with_for_update=True)`, as `orm_enroll` does.
3.  **A relationship read in a loop, lazily.** `for s in sections: len(s.enrollments)` looks like one query; on $n$ sections it sends $1 + n$ statements. *Fix:* `.options(selectinload(Section.enrollments))`, or one grouped query when only a count is needed.
4.  **`session.add` taken for a write.** `add` records the object; nothing is sent until the flush, and nothing is kept if the session closes without `commit()`. *Fix:* `session.commit()`, or `with session.begin():`, which commits at its end.
5.  **A relationship read after the session closed.** A section loaded inside `with Session(app) as session:` whose `enrollments` were not read there raises `DetachedInstanceError` when they are read after the block: the object has no session to load them with. *Fix:* read it inside the block, or load it there with `selectinload`.

## A frequent question

**Does the ORM make SQL unnecessary?** No: it writes SQL for you, which you read and count. A report is often clearer as SQL. The toy's counts by one query, first as SQL through `text()`:

``` python
with app.connect() as db:
    print(db.execute(sqlalchemy.text("""
        SELECT count(e.student_id) FROM sections AS s
        LEFT JOIN enrollments AS e ON e.section_id = s.section_id
        GROUP BY s.section_id ORDER BY s.section_id""")).scalars().all())
```

then as the ORM's `select`:

``` python
with Session(app) as session:
    print(session.scalars(
        select(func.count(Enrollment.student_id))
        .select_from(Section).outerjoin(Section.enrollments)
        .group_by(Section.section_id)
        .order_by(Section.section_id)).all())
```

Both print `[2, 1, 1]`. To write the ORM's version you must already know the SQL: the `LEFT JOIN` (`outerjoin`) that keeps a section with no enrollments, the `GROUP BY`, and `count` of a column, which gives that section a count of 0 where `count(*)` would give it 1. The SQL is the shorter to read. Exercise 1 of the lab asks one question three ways and compares them. The ORM can write more than this, window functions included (`func.rank().over(...)`); and other ORMs, such as Django's ORM and SQLModel, rest on the same ideas: mapped classes, a session or its like, and SQL that is still sent and can be counted.

## Exercises

- In the lab, after its five steps, two tasks: *one question three ways* (Exercise 1 of the lab), where you answer one question through the driver, through `text()` and through the ORM; and *four patterns, four uses* (Exercise 2 of the lab), where you choose a pattern for each of the portal's uses.
- In the exercises with solutions, all by hand, on a small shop:
  - *DAOs and repositories*: Exercise 1 on the exercise page, a DAO for products and a sale over two DAOs in one transaction, and Exercise 2 on the exercise page, a repository for orders.
  - *The ORM and its session*: Exercise 3 on the exercise page, the shop as classes, and Exercise 4 on the exercise page, a session, line by line.
  - *Counting statements*: Exercise 5 on the exercise page, counting statements, and Exercise 6 on the exercise page, true or false.
  - *Choosing a pattern*: Exercise 7 on the exercise page, ToolShare, a tool library.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Data access object (DAO)** | operations on one table's rows | a class for one table, made on the connection it is given: `find`, `lock`, `count`, `add`, `remove`, SQL with parameters, rows or values returned; an operation over several tables uses several DAOs on one connection, one transaction; a join belongs to no DAO |
| **Repository** | the application changes whole objects that span tables | a class for one kind of object: `get` builds it from several tables, `save` writes it whole under the rules; its `save` in the transaction of the connection it is given, so a refusal undoes all of it |
| **ORM, mapped class** | code that works with objects | `class Section(Base)`, `__tablename__`, `Mapped[int]`, `mapped_column(primary_key=True)`, `ForeignKey(...)`; `relationship()` turns a foreign key into an attribute: `section.enrollments`, a list; `enrollment.student`, one object |
| **Session, identity map** | every read and write through the ORM | `Session(engine)` borrows a pooled connection; one object for each row loaded, by primary key: a second `get` sends nothing; a transaction from its first statement to `commit()` or `rollback()` |
| **Unit of work, flush** | changing rows through the ORM | `add`, an attribute set and `delete` send nothing; a flush sends them, at `commit()` and before a query (autoflush); `rollback()` undoes what was sent |
| **The SQL a select sends** | reading what the ORM writes | `print(select(...))`: a placeholder `:name`; compiled for psycopg2, `%(name)s`, the value in its parameters; `before_cursor_execute` counts the statements |
| **Lazy loading, N+1, `selectinload`** | a relationship read on many objects | lazily: $1 + n$ for a list, one more for each distinct object a one-object relationship reaches; `selectinload`: one more statement ($n$ from 1 to 500); a count: one grouped query; the same answers |
| **Choosing a pattern** | writing the data access layer | `text()` for an answer one query gives; DAOs for one table's rows; a repository for whole objects; the ORM for objects one at a time, loading chosen; the lock and one transaction in each |

## Key points

- A DAO reads and writes one table's rows on the connection it is given; an operation over several tables, such as an enrollment, uses several DAOs on one connection, the section's row locked, in one transaction; a repository builds a whole object from several tables and saves it whole in one transaction, so a refusal raised out of it undoes all of it.
- A session keeps one object for each row it loaded and records changes: `add`, an attribute set and `delete` send nothing; a flush sends them, at `commit()` or before the session's next query to the database, and `rollback()` undoes what was sent.
- In a new session, a list relationship read lazily costs a statement for each object it is read on, 1 + n for n objects, a one-object relationship one for each distinct object it reaches not yet loaded; `selectinload` makes the list relationship 2 statements in all (n from 1 to 500), and the one-object one a single statement more when at least one object names one (m from 1 to 500); the rows are the same, so count the statements.
- Choose the pattern by the code and the work: SQL for an answer one query gives, DAOs for one table's rows, a repository for whole objects that span tables, the ORM for objects read and changed one at a time through their relationships, their loading chosen; the last seat still needs its lock in one transaction.

## Where to go deeper

Optional: what the exercises need is on this page.

- **SQLAlchemy 2.0, ORM Quick Start:** mapped classes, a session, `select` and relationships, from the library's authors.
- **SQLAlchemy 2.0, Relationship Loading Techniques:** lazy loading, `selectinload`, `joinedload` and the others, each with the SQL it sends.
- **Martin Fowler, Repository:** the pattern as first catalogued, in *Patterns of Enterprise Application Architecture*.
