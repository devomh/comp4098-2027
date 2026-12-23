# Lesson 22: Data Security and Connectivity: SQL Injection, Parameters and Credentials

## Learning objectives

By the end of this lesson you will be able to:

- **Diagnose** an injection in code that builds a statement from an input: the SQL that reaches the server for that input, and what it returns, changes or refuses (a condition always true, `--`, a number with no quotes, `UNION SELECT`, a second statement), and why. *(Analyze)*
- **Send** inputs to PostgreSQL from Python as parameters: (a) `%s` placeholders with the values in a tuple, checked with `mogrify`; (b) a name or a keyword that an input chooses, taken from a fixed list in the program and never sent as a parameter. *(Apply)*
- **Connect** an application with its credentials out of the code: (a) a connection string's parts, with a password percent-encoded, or the parts given one by one; (b) credentials read from environment variables or from a `.env` file that `.gitignore` keeps out of the repository; (c) a role granted only the privileges its job needs. *(Apply)*
- **Judge** an application's data access (its queries, its credentials, its role's privileges) by what an attack could read or change, choose the fixes and their order, and justify them with the rows measured. *(Evaluate)*

> **Where this sits:** the second lesson of Module 4. Lesson 21 kept a copy of an answer in Redis, in front of the database that holds the data. Until now, every statement your programs sent was written whole by you. This lesson asks what happens when part of a statement comes from a user, and how a program connects to its database without giving away its password or more rights than its job needs. Lesson 23 builds the layer of code through which an application reaches its data.

> **Practice:** Lab --- Data security: injection, parameters and credentials · · Exercises with solutions

> **In class and afterwards.** Start the lab's Setup at the class's opening (about 40 seconds): it installs PostgreSQL on the Colab runtime, loads the university of Lesson 2 into a database `university`, and makes the portal's own role, `portal`, whose password goes to a file `.env` and is printed nowhere. The server takes connections from this machine only: every attack of the lab stays on your runtime. The class goes through Why this matters and sections 1 to 4, with the lab's Steps 1 to 5. Before each quoted Step, a line asks you to run it and to predict its (a) first. This page quotes whole the cells it needs. For afterwards: **Three more things**, the common errors and the frequent question; the lab's two exercises; and the exercise page.

## Why this matters

**One course code, every student.** The lab's portal is a small application on the university's data. Its course page reads a course code from the page's address and asks the database for that course. With `COMP3201` it shows one row, the course *Databases*. Type `x' UNION SELECT name, email FROM students --` in the address instead, and the same page lists 300 rows: every student's name and email. Nothing failed: no error, no warning. The database ran the text it received, and part of that text came from the address.

The constraints of Lesson 7, the transactions of Lesson 8 and the decisions taken on the database in Lesson 21 keep the data right against the statements a program means to send. Here the input writes the statement. This lesson answers four questions: how an input becomes SQL (section 1), how a parameter stops it (section 2), where a password lives (section 3), and what the program's account may do (section 4).

## 1. A query built from text

### An input that ends the text

A program that answers a user puts the user's input into its SQL. Take a toy college's portal, with two tables in PostgreSQL:

``` sql
CREATE TABLE accounts (username TEXT PRIMARY KEY, pin TEXT NOT NULL,
                       student_id INTEGER);
CREATE TABLE grades (student_id INTEGER, course TEXT, grade TEXT,
                     PRIMARY KEY (student_id, course));
```

| username | pin  | student_id |
|----------|------|------------|
| ana      | 4821 | 7          |
| luis     | 9035 | 8          |
| rosa     | 1170 | 9          |

| student_id | course   | grade |
|------------|----------|-------|
| 7          | Biology  | A     |
| 7          | Ecology  | B     |
| 8          | Biology  | C     |
| 8          | Calculus | A     |
| 9          | Ecology  | B     |

Its login builds the SQL with an f-string. `cur` is a psycopg2 cursor on a connection to the college's database in autocommit, as the lab's connections are: each statement is kept as soon as it runs. The program connects on the administrator's account, its password written in the program. `cur.fetchall()` gives the rows the statement returned:

``` python
def login(username, pin):
    """The ids of the accounts with this username and pin, built from text."""
    cur.execute(f"SELECT student_id FROM accounts "
                f"WHERE username = '{username}' AND pin = '{pin}'")
    return [row[0] for row in cur.fetchall()]
