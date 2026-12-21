---
title: "Lab: Replicas and the CAP Theorem: The Last Seat on Three Servers"
unit: "III"
lesson: 17
type: lab
runtime: colab
tags: [MongoDB, replica set, replication, primary, secondary, election, majority, CAP theorem, write concern, read preference]
difficulty: intermediate
duration: "80 mins"
---

# Lab: Replicas and the CAP Theorem: The Last Seat on Three Servers

**Goal:** keep the university's sections on three MongoDB servers, watch one of them take every write and the others
copy it, stop and start the servers until one is left alone, and see what it does with Lesson 8's last seat: refuse,
or answer an old value. This lab goes with the concept page
[Replicas and the CAP Theorem: The Last Seat on Three Servers](l17_concept_cap_theorem.qmd).

> **How to use this lab:** on the course site this page is a read-only view: it shows the code together with what it printed. To run it, open it in Google Colab and use *File, Save a copy in Drive* before you work. Run the cells in order, from top to bottom. The Setup installs MongoDB, starts three servers and loads the sections, Step 1 reads the three copies and sends a write to the wrong server, Step 2 stops the primary, Step 3 leaves one server alone, Step 4 brings the servers back together, and the two exercises of *Your Turn* leave another server alone and choose, for three jobs, between a refusal and an answer that may be old. In class: the Setup and Steps 1 to 4; afterwards: the two exercises of *Your Turn*. Each Step runs a given cell: predict its part (a) first, in a text cell, then run it, then answer the questions that follow.
>
> [![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/devomh/comp4098-2027/blob/main/u03_nosql/l17_lab_cap_theorem.ipynb)

**Start here:** run the Setup first, at the start of class: it installs MongoDB and starts the servers in about a
minute. Each Step starts where the one before left the servers, so run the Steps in order. The servers end with the
Colab session; to start over, run the Setup again: it stops every server and starts from nothing.

## Setup

The first cell installs MongoDB's server, `mongod`, pinned to version 8.0.40, from MongoDB's own apt repository, and
`pymongo` 4.20.3, its Python client. It takes about 25 seconds.

```python
KEY = "https://www.mongodb.org/static/pgp/server-8.0.asc"
GPG = "/usr/share/keyrings/mongodb-server-8.0.gpg"
REPO = "https://repo.mongodb.org/apt/ubuntu noble/mongodb-org/8.0 multiverse"
LIST = "/etc/apt/sources.list.d/mongodb-8.0.list"
!curl -fsSL {KEY} | gpg --dearmor --yes -o {GPG}
!echo "deb [ signed-by={GPG} ] {REPO}" > {LIST}
!apt-get update -qq > /dev/null 2>&1
!apt-get install -y -qq mongodb-org-server=8.0.40 > /dev/null 2>&1
%pip install -q pymongo==4.20.3
```

<!-- #region -->
The three servers, A, B and C, run on this one machine: each is a program with its own folder for its copy of the
data and its own port (27017, 27018, 27019). Together they are one replica set, named `uni`. The helpers below start
and stop them. Colab gives no way to cut its network, so this lab stops a server instead of cutting it off. For the
servers on the other side, the two look alike: a server that stopped and a server cut off both stop answering
([section 2 of the concept page](l17_concept_cap_theorem.qmd)).

Each helper, in a line:

- `start(name)` and `stop(name)` start and stop one server;
- `one(name)` is a client of that one server, whatever its role;
- `role(name)` gives one server's role (`primary`, `secondary`, `stopped`, or `starting` while it is not ready), and
  `roles()` prints the three;
- `wait_for(name, wanted)` waits until that server has the role `wanted` (`primary` when none is given) and returns
  the seconds it waited;
- `seats(name, section)` reads the seats left in a section from one server's copy (section 74 when none is given);
- `take_seat(section)` is the stored counter of [Lesson 8](../u01_relational/l08_concept_dml_transactions.qmd)'s
  frequent question: it takes a seat if one is left, on the primary, through the whole set;
- `read(section, preference)` reads the seats left through the whole set, from the servers its read preference allows.

You call these helpers and read their bodies, which use MongoDB's own query language (`find_one`, `update_one`, `$gt`,
`$inc`), taught in Lesson 19.
<!-- #endregion -->

