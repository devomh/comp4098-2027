# Lesson 17: Replicas and the CAP Theorem: The Last Seat on Three Servers

## Learning objectives

By the end of this lesson you will be able to:

- **Trace** a replica set: (a) which server takes a write, which servers copy it, and what a read on each server answers; (b) work out the majority of $n$ servers, how many of them may stop or be cut off with writes still taken, and which side of a cut can elect a primary. *(Apply)*
- **Predict**, step by step, what a replica set does through stops, starts and cuts: the primary after each event, each write taken or refused, each read's answer (the latest value, an old one, or a refusal), and the copies once the servers reach each other again. *(Apply)*
- **Explain** by the CAP theorem why, during a cut, a request to a replicated database may be refused or a read may answer an old value, and why no setting rules out both; tell CAP's consistency from ACID's (Lesson 1); and diagnose an old answer or a refusal by the setting and the side of the cut that gave it. *(Analyze)*
- **Choose**, for each job, between a refusal and a possibly old answer during a cut, with the setting that gives it (the write on the majority's primary, the read preference), and justify the choice by what the job cannot afford. *(Evaluate)*

> **Where this sits:** the first lesson of Module 3. Lesson 16 measured two engines, each on one server; this lesson keeps one database on three servers, and Lesson 18 takes up the documents they store.

> **Practice:** Lab --- Replicas and the CAP theorem · · Exercises with solutions

> **In class and afterwards.** Start the lab's Setup at the class's opening: it installs MongoDB and starts three servers in about a minute. The class goes through Why this matters and sections 1 to 4, with the lab's Steps 1 to 4. Before each quoted Step, a line asks you to run it: predict its (a) first, then run it, then read on. This page quotes whole the cells it needs. For afterwards: **Three more things**, the common errors and the frequent question; the lab's two exercises; and the exercise page.

Lesson 16 closed Module 2 by timing PostgreSQL and DuckDB, each on one machine; this lesson keeps one database on three servers and asks what happens when they stop answering each other.

## Why this matters

**One seat, three servers.** Lesson 8 kept the last seat of section 74 on one PostgreSQL server, and its rules kept two students from both taking it. But a server can stop, and while it is stopped nothing answers: no student enrolls, no professor reads a class list. So a registrar keeps the sections on several servers, and then a new kind of question appears:

**"Stop two of the three servers that hold the university's sections, and the one left still answers that section 74 has one seat left, and refuses to sell it."** In Step 3 of the lab, server A, alone, answers 1 seat left, while the other two servers hold 0: the seat was taken while A was stopped.

Which copy is "the" number of seats left? Who may sell the last seat? And what should a server cut off from the others do: answer, or refuse? Data that must keep answering is kept on several servers; then the copies can disagree, and a server cut off from the others must choose between answering and refusing. Four questions for this lesson: how the copies are kept (section 1), what a cut does (section 2), what the CAP theorem says about it (section 3), and which choice suits which job (section 4).

## 1. Copies on several servers

### Three copies, one primary

**Why copies.** Lesson 7's PostgreSQL is one server: when it stops, every answer stops with it. The remedy is to keep the same data on several servers, so that when one stops another still answers.

A **replica set** keeps copies of one database on several servers, its *replicas*. One of them, the **primary**, takes every write. The others, the **secondaries**, copy the primary's writes in the order it made them, a moment later. A read can go to any server; a write goes only to the primary, and a secondary refuses a write sent to it with `not primary`. A client of the whole set finds the primary itself: a program that writes "take a seat" does not need to know which server is the primary now.

These are Lesson 5's copies: one fact, section 74's seats left, stored in several places, which can disagree. The difference is who keeps them in step: the servers themselves, after each write, not a rebuild you run (Lesson 6) or a `COPY` you run (Lesson 10). The lab's servers run MongoDB, and each section is stored as one *document*, a set of named values, like a row; Lesson 18 takes documents up.

**The toy.** Section 74 has one seat left (12 enrolled of 13) on three servers A, B and C, and A is the primary. Ana takes the seat; nobody else does anything. Each cell is what happens at that server, and the seats left it holds:

| Moment | A (primary) | B (secondary) | C (secondary) |
|----|----|----|----|
| 1 | 1 seat left | 1 seat left | 1 seat left |
| 2 | A takes Ana's seat: 0 left | 1 seat left | 1 seat left |
| 3 | 0 left; the write is acknowledged: Ana sees "seat taken" | copies Ana's take: 0 left | 1 seat left; a read gives 1 |
| 4 | 0 left | 0 left | copies Ana's take: 0 left |

The seats left on A, B and C go 1 1 1, then 0 1 1, then 0 0 1, then 0 0 0. Ana's write is **acknowledged** (reported done to her) at moment 3, once 2 of the 3 servers hold it; section 3 says why MongoDB waits for that. A read at C at moment 3 answers 1: C has not copied the take yet, so its answer is an old value for a moment. Without a cut, the copies agree again at moment 4.

Run Step 1 of the lab now; predict its (a) first.

``` python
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

``` text
A: primary   B: secondary   C: secondary
A: seats left in section 74: 1
B: seats left in section 74: 1
C: seats left in section 74: 1
B refused the write: not primary
```

The lab's three servers, as the toy's: A is the primary, B and C are secondaries. Setup loaded the sections through A, and each server's own copy (`seats(name)` asks that server alone) holds the same 1 seat left in section 74. The last line is B's answer to a write sent straight to it: `not primary`. B holds the data and answers reads, but it takes no write.

### An election by majority

When the primary stops, someone else must take the writes. The servers still running choose one: an **election**. The rule is a **majority**: a primary needs a majority of the set's $n$ servers, itself included, that is, half of $n$ rounded down, plus one:

$$
m = \left\lfloor \frac{n}{2} \right\rfloor + 1
$$

When the primary stops or is cut off, the servers that still reach each other elect a new one among themselves if they are at least $m$; and a primary that no longer reaches $m$ servers, itself included, steps down. In the toy, A stops: B and C are 2 of 3 servers, and $m = \lfloor 3/2 \rfloor + 1 = 2$, so they are a majority, and they elect B. (In the lab, B is chosen over C because the lab gives A, B and C the priorities 3, 2 and 1, and the highest that can be chosen is chosen, so the run is the same each time.)

So the set takes writes, after an election if it lost its primary, while $m$ of its servers reach each other. Up to $n - m$ of them may stop or be cut off:

$$
n - m = \left\lfloor \frac{n - 1}{2} \right\rfloor
$$

| $n$ servers | majority $m$ | may stop or be cut off, $n - m$ |
|-------------|--------------|---------------------------------|
| 1           | 1            | 0                               |
| 2           | 2            | 0                               |
| 3           | 2            | 1                               |
| 4           | 3            | 1                               |
| 5           | 3            | 2                               |

One server tolerates no stop, and two tolerate none either: two servers need both for a majority. Three tolerate one; four still only one, since a fourth server raises the majority from 2 to 3; five tolerate two. **A fourth server adds no tolerance to three:** that is why an odd number of servers is the better choice.

**At most one side of a cut can elect a primary.** Two sides, each of $m$ servers, would need $2m$ servers, and $2m > n$: since $\lfloor n/2 \rfloor \ge (n - 1)/2$, $2m \ge (n - 1) + 2 = n + 1$. With three servers cut into A and B, C, only B and C's side has $m = 2$ servers.

Run Step 2 of the lab now; predict its (a) first.

``` python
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

``` text
a new primary within 30 s: True
A: stopped   B: primary   C: secondary
B: seats left in section 74: 1
seat taken
no seat left
B: seats left in section 74: 0
C: seats left in section 74: 0
```

A stopped, and B and C, a majority, elected B within 30 seconds. The sections loaded through A are still there on B: 1 seat left. Ana's `take_seat(74)`, through the set, found the new primary itself and took the seat; Luis's, a moment later, got "no seat left". That is Lesson 8's condition, a seat taken only if one is left, held here by one `update_one` on the primary: its filter asks for `seats_left` above 0 and its change takes one away, in one operation on one server. A second later C had copied the take: 0 on both.

The other half of the rule, a primary that reaches no majority steps down, shows in the first lines of Step 3, quoted in section 2.

## 2. When the network is cut

A server can also keep running while the network between it and the others fails. A **network partition**, a *cut* from here on, splits the servers into sides whose messages do not reach each other, while each side runs and answers its own clients. Inside a side, nothing looks wrong, except that the other servers do not answer.

**A server cannot tell a stopped server from a cut-off one:** neither answers it. So the servers on one side of a cut cannot know whether the others stopped or are still running, and taking writes, on their side.

**The toy, cut.** Again section 74 has one seat left on A, B and C, A the primary. The network is cut between A and B, C. Ana is a student on A's side, Luis on B's side, and each tries to take the seat. Two designs, each traced from one seat left on all three.

*Every server takes writes.* Each side takes the writes its clients send:

| Moment | A's side (A) | B's side (B, C) |
|----|----|----|
| 1 | the cut: A reaches neither B nor C | the cut: B and C reach each other, not A |
| 2 | Ana's take gives "taken": 0 left on A | 1 seat left on B and C |
| 3 | 0 left on A | Luis's take gives "taken": 0 left on B and C |
| 4 | the cut heals: 14 enrolled of 13 seats | the cut heals: 14 enrolled of 13 seats |

Both takes were taken, and once the cut heals the section has $12 + 2 = 14$ students for 13 seats. This is Lesson 8's race, between servers: each side checked that a seat was left, and it was, on that side's copy. No lock helps here: a lock on one server holds nothing on another, and no message crosses the cut. If every side took writes, the last seat could be sold once on each side.

*A majority's primary takes writes* (MongoDB's design). A side takes writes only if it has a primary, and only a majority elects one. Ana also reads the seats left twice, with two of MongoDB's read preferences: `primary` reads only the primary; `secondaryPreferred` allows a secondary's copy; section 3 says more.