```

Each `{...}` is replaced by the variable's text, so the statement is whatever the two inputs make it. Four calls, the SQL each one sends, and the ids it returns; under each statement, a comment line of `^` marks the inputs' characters:

``` sql
-- login("ana", "4821"): 7
SELECT student_id FROM accounts WHERE username = 'ana' AND pin = '4821'
--                                                ^^^             ^^^^
-- login("ana", "0000"): no rows
SELECT student_id FROM accounts WHERE username = 'ana' AND pin = '0000'
--                                                ^^^             ^^^^
-- login("ana' --", "x"): 7
SELECT student_id FROM accounts WHERE username = 'ana' --' AND pin = 'x'
--                                                ^^^^^^^             ^
-- login("' OR '1'='1", "' OR '1'='1"): 7, 8, 9
SELECT student_id FROM accounts
WHERE username = '' OR '1'='1' AND pin = '' OR '1'='1'
--                ^^^^^^^^^^^             ^^^^^^^^^^^
```

The first two are what the program meant: the right pin finds student 7, a wrong one finds no row. In the third, the username is `ana' --`. Its quote, the input's, ends the text `'ana'` that the program opened, and the input goes on outside the quotes, as SQL. `--` makes the rest of the line a comment, so the test of the pin is gone: the condition is `username = 'ana'` alone, and the login answers 7 without checking the pin.

The fourth is OWASP's classic input, `' OR '1'='1`, given as both username and pin. Each copy closes the program's quote at once and adds `OR '1'='1`. `AND` is evaluated before `OR`, so the condition reads

``` sql
WHERE username = ''  OR  ('1'='1' AND pin = '')  OR  '1'='1'
```

and its last part, `'1'='1'`, is true on every row by itself. Like every query on one table, this one takes the rows of `accounts`, keeps those for which `WHERE` is true, then gives their `student_id`: all three accounts, 7, 8 and 9.

This is **SQL injection**: a program that pastes an input into its SQL text lets the input change the statement. The database receives one text and cannot tell the program's part from the input's. Inside quotes, a single quote in the input (not doubled, section 2) ends the text, and what follows is read as SQL.

### Read, change, with the program's rights

`grades_of` puts a student's id where a number goes, with no quotes around it:

``` python
def grades_of(student):
    """A student's courses and grades: the SQL built from text."""
    cur.execute(f"SELECT course, grade FROM grades "
                f"WHERE student_id = {student}")
    return cur.fetchall()
```

An input pasted where a number goes needs no quote: whatever follows the number is SQL already. Three calls:

``` sql
-- grades_of(7): 2 rows
SELECT course, grade FROM grades WHERE student_id = 7
--                                                  ^
-- grades_of("7 OR true"): 5 rows
SELECT course, grade FROM grades WHERE student_id = 7 OR true
--                                                  ^^^^^^^^^
-- grades_of("0 UNION SELECT username, pin FROM accounts"): 3 rows
SELECT course, grade FROM grades WHERE student_id = 0
--                                                  ^
    UNION SELECT username, pin FROM accounts
--  ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
```

`OR` with a condition always true, last in `WHERE`, keeps every row: student 7's two grades become all five. The third input reads another table. `UNION` puts the rows of two queries into one result: both must give as many columns, of types that match, and equal rows are kept once (`UNION ALL` keeps them all). Here the first query gives two text columns, `course` and `grade`, and finds no row, since no grade belongs to a student 0; the second gives two text columns too, `username` and `pin`. The "grades" that come back are every account's username and pin:

| course | grade |
|--------|-------|
| ana    | 4821  |
| luis   | 9035  |
| rosa   | 1170  |

After a `;`, an input can start a second statement. psycopg2 sends the text whole, and PostgreSQL runs both statements in it:

``` sql
-- grades_of("7; UPDATE grades SET grade = 'A' WHERE student_id = 7")
SELECT course, grade FROM grades WHERE student_id = 7;
--                                                  ^^
    UPDATE grades SET grade = 'A' WHERE student_id = 7
--  ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
```

The server answers `UPDATE 2`. psycopg2 keeps the last statement's result, and an `UPDATE` has no rows, so the `cur.fetchall()` in `grades_of` raises the error `no results to fetch`. The change is made all the same, since the connection is in autocommit: student 7's grades now read (Biology, A), (Ecology, A), where Ecology was a B. A second `SELECT` in its place would read another table the same way. No constraint refuses the change, since a grade `'A'` breaks none of the table's rules (Lesson 7). Every statement in the text runs with the rights of the account the program connected as: the server sees that account, not who wrote the text.