```python
import shutil
import subprocess
import time
from pathlib import Path

import duckdb
import requests
from pymongo import MongoClient, ReadPreference
from pymongo.errors import PyMongoError, ServerSelectionTimeoutError

SERVERS = {"A": 27017, "B": 27018, "C": 27019}   # three servers, one machine
running = {}                                      # the servers started, by name

def start(name):
    """Start one server of the replica set uni, with its own folder."""
    folder = Path(f"/tmp/replicas/{name}")
    folder.mkdir(parents=True, exist_ok=True)
    running[name] = subprocess.Popen(
        ["mongod", "--replSet", "uni", "--port", str(SERVERS[name]),
         "--dbpath", str(folder), "--bind_ip", "localhost",
         "--logpath", f"/tmp/replicas/{name}.log", "--logappend"],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)   # it writes its log

def stop(name):
    """Stop one server, as when its machine shuts down."""
    server = running.pop(name)
    server.terminate()
    server.wait()

def one(name):
    """A client of one server only, whatever its role."""
    return MongoClient("localhost", SERVERS[name], directConnection=True,
                       serverSelectionTimeoutMS=2000)

def role(name):
    """primary, secondary, stopped, or starting (not ready yet)."""
    if name not in running:
        return "stopped"
    try:
        with one(name) as client:
            hello = client.admin.command("hello")
    except PyMongoError:
        return "starting"
    if hello["isWritablePrimary"]:
        return "primary"
    return "secondary" if hello.get("secondary") else "starting"

def roles():
    print("   ".join(f"{name}: {role(name)}" for name in SERVERS))

def wait_for(name, wanted="primary", limit=90):
    """Wait until server name is wanted and none is starting; the seconds."""
    began = time.monotonic()
    while time.monotonic() - began < limit:
        states = [role(other) for other in SERVERS]
        if role(name) == wanted and "starting" not in states:
            return time.monotonic() - began
        time.sleep(0.5)
    raise TimeoutError(f"{name} is not {wanted} after {limit} s")

def seats(name, section=74):
    """Seats left in a section, as one server's copy says."""
    with one(name) as client:
        return client.uni.sections.find_one({"_id": section})["seats_left"]

def take_seat(section):
    """Lesson 8's counter: take a seat if one is left, on the primary."""
    try:
        result = uni.sections.update_one(
            {"_id": section, "seats_left": {"$gt": 0}},
            {"$inc": {"seats_left": -1}})
    except ServerSelectionTimeoutError:
        print("refused: no primary")
        return
    print("seat taken" if result.modified_count else "no seat left")

def read(section, preference):
    """Seats left, read through the set where the preference allows."""
    where = {"primary": ReadPreference.PRIMARY,
             "secondaryPreferred": ReadPreference.SECONDARY_PREFERRED}
    sections = uni.sections.with_options(read_preference=where[preference])
    try:
        found = sections.find_one({"_id": section})
    except ServerSelectionTimeoutError:
        print(f"{preference}: refused, no server it may read")
        return
    print(f"{preference}: seats left {found['seats_left']}")
```

<!-- #region -->
The next cell starts the three servers and makes them one replica set. Each server gets a priority: A 3, B 2, C 1.
In an election, the server with the highest priority among those that can be chosen is chosen, so the run is the
same each time you run the lab. The set's first election makes A, the highest, its primary.
<!-- #endregion -->