| Moment | A's side (A) | B's side (B, C) |
|----|----|----|
| 1 | the cut: A, the primary, reaches 1 of 3 servers | the cut: B and C, 2 of 3, a majority |
| 2 | A steps down: a secondary | B and C elect B |
| 3 | after A steps down, Ana's take gives "refused: no primary" | 1 seat left on B and C |
| 4 | 1 seat left on A | Luis's take gives "taken": 0 left on B, then on C |
| 5 | Ana's read with `primary` gives "refused" | 0 left on B and C |
| 6 | Ana's read with `secondaryPreferred` gives 1, A's copy | 0 left on B and C |
| 7 | the cut heals: A copies Luis's take; 13 enrolled of 13 seats | the cut heals: 13 enrolled of 13 seats |

Ana's take is refused, Luis's is taken, and once the cut heals the section has $12 + 1 = 13$ students for 13 seats. Ana's two reads, in Step 3's order, are the two ways a read can go on a side with no primary: refused, or answered from the copy there, 1 seat left, which by moment 6 is an old value. And a take Ana sent before A stepped down would not be acknowledged either: the default write waits until a majority holds it (section 3), and A cannot reach one.

*Figure: During a cut, only the side with a majority keeps a primary; on the other, once its old primary has stepped down, writes are refused, and a read gets the old copy only when it allows a secondary.*