The lab's portal does the same on the university. Its functions call the lab's helper `run(db, sql)` (or `run(db, sql, params)`), which prints the text the server received and what came back: the number of rows and the first two, the server's answer, or its refusal. `app` is a connection on the administrator's account, `postgres`. As in Lesson 8, with `autocommit = True` each statement it sends is a transaction of its own, committed when it ends.

Run Step 1 of the lab now; predict its (a) first.

``` python
app = psycopg2.connect("postgresql://postgres:postgres@localhost/university")
app.autocommit = True                      # version 1: the administrator's account

def course_info(db, code):
    """The course page: its SQL built from text (the wrong way)."""
    return run(db, f"SELECT course_code, title FROM courses "
                   f"WHERE course_code = '{code}'")

def my_grades(db, student):
    """A student's sections and grades: the SQL built from text."""
    return run(db, f"""
        SELECT e.section_id, s.term, e.grade
        FROM enrollments AS e JOIN sections AS s ON s.section_id = e.section_id
        WHERE e.student_id = {student} ORDER BY e.section_id""")

course_info(app, "COMP3201")
my_grades(app, 1036)
course_info(app, "x' UNION SELECT name, email FROM students --")
```

``` text
sent: SELECT course_code, title FROM courses WHERE course_code = 'COMP3201'
rows: 1; the first two: [('COMP3201', 'Databases')]
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = 1036 ORDER BY e.section_id
rows: 9; the first two: [(11, '2025-08', 'A'), (28, '2025-08', 'D')]
sent: SELECT course_code, title FROM courses WHERE course_code = 'x' UNION SELECT
  name, email FROM students --'
rows: 300; the first two: [('Adriana Aponte', 'adriana.aponte@campus.example'),
  ('Adriana Figueroa', 'adriana.figueroa@campus.example')]
```

The first two calls are what the portal meant: COMP3201 is *Databases*, and student 1036 has 9 enrollments. The third is this lesson's opening: the same page, 300 rows, every student's name and email. `course_info` puts the code inside quotes, so the input first ends the text with its own quote, then adds a `UNION SELECT` on `students` with two columns, as many as the page's, and `--` turns the program's closing quote into a comment.

Run Step 2 of the lab now; predict its (a) first. `seats_left(74)` is the lab's function for the seats left in section 74 (COMP3201, capacity 13), read from the database.

``` python
print("seats left in 74:", seats_left(74))
my_grades(app, "1036; UPDATE sections SET capacity = 40 WHERE section_id = 74 --")
print("seats left in 74:", seats_left(74))
```

``` text
seats left in 74: 1
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = 1036; UPDATE sections SET
  capacity = 40 WHERE section_id = 74 -- ORDER BY e.section_id
no rows; the server answers UPDATE 1
seats left in 74: 28
```

A page that only reads grades changed a section. The input's `;` ends the program's `SELECT`, the `UPDATE` follows, and `--` turns the program's `ORDER BY` into a comment. The call shows no rows, since the last statement is the `UPDATE`, and the server answers `UPDATE 1`. Section 74 had one seat left and now has 28: seats made from nothing, with no error. Step 2 (c) of the lab takes up why.

## 2. Parameters

### Parameters: a value stays a value

The fix is in how the program gives the input to the database. With a **parameter**, the SQL holds a **placeholder** where a value goes, `%s` for psycopg2, with no quotes around it, and the values are given apart, in a tuple:

``` python
cur.execute(sql, (v1, v2, ...))   # one %s in sql for each value, in order
cur.execute(sql, (value,))        # one value: still a tuple, with its comma
```

The toy's login, with parameters:

``` python
def login(username, pin):
    """The same login, the two inputs given as values."""
    cur.execute("SELECT student_id FROM accounts "
                "WHERE username = %s AND pin = %s", (username, pin))
    return [row[0] for row in cur.fetchall()]
```

psycopg2 writes each value into the SQL as a literal, and sends one text, as before. `cur.mogrify(sql, params)` gives the text it would send, as bytes, without running it; `.decode()` makes it a `str`, as the lab's `run` does. For the third and the fourth input of section 1, with each value's literal marked:

``` sql
-- login("ana' --", "x")
SELECT student_id FROM accounts WHERE username = 'ana'' --' AND pin = 'x'
--                                               ^^^^^^^^^^           ^^^
-- login("' OR '1'='1", "' OR '1'='1")
SELECT student_id FROM accounts
WHERE username = ''' OR ''1''=''1' AND pin = ''' OR ''1''=''1'
--               ^^^^^^^^^^^^^^^^^           ^^^^^^^^^^^^^^^^^
```