```python
subprocess.run(["pkill", "-x", "mongod"])        # Setup run again: from nothing
time.sleep(2)
shutil.rmtree("/tmp/replicas", ignore_errors=True)
for name in SERVERS:
    start(name)
time.sleep(3)                                    # a moment to start
MEMBERS = [{"_id": i, "host": f"localhost:{port}", "priority": 3 - i}
           for i, port in enumerate(SERVERS.values())]
with one("A") as client:
    client.admin.command("replSetInitiate", {"_id": "uni", "members": MEMBERS})
print("A primary within 60 s:", wait_for("A") < 60)
roles()
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
A primary within 60 s: True
A: primary   B: secondary   C: secondary
~~~
</details>

One primary, A, and two secondaries: the set is ready to take writes.
<!-- #endregion -->

<!-- #region -->
The last cell of the Setup loads the data. It reads Lesson 2's files of the university, `sections.csv` and
`enrollments.csv`, into DuckDB, and computes each section's seats left with a `LEFT JOIN` and a count, as in
Lessons 11 and 12: a section with no enrollment keeps its whole capacity. Then it stores each section in MongoDB as one
*document*, a set of named values, like a row; Lesson 18 takes documents up. The documents go into the collection
`sections` of the database `uni`, through a client of the whole set, `uni`, which sends each write to the primary.
<!-- #endregion -->

```python
FOLDER = Path("../u01_relational/data/university")   # in the course's folder
URL = "https://raw.githubusercontent.com/devomh/comp4098-2027/main/u01_relational/data/university"
con = duckdb.connect()
for name in ["sections", "enrollments"]:
    path = FOLDER / f"{name}.csv"
    if not path.exists():                                # on Colab
        reply = requests.get(f"{URL}/{name}.csv", timeout=60)
        reply.raise_for_status()
        path = Path(f"/tmp/{name}.csv")
        path.write_bytes(reply.content)
    con.read_csv(str(path)).create(name)
rows = con.sql("""
    SELECT s.section_id, s.course_code, s.term, s.capacity,
           s.capacity - count(e.student_id) AS seats_left
    FROM sections AS s LEFT JOIN enrollments AS e
         ON e.section_id = s.section_id
    GROUP BY s.section_id, s.course_code, s.term, s.capacity
    ORDER BY s.section_id""").fetchall()
uni = MongoClient("mongodb://localhost:27017,localhost:27018,localhost:27019"
                  "/?replicaSet=uni", serverSelectionTimeoutMS=3000).uni
uni.sections.insert_many(
    {"_id": r[0], "course_code": r[1], "term": r[2], "capacity": r[3],
     "seats_left": r[4]} for r in rows)