The figure is the second design at moment 4: B, the majority's primary, took Luis's seat and C copied it; A, on the side with no majority, holds its old copy and refuses Ana.

**Why the lab stops servers.** Colab gives no control of its network, so the lab cannot cut it; it stops and starts servers. For the side left running, that is the same thing: a stopped server and a cut-off one look alike, since neither answers.

### A server alone

A primary left on a side with no majority steps down within seconds. From then on that side refuses writes. A read that allows a secondary gets that secondary's copy, which may be old: a **stale read**. A read with `primary` is refused. When the others come back, a server copies the writes it missed.

Run Steps 3 and 4 of the lab now; predict each one's (a) first. Step 3:

``` python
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

``` text
B steps down within 30 s: True
A: stopped   B: secondary   C: stopped
A: secondary   B: stopped   C: stopped
A: seats left in section 74: 1
refused: no primary
primary: refused, no server it may read
secondaryPreferred: seats left 1
```

The first lines are section 1's rule on real servers: with A and C stopped, B, the primary, reaches 1 of 3 servers, not a majority, and steps down to secondary. Then A comes back alone after missing Step 2's seat. It is a secondary, since 1 of 3 elects nobody, and it holds 1 seat left where B and C hold none. A third student's take is refused, the read with `primary` is refused, and the read with `secondaryPreferred` answers 1. **Its answer is old, and its refusal is right:** A cannot know whether B and C stopped or are selling seats on the other side of a cut. Here they were stopped, but B had already sold the seat in Step 2: a take at A would have sold it twice, and A cannot tell a stop from a cut.

Step 4 brings the others back (Step 4 of the lab):

``` python
start("B")
start("C")
print("A primary again within 60 s:", wait_for("A") < 60)
roles()
for name in SERVERS:
    print(f"{name}: seats left in section 74: {seats(name)}")