Each quote of the input is doubled, which is how SQL writes a quote inside a text, so the text runs on to the quote psycopg2 closed it with. The username compared is the whole input, `ana' --` or `' OR '1'='1`, and no account has that name. The four logins of section 1 now return 1, 0, 0 and 0 rows: only the right pin opens the account.

Each kind of Python value has its literal:

``` python
cur.mogrify("SELECT %s, %s, %s, %s",
            ("O'Neill", 1036, ["Humacao", "Yabucoa"], None)).decode()
```

``` sql
SELECT 'O''Neill', 1036, ARRAY['Humacao','Yabucoa'], NULL
```

A text goes in quotes, its quotes doubled; a number as written; a list as `ARRAY[...]`; `None` as `NULL`. So whatever the input holds is one value, compared or stored, never run. Where an integer goes, a text that is not one is refused. `grades_of` with a parameter:

``` python
def grades_of(student):
    """A student's courses and grades, the student given as one value."""
    cur.execute("SELECT course, grade FROM grades WHERE student_id = %s",
                (student,))
    return cur.fetchall()
```

`grades_of("7 OR true")` sends `WHERE student_id = '7 OR true'`, and the server refuses it: `invalid input syntax for type integer: "7 OR true"`. The text `'7'`, on the other hand, is read as the number 7: `grades_of("7")` returns the same rows as `grades_of(7)`.

A query whose inputs all go in as parameters is a **parameterized query**. The placeholder depends on the library: `%s` in psycopg2; `?` in DuckDB, as in Lesson 21's `seats_left`; `:name` in SQLAlchemy, as in this lab's `seats_left`.

**\`%s\` is not Python\'s \`%\`**

The tuple goes to `cur.execute` as its second argument, and psycopg2 writes each value in. An f-string, or `sql % (x,)`, builds the text in Python first: the input is pasted, as in section 1 (Common errors).

Run Step 3 of the lab now; predict its (a) first.

``` python
def course_info_safe(db, code):
    """The course page with a parameter: the code is sent as one value."""
    return run(db, "SELECT course_code, title FROM courses "
                   "WHERE course_code = %s", (code,))

def my_grades_safe(db, student):
    """A student's sections and grades, the student sent as one value."""
    return run(db, """
        SELECT e.section_id, s.term, e.grade
        FROM enrollments AS e JOIN sections AS s ON s.section_id = e.section_id
        WHERE e.student_id = %s ORDER BY e.section_id""", (student,))

course_info_safe(app, "x' UNION SELECT name, email FROM students --")
my_grades_safe(app, "1036 OR true")
my_grades_safe(app, 1036)
```

``` text
sent: SELECT course_code, title FROM courses WHERE course_code = 'x'' UNION SELECT
  name, email FROM students --'
rows: 0; the first two: []
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = '1036 OR true' ORDER BY
  e.section_id
refused: invalid input syntax for type integer: "1036 OR true"
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = 1036 ORDER BY e.section_id
rows: 9; the first two: [(11, '2025-08', 'A'), (28, '2025-08', 'D')]
```

The opening's input is now one course code, its quote doubled, and no course has that code: 0 rows. `1036 OR true` is refused, a text that is not an integer. The number 1036 still gives its 9 rows: for the inputs the portal meant, the parameters change nothing.

### What a parameter cannot hold

Only values can be parameters. A table's or a column's name, or a keyword such as `DESC`, sent as a parameter becomes a text, and the statement is refused or means something else. The toy's grades, sorted by a column the page chooses:

``` python
cur.execute("SELECT course, grade FROM grades ORDER BY %s", ("grade",))
```

psycopg2 sends `SELECT course, grade FROM grades ORDER BY 'grade'`, and the server refuses it: `non-integer constant in ORDER BY`. `'grade'` is a text, a constant, not the column `grade`.

A name that an input chooses is checked against a fixed list in the program, an **allowlist**, and only then written into the SQL:

``` python
def grades_sorted(column):
    """The toy's grades, sorted by a column the page chooses."""
    if column not in ("course", "grade"):
        raise ValueError(f"cannot sort by {column!r}")
    cur.execute(f"SELECT course, grade FROM grades ORDER BY {column}")
    return cur.fetchall()