time.sleep(2)                                    # a moment for B and C to copy
print(uni.sections.count_documents({}), "sections; section 74:")
for field, value in uni.sections.find_one({"_id": 74}).items():
    print(f"    {field}: {value}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
90 sections; section 74:
    _id: 74
    course_code: COMP3201
    term: 2026-08
    capacity: 13
    seats_left: 1
~~~
</details>

All 90 sections are stored. Section 74 is Lesson 8's last seat: COMP3201 in the term 2026-08, 13 seats, 12 taken, 1
left.
<!-- #endregion -->

## Step 1: Three copies, one primary

The cell prints each server's role, then reads section 74 from each server's own copy, through `one(name)`. Last, it
sends a write, one seat taken in section 74, straight to B, a secondary, and prints B's answer.

**(a) Predict first,** in a text cell: which servers answer the read of section 74, and with what? Which server refuses
the write, and why?

```python
roles()
for name in SERVERS:
    print(f"{name}: seats left in section 74: {seats(name)}")
with one("B") as client:                         # a write sent to a secondary
    try:
        client.uni.sections.update_one({"_id": 74},
                                       {"$inc": {"seats_left": -1}})
    except PyMongoError as error:
        print("B refused the write:", str(error).split(",")[0])
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
A: primary   B: secondary   C: secondary
A: seats left in section 74: 1
B: seats left in section 74: 1
C: seats left in section 74: 1
B refused the write: not primary
~~~
</details>

All three servers answer a read, each from its own copy, and the three copies agree: one seat left. The write is
another matter: B refused it with `not primary`. In a replica set only the primary takes writes; B and C copy A's
writes a moment later, in the order A made them.
<!-- #endregion -->

### Your part: another section, and the client of the whole set

**(b)** Section 73, COMP3101 in 2026-08, has 16 seats and 16 enrollments. In a new cell, read the seats left in
section 73 on each server, then take a seat in section 73 with `take_seat`. Predict first, in a text cell: what does
each copy hold, and what does `take_seat` print?

```python
# for name in SERVERS:
#     print(f"{name}: seats left in section 73: {seats(name, ____)}")
# take_seat(____)
```

**(c)** In a text cell: `take_seat` also sends a write. Why does it never meet B's refusal?

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution and expected output</summary>

**(a)** All three answer the read, each with 1 seat left. B refuses the write, with `not primary`: only the primary
takes writes.

**(b)**

~~~python
for name in SERVERS:
    print(f"{name}: seats left in section 73: {seats(name, 73)}")
take_seat(73)
~~~

~~~text
A: seats left in section 73: 0
B: seats left in section 73: 0
C: seats left in section 73: 0
no seat left
~~~

With 16 enrollments for its 16 seats, every copy holds 0 seats left, and the counter takes none.

**(c)** `take_seat` writes through `uni`, a client of the whole set, not of one server. That client finds the primary
itself and sends the write there, so no write of `take_seat` ever goes to a secondary.
</details>
<!-- #endregion -->

## Step 2: The primary stops

The cell stops A, the primary, and waits for another server to be elected. Then Ana and, a moment later, Luis each try
to take section 74's last seat through the whole set, as in Lesson 8. Last, it reads section 74 from B's and C's
copies.

**(a) Predict first,** in a text cell: which server becomes the primary? Does B still hold the sections, which were
loaded through A?

```python
stop("A")
print("a new primary within 30 s:", wait_for("B") < 30)
roles()
print("B: seats left in section 74:", seats("B"))
take_seat(74)                                    # Ana, through the set
take_seat(74)                                    # Luis, a moment later
time.sleep(1)                                    # a moment for C to copy
for name in ["B", "C"]:
    print(f"{name}: seats left in section 74: {seats(name)}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
a new primary within 30 s: True
A: stopped   B: primary   C: secondary
B: seats left in section 74: 1
seat taken
no seat left
B: seats left in section 74: 0
C: seats left in section 74: 0
~~~
</details>

B and C, two of the three servers, still reach each other, and they elected B. B holds section 74 as A loaded it: the
load was acknowledged only once a majority of the servers held it, so the new primary has it. Ana got the seat, Luis
did not, and C copied Ana's take from B.
<!-- #endregion -->

### Your part: the counter, and how many may stop

**(b)** In a text cell: B is a new primary. Why does Luis still get no seat?

**(c)** In a text cell: how many more servers may stop now, with writes still taken? Why?

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(a)** B, whose priority, 2, is the highest of the two servers left: `A: stopped   B: primary   C: secondary`. Yes, B
holds the sections: the load was acknowledged by a majority of the set, so the server elected after A has it.

**(b)** Lesson 8's counter is one `update_one` whose condition, `seats_left > 0`, is checked on the primary, whichever
server it is. Ana's take left 0 on B, so Luis's take finds no section 74 with a seat left: `seat taken`, then
`no seat left`.

**(c)** None. The majority of three servers is two, and two are up: if one more stops, the one left has no majority,
elects no primary, and takes no write.
</details>
<!-- #endregion -->

## Step 3: One server alone

The cell stops C, which leaves B, the primary, alone. Then it stops B too and starts A again, A that was stopped
during Step 2, alone. With A alone, it reads A's copy of section 74, and a third student tries to take the seat at A.
Last come two reads of section 74 through the whole set: one with the read preference `primary`, the default, and one
with `secondaryPreferred`.

**(a) Predict first,** in a text cell: B's role once C stops; then A's role, A's copy of section 74, and what the take
and the two reads give.

```python
stop("C")                                        # B, the primary, left alone
print("B steps down within 30 s:", wait_for("B", "secondary") < 30)
roles()
stop("B")
start("A")                                       # A comes back, alone
wait_for("A", "secondary")
roles()
print("A: seats left in section 74:", seats("A"))
take_seat(74)                                    # a third student, at A
read(74, "primary")
read(74, "secondaryPreferred")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
B steps down within 30 s: True
A: stopped   B: secondary   C: stopped
A: secondary   B: stopped   C: stopped
A: seats left in section 74: 1
refused: no primary
primary: refused, no server it may read
secondaryPreferred: seats left 1
~~~
</details>

B, left alone, stepped down: one server of three is no majority. A, alone, is a secondary too, and its copy still says
1 seat left. The set has no primary, so the take is refused, and so is the read with `primary`. The read with
`secondaryPreferred` answers, from A's copy: 1 seat left.
<!-- #endregion -->

### Your part: the old answer

**(b)** In a text cell: which of A's answers is wrong, and why could A not know?

**(c)** After [section 3 of the concept page](l17_concept_cap_theorem.qmd#c3-cap): in a text cell, suppose A had
sold the seat too, as every server does in the first design of the toy on the concept page. What would section 74
hold once B and C return? And which of CAP's two, consistency or availability, did each read choose?

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**

**(c)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(a)** B steps down: `A: stopped   B: secondary   C: stopped`, since one of three is no majority. Then
`A: secondary   B: stopped   C: stopped`; A's copy holds 1 seat left; the take is refused (`refused: no primary`),
the read with `primary` is refused, and the read with `secondaryPreferred` answers 1.

**(b)** The seats left: 1 is an old value. Ana took the seat in Step 2, while A was stopped, and B and C hold 0. A could
not know: from where A stands, B and C stopped and B and C selling seats look alike, since neither answers it.

**(c)** Under that design, 14 enrolled in a section of 13: two seats sold for the one that was left, as in the toy's
first timeline ([section 2 of the concept page](l17_concept_cap_theorem.qmd)). The read with `primary` chose CAP's
consistency: it was refused rather than answer an old value. The read with `secondaryPreferred` chose availability: it
answered, with an old value.
</details>
<!-- #endregion -->

## Step 4: Back together

The cell starts B and C again, waits for a primary, and reads section 74 from each server's copy.

**(a) Predict first,** in a text cell: which server is the primary at the end, and what does A's copy of section 74
hold?

```python
start("B")
start("C")
print("A primary again within 60 s:", wait_for("A") < 60)
roles()
for name in SERVERS:
    print(f"{name}: seats left in section 74: {seats(name)}")
```

<!-- #region -->
<details><summary>Expected output</summary>

~~~text
A primary again within 60 s: True
A: primary   B: secondary   C: secondary
A: seats left in section 74: 0
B: seats left in section 74: 0
C: seats left in section 74: 0
~~~
</details>

The three copies agree again: 0 seats left, Ana's take included. A, with the highest priority, is the primary again,
and its copy now holds the take it missed while it was stopped.
<!-- #endregion -->

### Your part: who may be elected

**(b)** In a text cell: A has the highest priority. Why could A not be elected while its copy was old?

<!-- #region -->
*Your answers, in this text cell:*

**(a)**

**(b)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution</summary>

**(a)** A, priority 3, and its copy holds 0 seats left: A first copied the seat it missed from B and C, and then it
was elected.

**(b)** B and C vote only for a server whose copy is as new as theirs. A server behind them, elected primary, would
lose the writes it missed, here Ana's seat.
</details>
<!-- #endregion -->

## Your Turn

### Exercise 1: Another server alone

The servers are as Step 4 left them: A the primary, B and C secondaries. This exercise uses section 65, CHEM1101 in
the term 2026-08, with 16 seats and 2 left. Predict first, in a text cell, what each call prints; then run them, one
call a line, in this order:

`stop("C")`; `take_seat(65)`; `stop("A")`; `stop("B")`; `start("C")`; `wait_for("C", "secondary")`; `roles()`;
`seats("C", 65)`, printed; `take_seat(65)`; `read(65, "primary")`; `read(65, "secondaryPreferred")`.

Then answer, in a text cell: how many seats left does C hold in section 65, and how many do A and B hold? Leave C
alone afterwards: Exercise 2 starts there.

```python
# TODO: your code here
```

<!-- #region -->
*Your answers, in this text cell:*

Predictions:

C holds:

A and B hold:
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
stop("C")
take_seat(65)
stop("A")
stop("B")
start("C")
wait_for("C", "secondary")
roles()
print("C: seats left in section 65:", seats("C", 65))
take_seat(65)
read(65, "primary")
read(65, "secondaryPreferred")
~~~

~~~text
seat taken
A: stopped   B: stopped   C: secondary
C: seats left in section 65: 2
refused: no primary
primary: refused, no server it may read
secondaryPreferred: seats left 2
~~~

The first take was made with C stopped, on A and B, two of three, a majority: `seat taken`. With C alone, the take is
refused, the read with `primary` is refused, and the read with `secondaryPreferred` answers 2.

C holds 2 seats left; A and B hold 1. C missed the take while it was stopped, so its 2 is an old value.
</details>
<!-- #endregion -->

### Exercise 2: Which answer for which job

C is alone, as Exercise 1 left it. If you did not finish Exercise 1, run the calls of its solution you have not run
yet (`stop` on a server already stopped raises `KeyError`), or run the Setup and Steps 1 to 4 again, then its solution. Three jobs read or write
section 65:

1. the catalog page, which shows each section's seats left;
2. a student taking a seat;
3. the dean's 7 a.m. count of the sections with seats left, to plan the day.

For each job, during this cut: should it be refused, or answer a value that may be old? With which setting (the write
on the majority's primary, or the read preference `primary` or `secondaryPreferred`), and why? Run each job on section
65 with `read` or `take_seat`, and say what a student or the dean sees.

Last, start A and B, wait for A to be the primary with `wait_for("A")`, give C a moment to copy with `time.sleep(1)`,
and print each server's seats left in section 65.

```python
# TODO: your code here
```

<!-- #region -->
*Your answers, in this text cell:*

**(1)**

**(2)**

**(3)**
<!-- #endregion -->

<!-- #region -->
<details><summary>Solution and expected output</summary>

~~~python
read(65, "secondaryPreferred")                   # (1) the catalog page
take_seat(65)                                    # (2) a student takes a seat
read(65, "primary")                              # (3) the dean's report
start("A")
start("B")
print("A primary again within 60 s:", wait_for("A") < 60)
time.sleep(1)                                    # a moment for C to copy
for name in SERVERS:
    print(f"{name}: seats left in section 65: {seats(name, 65)}")
~~~

~~~text
secondaryPreferred: seats left 2
refused: no primary
primary: refused, no server it may read
A primary again within 60 s: True
A: seats left in section 65: 1
B: seats left in section 65: 1
C: seats left in section 65: 1
~~~

**(1)** The catalog page reads with `secondaryPreferred` and says that its count may be old. A page a student browses
cannot afford to stop answering. During the cut it shows 2 seats left, one more than A and B hold.

**(2)** The take goes to the majority's primary, MongoDB's default for writes: it is refused, and the student sees
`refused: no primary` and tries again once the servers reach each other. A refusal costs a retry; a take on C's side
could give one seat twice.

**(3)** The dean's count reads with `primary`: it is refused, and the count waits for the cut to end. A plan for the
day cannot rest on a count that may have changed.

Once A and B are back, C copies the take it missed: the three copies hold 1 seat left.
</details>
<!-- #endregion -->

## Summary

- A replica set keeps a copy of the data on each of its servers. One server, the primary, takes every write; a
  secondary copies the primary's writes and refuses a write sent to it (`not primary`). A client of the whole set
  finds the primary itself.
- A primary needs a majority of the set: two of three servers here. When the primary stops, the servers left elect
  another if they are a majority; a primary left without a majority steps down.
- Lesson 8's counter keeps its promise across an election: its condition is checked on the primary, whichever
  server it is.
- A server alone cannot tell the others stopped from the others cut off. It refuses writes, refuses a read with
  `primary`, and answers a read with `secondaryPreferred` from its own copy, which may hold an old value.
- During a cut, each read chooses between CAP's consistency (refuse) and availability (answer, maybe old), and the
  writes refuse rather than diverge; choose by what the job cannot afford. Once the servers reach each other again, the copies agree.
- The exercises on [the exercise page](l17_exercises_cap_theorem.qmd) trace the same events by hand. Lesson 18 takes
  up the documents stored here, and Lesson 19 the query language inside the helpers.