```

``` text
A primary again within 60 s: True
A: primary   B: secondary   C: secondary
A: seats left in section 74: 0
B: seats left in section 74: 0
C: seats left in section 74: 0
```

B and C are back, and A copies the seat it missed: 0 on all three. A is the primary again, as the lab's priorities make it.

## 3. The CAP theorem

The toy's two designs are the two answers a replicated database can give during a cut. While a cut separates the servers, a replicated database cannot promise both to answer every request and to give every read the latest write. During a cut a request may be refused or a read may get an old value, and no setting rules out both. A cut is not chosen, so the choice is between those two.

The three letters name what a replicated database would like to promise:

| Letter | What it promises | In the toy |
|----|----|----|
| **C**, CAP's consistency | every read answers the latest write, or is refused | MongoDB's design: Ana's read with `primary` refused rather than answered from A's old copy |
| **A**, availability | every request to a running server is answered rather than refused | every server takes writes: Ana's take and Luis's both answered "taken" |
| **P**, partition tolerance | the database goes on through a cut | both designs: each side kept running during the cut |

**The CAP theorem.** While a cut separates the servers of a replicated database, it cannot promise both CAP's consistency and availability. A cut happens whether the database was built for it or not, so during a cut a request may be refused or a read may answer an old value, and no setting rules out both.

The reason, on the toy: during the cut no message crosses, so A cannot learn of Luis's take. If A answers every request, it answers from a copy that may be old, and takes writes that may clash; if A gives only the latest write, it must refuse, since it cannot know what the latest write is. Seth Gilbert and Nancy Lynch proved the theorem in 2002; it is stated here, not proved.

Read the toy's timelines by it. *Every server takes writes* kept availability and lost CAP's consistency: Luis's take found 1 seat left after Ana had taken it, and the seat was sold twice, 14 students for 13 seats. *MongoDB's design* never sold the seat twice: it refused Ana's take, and her read with `primary` kept CAP's consistency by being refused; her read with `secondaryPreferred` chose availability, and answered an old value (moment 6).

**CAP's consistency is not ACID's.** The same word names two promises:

|  | What it promises | About |
|----|----|----|
| ACID's consistency (Lesson 1) | a transaction that would break a declared rule is refused | one database's rules |
| CAP's consistency | every read answers the latest write, or is refused | copies on several servers |

A's answer in Step 3, 1 seat left, is a value a section may hold, but not the latest: CAP's consistency did not hold for that read, and ACID's is a different question.

**One server keeps no copies.** Lesson 7's PostgreSQL on one server has no copies to disagree, so the theorem says nothing of it; and when that server stops, nothing answers.

### The choice, per operation

MongoDB does not make one choice for the whole database: it chooses for each operation. Writes go to the majority's primary and are acknowledged once a majority holds them; a read with `primary` refuses where no primary is reachable, and a read with `secondaryPreferred` answers, maybe with an old value.

**Writes: the write concern.** A write's *write concern* says when the primary acknowledges it. MongoDB's documented default for a set like the lab's, every server holding data, is `w: "majority"`: acknowledged once a majority of the servers hold the write (the manual's "Write Concern"; no cell of the lab prints it). Then the primary of any later election has the write: the write's majority and the election's majority share at least one server, since $2m > n$ (section 1), and a server votes only for a candidate whose copy is as new as its own (Step 4 (b) of the lab). That is Lesson 1's durability, across servers. It is why the sections loaded through A were still there on B in Step 2, and why Ana's seat, taken on B, was on A in Step 4. A side with no majority refuses writes: no primary, no write.

**Reads: the read preference.** Setup's `read` helper names the preference in three lines:

``` python
where = {"primary": ReadPreference.PRIMARY,
         "secondaryPreferred": ReadPreference.SECONDARY_PREFERRED}