```

The f-string writes in one of the two names the program wrote itself; any other input is refused before a statement is built. A name from the program's own list, never from an input, can be written into the SQL the same way: Lesson 7's `load(name)` writes a table's name into `COPY`, and its names come from the program's list of the university's tables. psycopg2's documentation says it in one line: "Only query values should be bound". For names it has a module of its own, `psycopg2.sql`, which this course does not use.

## 3. Credentials

### A connection string

A **connection string** gives in one text what a client needs to reach a database:

``` text
postgresql://user:password@host:port/database
```

You wrote one for MongoDB in Lesson 19, `mongodb://localhost:27017`, and for PostgreSQL in Lesson 7. Written for an account of the program's own, `college_app`, the toy college's string is `postgresql://college_app:s3cret@db.college.example:5432/college` (its password, like every password on this page, is invented). SQLAlchemy's `make_url` reads its parts:

| scheme       | user          | password | host                 | port   | database  |
|--------------|---------------|----------|----------------------|--------|-----------|
| `postgresql` | `college_app` | `s3cret` | `db.college.example` | `5432` | `college` |

SQLAlchemy's string also names the driver, `postgresql+psycopg2://`, as in Lesson 7. Printed, a SQLAlchemy URL hides its password: `postgresql+psycopg2://college_app:***@db.college.example:5432/college`.

The reader splits the string at its punctuation: `:` before the password (and before the port), `@` before the host, `/` before the database. A password that holds `@` is cut at its first `@`, and what follows is read as host, port and database. The password `R@in/2027`, written as it is, gives `postgresql://college_app:R@in/2027@db.college.example:5432/college`, which reads as

| user          | password | host | database                               |
|---------------|----------|------|----------------------------------------|
| `college_app` | `R`      | `in` | `2027@db.college.example:5432/college` |

`quote(password, safe="")`, from Python's `urllib.parse`, percent-encodes such characters: `@` as `%40`, `/` as `%2F`, a space as `%20`. `R@in/2027` becomes `R%40in%2F2027`, which the reader decodes back to the password:

``` python
from urllib.parse import quote

url = (f"postgresql://college_app:{quote(password, safe='')}"
       f"@db.college.example:5432/college")
```

Not `quote_plus`: it writes a space as `+`, which SQLAlchemy and libpq (the C library psycopg2 connects through) keep as `+`. A role `spaced` with the password `Gym day 7`, on the lab's server, through each encoding:

``` text
postgresql://spaced:Gym+day+7@localhost/postgres
postgresql://spaced:Gym%20day%207@localhost/postgres
```

|                                     | `quote_plus` | `quote`         |
|-------------------------------------|--------------|-----------------|
| encoded                             | `Gym+day+7`  | `Gym%20day%207` |
| read back, `make_url(url).password` | `Gym+day+7`  | `Gym day 7`     |
| `psycopg2.connect(url)`             | refused      | connected       |
| a SQLAlchemy engine on `url`        | refused      | connected       |

The refusal is the server's, `FATAL:  password authentication failed for user "spaced"`: the password it was given was `Gym+day+7`. Given its parts one by one, `psycopg2.connect(host=..., dbname=..., user=..., password=...)` needs no encoding, since each part is its own argument; Step 4 connects that way.

### Keeping the password out of the code

**Credentials**, a user and its password, give whoever holds them the account's rights. Written in the code, they go wherever the code goes. The program reads them instead from **environment variables**, values that the running program's process holds by name: `os.environ["NAME"]`. A `.env` file holds `NAME=value` lines, one per variable, and `load_dotenv(".env")`, from the package python-dotenv, copies them into the environment, keeping a variable already set. The lab's Setup wrote such a file, among its lines `PORTAL_PASSWORD`, the role's password, which no cell prints.

The file stays out of the repository. A file `.gitignore` in the project's folder lists what git leaves out, and its line `.env` keeps the file out of what git would add. It does not reach a file already committed: git keeps tracking that one. And a password once committed stays in the history after a later commit removes it. A project under git that kept its password in `config.py` (an invented one), then fixed it; the commits' own messages are left out:

``` console
$ cat config.py
PASSWORD = 's3cret'
$ git add config.py
$ git commit -m "The portal's settings"
$ # config.py's line becomes PASSWORD = os.environ['PORTAL_PASSWORD']
$ git commit -am "Password read from the environment"
$ git show HEAD:config.py
PASSWORD = os.environ['PORTAL_PASSWORD']
$ git show HEAD~1:config.py
PASSWORD = 's3cret'
```

`HEAD` is the last commit and `HEAD~1` the one before it. The history keeps both, so anyone with the repository can read the password: it is changed on the server, and the new one goes only to the environment.

A notebook saves its outputs too: a cell that prints a password keeps it in the `.ipynb` file. Colab's secrets, under the key icon, keep a value out of the notebook; a cell reads one with `google.colab.userdata.get("NAME")`.

Run Step 4 of the lab now; predict its (a) first.

``` python
load_dotenv(".env")                        # the file Setup wrote
web = psycopg2.connect(host=os.environ["PORTAL_HOST"],
                       dbname=os.environ["PORTAL_DB"],
                       user=os.environ["PORTAL_USER"],
                       password=os.environ["PORTAL_PASSWORD"])
web.autocommit = True                      # version 2: the portal's own role
print("connected as", web.info.user, "to", web.info.dbname)
url = sqlalchemy.URL.create(
    "postgresql+psycopg2", username=os.environ["PORTAL_USER"],
    password=os.environ["PORTAL_PASSWORD"], host=os.environ["PORTAL_HOST"],
    database=os.environ["PORTAL_DB"])
print(url)
```

``` text
connected as portal to university
postgresql+psycopg2://portal:***@localhost/university
```

``` python
repo = Path("/tmp/portal")                 # a project folder under git
repo.mkdir(exist_ok=True)
(repo / "app.py").write_text('password = os.environ["PORTAL_PASSWORD"]\n')
(repo / ".env").write_text("PORTAL_PASSWORD=only-in-this-file\n")
(repo / ".gitignore").write_text(".env\n")
subprocess.run(["git", "init", "-q"], cwd=repo)
status = subprocess.run(["git", "status", "--short"], cwd=repo,
                        capture_output=True, text=True)
print(status.stdout.strip())
```

``` text
?? .gitignore
?? app.py
```

The portal now connects as its own role, `portal`, with the four parts read from the environment and none written in the code; the URL that SQLAlchemy prints shows `***` for the password. In the project folder, `git status --short` lists `.gitignore` and `app.py` as new files, marked `??`, and leaves `.env` out of the list.

## 4. Privileges and judgement

### A role with only what its job needs

PostgreSQL checks each statement against the privileges of the **role** it connected as, the server's account. A **privilege** is the right to one action on one table, `SELECT`, `INSERT`, `UPDATE` or `DELETE`. `GRANT` gives privileges and `REVOKE` takes them back:

``` sql
GRANT SELECT ON t1, t2 TO role;      -- also INSERT, UPDATE, DELETE
REVOKE SELECT ON t1 FROM role;
```

A statement that needs a privilege its role lacks is refused, `permission denied for table t`. A table's owner, and a superuser, pass: the administrator's account, `postgres`, is a superuser, and every check lets it through. The toy college's reader is a role `toy_reader` with one privilege, `GRANT SELECT ON grades TO toy_reader`. The three attacks of section 1, through it:

| input to `grades_of` | through `toy_reader` |
|----|----|
| `0 UNION SELECT username, pin FROM accounts` | refused: `permission denied for table accounts` |
| `7; UPDATE grades SET grade = 'A' WHERE student_id = 7` | refused: `permission denied for table grades` |
| `7 OR true` | 5 rows |

The `UNION` needs to read `accounts`, and the second statement to change `grades`: `toy_reader` may do neither. `7 OR true` still reads all five grades. This lesson's privileges are on whole tables, so a role that may read a table reads all its rows: a role limits what an injection reaches by table and action, not by row. The injection itself is stopped by the parameters of section 2. An application's role with only the privileges its job needs, the rule of **least privilege**, limits what any flaw can reach.

Run Step 5 of the lab now; predict its (a) first. `engine` is the lab's SQLAlchemy engine, and `information_schema.role_table_grants` lists the privileges granted on each table.

``` python
with engine.connect() as db:
    for row in db.execute(sqlalchemy.text("""
            SELECT table_name, privilege_type
            FROM information_schema.role_table_grants
            WHERE grantee = 'portal' ORDER BY table_name""")):
        print(*row)
course_info(web, "x' UNION SELECT name, email FROM students --")
my_grades(web, "1036; UPDATE sections SET capacity = 40 WHERE section_id = 74 --")
my_grades(web, "1036 OR true")
```

``` text
courses SELECT
enrollments SELECT
sections SELECT
sent: SELECT course_code, title FROM courses WHERE course_code = 'x' UNION SELECT
  name, email FROM students --'
refused: permission denied for table students
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = 1036; UPDATE sections SET
  capacity = 40 WHERE section_id = 74 -- ORDER BY e.section_id
refused: permission denied for table sections
sent: SELECT e.section_id, s.term, e.grade FROM enrollments AS e JOIN sections AS s
  ON s.section_id = e.section_id WHERE e.student_id = 1036 OR true ORDER BY
  e.section_id
rows: 1388; the first two: [(1, '2025-08', 'A'), (1, '2025-08', 'A')]
```