sections = uni.sections.with_options(read_preference=where[preference])
```

- `primary`, pymongo's default, reads the primary, and is refused where none is reachable.
- `secondaryPreferred` reads a secondary when one answers, else the primary, so it answers on a side alone, maybe with an old value.

Answer Step 3 (c) of the lab now.

Step 3's two reads at A are the two choices of CAP for one read: `primary` was refused, keeping CAP's consistency; `secondaryPreferred` answered 1, keeping availability with an old value. So in MongoDB the writes refuse rather than diverge, and each read chooses what its client asks.

## 4. A refusal or an old answer: which for which job

During a cut, each job gets a refusal or a possibly old answer, and the choice comes from Lesson 10's rule, choose by who writes and who reads, and from Lesson 1's question, **what the job cannot afford**. The same seat given twice, or a decision on a count that changed, asks for a refusal: the job's writes on the majority's primary, its reads with `primary`. A page that must keep answering asks for an old answer, said to be old: a read from a secondary.

Three of the university's jobs (the registrar's are Exercise 2 of the lab):

- **A professor's class list page.** Read from a secondary, and show "may be a few minutes old": an old list costs nothing, and a page that does not load stops the professor's work.
- **The cafeteria charging a student's meal-plan balance.** Refuse, writing on the majority's primary: on both sides of a cut, the same balance could be spent twice, once on each side.
- **The bursar's list of unpaid balances, which drops students from their sections.** Refuse, reading with `primary`: an old list could drop a student for a payment the other side recorded.

A job that must write on every side of a cut gets neither: it needs another design, one that merges the sides' writes afterwards (named in Three more things).

Lesson 1's table "Which system for which job", its first four columns, gets two rows:

| The job | Workload | What it cannot afford | System |
|----|----|----|----|
| Show a page that staff browse during a cut (a class list) | transactional | a page that does not answer | MongoDB, three servers, a read from a secondary: may be old |
| Charge an account during a cut (a meal-plan balance) | transactional | the same balance spent twice | MongoDB, three servers, the majority's primary: refused on the other side |

Exercise 2 of the lab makes this choice on the real servers.

## Three more things

1.  **A write acknowledged by the primary alone can be undone.** With `w: 1`, the primary acknowledges a write it alone holds. If that primary steps down before a majority of the servers hold the write (in the lab's set of three, before one secondary copies it), the write can be rolled back: MongoDB's manual says so ("Write Concern", in Where to go deeper). The default, `w: "majority"`, waits for a majority instead.
2.  **A cut costs more time than a stop.** When the primary is cut off rather than stopped, the others wait for its messages before they call an election, 10 seconds by default (the manual's "Replica Set Elections"). So a cut costs more time than Step 2's stop.
3.  **Writes on every side, merged afterwards.** A design that takes writes on every side of a cut must merge the sides' writes once it heals: the toy's first timeline shows why, with two takes of one seat to reconcile. Copies that agree once the writes stop and the cut heals are called *eventually consistent*, a term named here only. Lesson 18's documents and Lesson 21's cache keep copies too.

## Common errors

1.  **"The server answered, so its answer is right."** In Step 3, A answered 1 seat left, and none was. A secondary answers its own copy, which may be old.
2.  **"The server alone refused because its copy was old."** It refuses because it reaches no majority. In the toy's second timeline A refused Ana's take with a copy still current: at moment 3 Luis had not taken the seat, and A, B and C all held 1 seat left.
3.  **"Pick two of C, A and P."** A cut is not chosen: it happens. The choice is between refusing and answering old, during one.
4.  **"CAP's consistency is ACID's."** ACID's consistency says that the declared rules hold (Lesson 1); CAP's, that every read answers the latest write.

## A frequent question

**"Is MongoDB CP, and PostgreSQL CA?"** Neither label fits. MongoDB refuses writes on a side without a majority, but read with `secondaryPreferred` it answers there, maybe old: Step 3's two reads at A gave a refusal and an old value, from one database, one moment apart. PostgreSQL on one server (Lesson 7) has no copies, so the theorem says nothing of it; and when it stops, nothing answers: the table's $n = 1$ row, a majority of 1 and 0 servers that may stop. Ask of each operation what it does during a cut. Martin Kleppmann's article in Where to go deeper makes the same case.

## Exercises

- In the lab, after its four steps, two tasks: *another server alone* (Exercise 1 of the lab), where C is left alone with section 65, and *which answer for which job* (Exercise 2 of the lab), where the registrar's jobs choose between a refusal and an old answer.
- In the exercises with solutions, all by hand:
  - *Majorities and elections*: Exercise 1 of the exercise page, how many may stop, and Exercise 2 of the exercise page, the sides of a cut.
  - *Following the copies*: Exercise 3 of the exercise page, the last units in stock, and Exercise 4 of the exercise page, incidents during a cut.
  - *The CAP theorem*: Exercise 5 of the exercise page, true or false.
  - *Choosing*: Exercise 6 of the exercise page, a concert's tickets.

## Summary

| Concept | When | Call / formula |
|----|----|----|
| **Replica set, primary, secondary** | data kept on several servers | the primary takes every write; the secondaries copy it in order, a moment later; a read goes to any server; a secondary refuses a write: `not primary` |
| **Election, majority** | the primary stops or is cut off | $m=\lfloor n/2\rfloor+1$, itself included; writes go on with up to $n-m$ servers stopped or cut off; at most one side of a cut elects, since $2m>n$ |
| **Network partition** | the servers cannot reach each other | sides that each answer their own clients; a stopped server looks like a cut-off one; a side with no majority refuses writes, and its secondary answers its copy, maybe old |
| **CAP theorem** | during a cut, on a replicated database | CAP's consistency (the latest write, or a refusal) and availability (every request answered) cannot both be promised; not ACID's consistency; nothing to say of one server |
| **Write concern, read preference** | each operation, in MongoDB | `w: "majority"`, the default here: acknowledged once a majority holds it; reads `primary` (the default, refused with no primary) or `secondaryPreferred` (answers, maybe old) |
| **A refusal or an old answer** | choosing for a job | by what it cannot afford: a seat given twice, refuse; a page that stops answering, read a secondary and say it may be old; writes on every side need a merge |

## Key points

- A replica set keeps copies of one database on $n$ servers: the primary takes the writes, the secondaries copy them, and a primary needs a majority, half of $n$ rounded down plus one; the set takes writes while that many servers reach each other, so up to $n$ minus that many may stop or be cut off, and at most one side of a cut can elect a primary.
- On a side of a cut with no majority, no primary is elected, and an old one steps down within seconds; from then on writes are refused there; a read that allows a secondary (`secondaryPreferred`) gets the copy it holds, which may be old, and a read with `primary`, the default, is refused; when the servers reach each other again, the secondary copies what it missed.
- The CAP theorem: while a cut separates the servers, a replicated database cannot promise both to answer every request and to give every read the latest write, so during a cut a request may be refused or a read may get an old value, and no setting rules out both. CAP's consistency (the latest write) is not ACID's (the declared rules hold).
- The choice is made per operation: a write acknowledged by a majority, MongoDB's default for a set like the lab's, survives a new election, and a side without a majority refuses writes; a read with `primary` refuses there, a read with `secondaryPreferred` answers, maybe old. Choose by what the job cannot afford: a refusal, or an old answer.

## Where to go deeper

All of these are optional: what the exercises need is on this page.

- **MongoDB's manual:** Replication, the replica set and its members; Replica Set Elections, when an election is called and who can win it; Read Preference, the preferences, `primary` and `secondaryPreferred` among them; and Write Concern, `w: "majority"` and `w: 1`.
- **The theorem, twelve years on:** Eric Brewer, CAP Twelve Years Later: How the "Rules" Have Changed, the theorem's author looking back on it.
- **Against the labels:** Martin Kleppmann, Please stop calling databases CP or AP.