`portal` holds three privileges, `SELECT` on three tables. The `UNION` on `students` is refused, and so is the `UPDATE` of `sections`: section 74 keeps its last seat. `1036 OR true` still returns 1,388 rows, every enrollment: `portal` may read `enrollments`, so it reads all of it.

### Three fixes, each for its flaw

Each fix answers one flaw. On the toy college's portal:

| flaw | what an attack does | fix | what it leaves |
|----|----|----|----|
| SQL built from text | every grade and pin read, a grade changed | parameters, a fixed list for names | none of these |
| the administrator's account | any table, any change | `toy_reader` | every grade read, until the parameters |
| the password in the code | anyone with the file connects | the environment, `.env`, `.gitignore` | a committed password, to change |

Parameters in every statement, with a fixed list for names, stop injection. A role with only its job's privileges limits what any flaw can read or change. Credentials out of the code and its outputs keep others off the account. None replaces another, so an application's data access is judged on all three, by the rows an attack could read or change. Exercise 2 of the lab does that measurement on the portal: three versions of it, the same attacks on each, and the rows each version lets them read or change.

## Three more things

1.  **Injection on OWASP's list.** The OWASP Top 10:2025 lists injection as A05 (it was third in 2021), with SQL, NoSQL and OS command injection among its kinds. Its advice: "keeping data separate from commands and queries".

2.  **Quotes doubled by hand are no parameter.** Doubling the input's quotes yourself, `username.replace("'", "''")`, stops OWASP's login: it finds 0 rows. It does nothing for `7 OR true`, which has no quote to double: `grades_of` built from text still returns all 5 grades. OWASP calls escaping "error-prone". A parameter makes the input a value of its type, so `7 OR true` where an integer goes is refused.

3.  **An input stored is still an input.** The account (`luis' --`, `5050`, 10), inserted with `INSERT INTO accounts VALUES (%s, %s, %s)`, is stored as typed, quote and all. Later, a pin change builds its SQL from the stored username, `f"UPDATE accounts SET pin = '1111' WHERE username = '{stored}'"`, and sends `UPDATE accounts SET pin = '1111' WHERE username = 'luis' --'`. The server answers `UPDATE 1`, and the pin it changed is luis's: the accounts read `(luis, 1111)` and `(luis' --, 5050)`. A value read from the database goes into SQL as a parameter too.

## Common errors

Errors (1) and (3) paste the input after all; (2), (4) and (5) fail; (6) leaves the password in the notebook's file.

1.  **An f-string inside `cur.execute`.** `cur.execute(f"... WHERE student_id = {student}")` pastes the input as in section 1. Fix: `%s` in the SQL, and the value in the tuple.

2.  **A placeholder in quotes.** `WHERE course = '%s'` with the text `Ecology`: psycopg2 writes the literal `'Ecology'` inside the quotes already there, and sends `SELECT course, grade FROM grades WHERE course = ''Ecology''`. The server refuses it: `syntax error at or near "Ecology"`. Fix: `%s` with no quotes; psycopg2 adds them.

3.  **Python's `%` instead of the tuple.** `cur.execute(sql % (x,))` builds the text in Python before psycopg2 sees it: it pastes the input. psycopg2's documentation says "Never, never, NEVER" of it. Fix: `cur.execute(sql, (x,))`.

4.  **One value without its comma.** In `cur.execute(sql, (7))`, `(7)` is the number 7 in parentheses, not a tuple, and psycopg2 stops: `TypeError: 'int' object does not support indexing`. Fix: `(7,)`.

5.  **A name as a parameter.** `ORDER BY %s` with a column's name sorts by a text constant and is refused; the name comes from a fixed list (What a parameter cannot hold).

6.  **A password printed.** `print(os.environ["PORTAL_PASSWORD"])`, or a connection string built by hand and printed, leaves the password in the notebook's file, saved with its outputs. To see where a connection goes, print `db.info.user`, or SQLAlchemy's URL, which shows `***`.

## A frequent question

**Why not check the input instead?** Checking helps where an input has a form. A student's id is a number: `int("7 OR true")` stops the number attack before any SQL is built, with `ValueError: invalid literal for int() with base 10: '7 OR true'`. But a text must accept quotes, and a name holds them. The toy's `login("d'arcy", "x")`, built from text, is refused, `syntax error at or near "arcy"`, so that student could not log in; with `%s`, `d'arcy` is a name like any other. OWASP says of validation that it is "not a complete defense as many applications require special characters". Check what can be checked, and send every value as a parameter.

## Exercises

- In the lab, after its five steps, two tasks: *a class list* (Exercise 1 of the lab), where you attack a new page of the portal and then fix it with parameters and a fixed list; and *three versions, three attacks* (Exercise 2 of the lab), where you judge the portal's versions by the rows each attack reads or changes.
- In the exercises with solutions, all by hand, on a small shop:
  - *What an input does*: Exercise 1 on the exercise page, the SQL each call sends, and Exercise 2 on the exercise page, which attacks work.
  - *Parameters*: Exercise 3 on the exercise page, the same calls with parameters, and Exercise 4 on the exercise page, a report the page configures.
  - *Credentials and privileges*: Exercise 5 on the exercise page, a connection string part by part, and Exercise 6 on the exercise page, true or false.
  - *Judging an application*: Exercise 7 on the exercise page, MediCita, a clinic's appointments.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **SQL injection** | an input pasted into SQL text | the database receives one text; inside quotes, the input's `'` (not doubled) ends the text; a number needs no quote; `OR` always true, last in `WHERE`, keeps every row; `--` a comment |
| **UNION, a second statement, the program's rights** | what an injection reads or changes | `UNION SELECT`: as many columns, types that match, equal rows once (`UNION ALL` all); after `;`, a second statement, run; psycopg2 returns the last's rows; the program's account's rights; no constraint refuses a change that breaks none |
| **Parameter, placeholder** | every value from an input | `cur.execute(sql, (value,))`, `%s` with no quotes, a tuple even for one; `cur.mogrify(sql, params)` shows the literals; one value, never run; a text that is not an integer refused where one goes; DuckDB `?`, SQLAlchemy `:name` |
| **Allowlist** | a name or a keyword an input chooses | never a parameter; checked against a fixed list in the program, then written into the SQL |
| **Connection string** | reaching a database | `postgresql://user:password@host:port/database`; `quote(password, safe="")`, not `quote_plus`; or `psycopg2.connect(host=..., ...)`, unencoded; SQLAlchemy prints `***` |
| **Credentials, environment variable, `.env`, `.gitignore`** | a user and its password | `os.environ["NAME"]`; `load_dotenv(".env")` keeps a variable already set; `.env` in `.gitignore`; a committed password is changed; none printed |
| **Role, privilege, `GRANT`, least privilege** | what an account may do | `GRANT SELECT ON t1, t2 TO role`; `REVOKE ... FROM role`; `permission denied for table t`; owner and superuser pass; whole tables, all their rows |
| **Judging data access** | an application's queries, credentials and role | parameters and a fixed list; a role with its job's privileges; credentials out of the code; none replaces another; the rows an attack could read or change |

## Key points

- Pasting an input into SQL text lets it become SQL: inside quotes a single quote (not doubled) ends the text, `OR` with a condition always true, last in `WHERE`, keeps every row, `--` drops the rest of the line, `UNION SELECT` adds another table's rows (as many columns, matching types), `;` starts a second statement, which reads or changes data; where a number goes, no quote is needed; all of it runs with the program's rights.
- A parameter sends an input as a value: `%s` in the SQL, no quotes, the values in a tuple, each written in as one literal (`?` in DuckDB, `:name` in SQLAlchemy); the input is one value, never run, and where an integer goes a text that is not one is refused; a name or a keyword is no value: it comes from a fixed list in the program.
- Credentials stay out of the code and its outputs: environment variables, or a `.env` file listed in `.gitignore`; a connection string holds user, password, host, port and database, a password's `@` percent-encoded (`quote(password, safe="")`); a password once committed is in the history, so it is changed; the application's role gets only its job's privileges.
- Judge data access by what an attack could read or change: parameters in every statement, with a fixed list for names, stop injection; a role with only its job's privileges limits what any flaw reaches, by table and action, not by row (this lesson's privileges cover whole tables); credentials out of the code keep the account; none replaces another.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **OWASP:** A05 Injection, OWASP Top 10:2025, injection's kinds and how it is prevented; and the SQL Injection Prevention Cheat Sheet, the defenses against it, from parameters to the account's privileges, with examples in several languages.
- **psycopg2:** Basic module usage, how `cur.execute` takes its parameters, and why the SQL is never built with `%` or `+`.
- **PostgreSQL 16:** Privileges, every privilege, `GRANT` and `REVOKE`, and what an owner may do.
- **python-dotenv:** python-dotenv, the `.env` file's format and `load_dotenv`.
