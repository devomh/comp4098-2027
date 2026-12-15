/* sql-exercise.js: SQL exercises that run and are checked in the page (decisions 0066 item 6, 0069).
   Master copy in _design/assets/; sql-exercise.lua builds the HTML and inlines this script on pages
   that use the block. The database runs inside the page and is downloaded from jsDelivr at the
   first press of a button; nothing is sent or stored.

   Every run starts from a new, empty database with the box's data, so nothing a student does reaches
   the next run. A query is compared with the solution by its rows: not by the names of its columns,
   nor by the order unless the box asks for it. A table design is judged by what it accepts and refuses.

   A box's data-state, for _tools/sql_check.py: busy; ran (Run); ok, no (Check); err (the database's
   own message, or no query to compare); load (the database did not load). Its data-version: the
   version the database gave. */
(function () {
  "use strict";
  /* The versions, fixed here only. `engine` is the database's own version, which follows Colab's:
     env_check.py (E12) compares DuckDB's, and sql_check.py asks each engine for its own. */
  var ENGINES = {
    duckdb: { npm: "1.30.0", engine: "1.3.2" },
    postgres: { npm: "0.2.17", engine: "16.4" }
  };
  var CDN = "https://cdn.jsdelivr.net/npm/";
  var LIMIT_MS = 20000;      // DuckDB runs in a worker, so a query without an end can be stopped
  var SHOWN = 20;            // rows shown of a result

  var EN = (document.documentElement.lang || "").slice(0, 2) === "en";
  var T = EN ? {
    run: "Run", check: "Check",
    busy: "Working... The first time, the database is downloaded.",
    load: "The database could not be loaded. Check the connection, reload the page and try again.",
    slow: "It was stopped after " + LIMIT_MS / 1000 + " seconds. Does it join tables without a condition, or never end?",
    empty: "Write your SQL first.",
    one: function (n) { return "Write one query only: here there are " + n + " statements."; },
    noRows: "It ran, but it is not a query: it returns no rows to compare.",
    ranTable: "It ran without errors.",
    ran: function (n) { return n === 1 ? "1 row" : n + " rows"; },
    first: function (n) { return "The first " + SHOWN + " of " + n + " rows."; },
    right: "Correct: your query returns the expected rows.",
    cols: function (a, b) { return "Not yet. Your result has " + a + (a === 1 ? " column" : " columns") + ", and " + b + (b === 1 ? " is" : " are") + " expected."; },
    rows: function (a, b) { return "Not yet. Your result has " + a + (a === 1 ? " row" : " rows") + ", and " + b + (b === 1 ? " is" : " are") + " expected."; },
    extra: function (r) { return "Not yet. The number of rows is right, but this one is not expected: " + r; },
    order: "Not yet. The rows are right, but not in the order asked for.",
    all: "Correct: your design does all that is asked.",
    some: function (a, b) { return "Not yet. It does " + a + " of the " + b + " things asked."; },
    accepts: "It accepts ", refuses: "It refuses ", done: "Yes: ", notDone: "No: "
  } : {
    run: "Ejecutar", check: "Comprobar",
    busy: "Trabajando... La primera vez se descarga la base de datos.",
    load: "No se pudo cargar la base de datos. Revisa la conexión, recarga la página e inténtalo otra vez.",
    slow: "Se detuvo después de " + LIMIT_MS / 1000 + " segundos. ¿Une tablas sin una condición, o nunca termina?",
    empty: "Escribe tu SQL primero.",
    one: function (n) { return "Escribe una sola consulta: aquí hay " + n + " instrucciones."; },
    noRows: "Se ejecutó, pero no es una consulta: no devuelve filas para comparar.",
    ranTable: "Se ejecutó sin errores.",
    ran: function (n) { return n === 1 ? "1 fila" : n + " filas"; },
    first: function (n) { return "Las primeras " + SHOWN + " de " + n + " filas."; },
    right: "Correcto: tu consulta devuelve las filas esperadas.",
    cols: function (a, b) { return "Todavía no. Tu resultado tiene " + a + (a === 1 ? " columna" : " columnas") + " y se " + (b === 1 ? "espera " : "esperan ") + b + "."; },
    rows: function (a, b) { return "Todavía no. Tu resultado tiene " + a + (a === 1 ? " fila" : " filas") + " y se " + (b === 1 ? "espera " : "esperan ") + b + "."; },
    extra: function (r) { return "Todavía no. El número de filas es correcto, pero esta no se espera: " + r; },
    order: "Todavía no. Las filas son correctas, pero no están en el orden pedido.",
    all: "Correcto: tu diseño hace todo lo que se pide.",
    some: function (a, b) { return "Todavía no. Hace " + a + " de las " + b + " cosas pedidas."; },
    accepts: "Acepta ", refuses: "Rechaza ", done: "Sí: ", notDone: "No: "
  };

  /* The statements of a text, each without its semicolon. Quotes and comments are skipped. */
  function statements(sql) {
    var out = [], from = 0, code = false;
    var piece = /'(?:[^']|'')*'?|"(?:[^"]|"")*"?|--[^\n]*|\/\*[\s\S]*?(?:\*\/|$)|;|\s+|[^\s'";\-\/]+|[\-\/]/g, m;
    function close(to) {
      if (code) out.push(sql.slice(from, to));
      code = false;
    }
    while ((m = piece.exec(sql))) {
      if (m[0] === ";") { close(m.index); from = piece.lastIndex; }
      else if (!/^(\s|--|\/\*)/.test(m[0])) code = true;
    }
    close(sql.length);
    return out;
  }

  /* Each engine: version, as it answers; exec(sql); rows(query) -> {cols, rows} with every value as the database writes it, or
     null when the statement returns no rows; fresh() opens an empty database and returns what closes it;
     broken(error): the statement itself is wrong (no such table, bad syntax), so it proves nothing
     about the rules of a table; stop() ends the engine, when it can be ended. */
  function number(version) { return (/\d+(\.\d+)+/.exec(version) || [""])[0]; }
  var start = {
    duckdb: async function () {
      var d = await import(CDN + "@duckdb/duckdb-wasm@" + ENGINES.duckdb.npm + "/+esm");
      var bundle = await d.selectBundle(d.getJsDelivrBundles());
      var worker = new Worker(URL.createObjectURL(new Blob(
        ['importScripts("' + bundle.mainWorker + '");'], { type: "text/javascript" })));
      var db = new d.AsyncDuckDB(new d.VoidLogger(), worker);
      await db.instantiate(bundle.mainModule, bundle.pthreadWorker);
      var c = await db.connect(), n = 0;
      return {
        version: number((await c.query("SELECT version() AS v")).toArray()[0].v),
        exec: function (sql) { return c.query(sql); },
        rows: async function (sql) {
          var cols = (await c.query(sql)).schema.fields.map(function (f) { return f.name; });
          var t;                      // run as written first: an error is about the student's own text
          try { t = await c.query("SELECT COLUMNS(*)::VARCHAR FROM (" + sql + "\n)"); } catch (e) { return null; }
          var rows = [];
          for (var i = 0; i < t.numRows; i++) {
            rows.push(cols.map(function (_, j) { return t.getChildAt(j).get(i); }));   // by place: names may repeat
          }
          return { cols: cols, rows: rows };
        },
        fresh: async function () {    // an attached database: in a schema, foreign keys fail (DuckDB 1.3.2)
          var name = "run" + (++n);
          await c.query("ATTACH ':memory:' AS " + name + "; USE " + name);
          return async function () {
            await c.query("ROLLBACK").catch(function () {});
            await c.query("USE memory; DETACH " + name);
          };
        },
        broken: function (e) { return /^(Parser|Binder|Catalog|Syntax) Error/.test(e.message); },
        stop: function () { worker.terminate(); }
      };
    },
    postgres: async function () {
      var pg = await import(CDN + "@electric-sql/pglite@" + ENGINES.postgres.npm + "/dist/index.js");
      var db = await pg.PGlite.create(), n = 0;
      var asText = {};                // every type as PostgreSQL writes it: a date is no JavaScript date
      for (var oid = 16; oid < 5000; oid++) asText[oid] = function (v) { return v; };
      return {
        version: number((await db.query("SELECT version() AS v")).rows[0].v),
        exec: function (sql) { return db.exec(sql); },
        rows: async function (sql) {
          var r = (await db.exec(sql, { rowMode: "array", parsers: asText })).pop();
          if (!r || !r.fields.length) return null;
          return { cols: r.fields.map(function (f) { return f.name; }), rows: r.rows };
        },
        fresh: async function () {
          var name = "run" + (++n);
          await db.exec("CREATE SCHEMA " + name + "; SET search_path TO " + name);
          return async function () {
            await db.exec("ROLLBACK").catch(function () {});
            await db.exec("DROP SCHEMA " + name + " CASCADE; SET search_path TO public");
          };
        },
        broken: function (e) { return /^42/.test(e.code || ""); }
      };
    }
  };

  var loaded = {}, turn = Promise.resolve();
  function engine(kind) {
    if (!loaded[kind]) {
      loaded[kind] = start[kind]();
      loaded[kind].catch(function () { delete loaded[kind]; });
    }
    return loaded[kind];
  }
  function drop(kind, e) {            // the next press starts it again
    if (e.stop) e.stop();
    delete loaded[kind];
  }
  /* One run at a time: the boxes of a page share one engine, and a run changes its current database. */
  function inTurn(work) {
    var mine = turn.then(work);
    turn = mine.catch(function () {});
    return mine;
  }
  async function inFresh(kind, e, data, work) {
    var close = await e.fresh();
    try {
      if (data) await e.exec(data);
      return await work();
    } finally {
      await close().catch(function () { drop(kind, e); });
    }
  }
  function limited(kind, e, work) {
    if (!e.stop) return work;
    var timer;
    return Promise.race([work, new Promise(function (_, no) {
      timer = setTimeout(function () { drop(kind, e); no(new Error(T.slow)); }, LIMIT_MS);
    })]).finally(function () { clearTimeout(timer); });
  }

  /* A value for the comparison: 2, 2.0 and 2.00 are one number, and 0.1 + 0.2 is 0.3. A text with
     leading zeros (a postal code) stays a text. */
  function plain(v) {
    if (v === null || !/^-?(0|[1-9]\d*)(\.\d+)?([eE][+-]?\d+)?$/.test(v)) return v;
    if (/^-?\d+$/.test(v)) return v === "-0" ? "0" : v;
    return String(Number(Number(v).toPrecision(12)) || 0);
  }
  function key(row) { return JSON.stringify(row.map(plain)); }

  /* What is wrong with a result, or null. */
  function compare(got, want, ordered) {
    if (got.cols.length !== want.cols.length) return T.cols(got.cols.length, want.cols.length);
    if (got.rows.length !== want.rows.length) return T.rows(got.rows.length, want.rows.length);
    var left = {};
    want.rows.forEach(function (r) { left[key(r)] = (left[key(r)] || 0) + 1; });
    for (var i = 0; i < got.rows.length; i++) {
      var k = key(got.rows[i]);
      if (!left[k]) return T.extra(got.rows[i].map(function (v) { return v === null ? "NULL" : v; }).join(", "));
      left[k] -= 1;
    }
    var moved = ordered && got.rows.some(function (r, j) { return key(r) !== key(want.rows[j]); });
    return moved ? T.order : null;
  }

  function add(parent, tag, text, cls) {
    var e = document.createElement(tag);
    if (text !== undefined) e.textContent = text;
    if (cls) e.className = cls;
    parent.appendChild(e);
    return e;
  }
  function table(out, t) {
    var grid = add(add(out, "div", undefined, "sql-rows"), "table");
    var head = add(add(grid, "thead"), "tr"), body = add(grid, "tbody");
    t.cols.forEach(function (c) { add(head, "th", c).scope = "col"; });
    t.rows.slice(0, SHOWN).forEach(function (r) {
      var tr = add(body, "tr");
      r.forEach(function (v) { add(tr, "td", v === null ? "NULL" : v, v === null ? "sql-null" : ""); });
    });
    if (t.rows.length > SHOWN) add(out, "p", T.first(t.rows.length), "sql-note");
  }

  /* A statement tried on the student's tables: did the database do what is asked? */
  async function tried(e, test) {
    try { await e.exec(test.sql); } catch (error) { return !test.accept && !e.broken(error); }
    return test.accept;
  }

  function setup(box) {
    var spec = JSON.parse(box.querySelector("script").textContent);
    var kind = box.dataset.engine;
    var text = box.querySelector("textarea");
    var bar = add(box, "div", undefined, "sql-actions");
    var note = add(box, "p", "", "sql-message");
    note.setAttribute("aria-live", "polite");
    var out = add(box, "div", undefined, "sql-out");

    function say(state, message) {
      out.textContent = "";
      note.textContent = message;
      box.dataset.state = state;
    }
    async function query(e, check) {
      var mine = statements(text.value);
      if (mine.length > 1) return say("err", T.one(mine.length));
      var got = await inFresh(kind, e, spec.data, function () { return e.rows(mine[0]); });
      if (!got) return say("err", T.noRows);
      var wrong = null;
      if (check) {
        var want = await inFresh(kind, e, spec.data, function () { return e.rows(statements(spec.solution)[0]); });
        wrong = compare(got, want, box.dataset.ordered === "yes");
      }
      say(!check ? "ran" : wrong ? "no" : "ok", !check ? T.ran(got.rows.length) : wrong || T.right);
      table(out, got);
    }
    async function design(e, check) {
      var done = [];
      await inFresh(kind, e, spec.data, async function () {
        await e.exec(text.value);
        await e.exec("COMMIT").catch(function () {});     // a BEGIN left open: one refusal would then refuse the rest
        for (var i = 0; check && i < spec.tests.length; i++) done.push(await tried(e, spec.tests[i]));
      });
      if (!check) return say("ran", T.ranTable);
      var met = done.filter(Boolean).length;
      say(met === done.length ? "ok" : "no", met === done.length ? T.all : T.some(met, done.length));
      var list = add(out, "ul", undefined, "sql-tests");
      spec.tests.forEach(function (t, i) {
        var item = add(list, "li", undefined, done[i] ? "met" : "unmet");
        add(item, "span", done[i] ? T.done : T.notDone, "visually-hidden");
        item.append((t.accept ? T.accepts : T.refuses) + t.says + ".");
      });
    }
    function press(check) {
      if (box.dataset.state === "busy") return;
      if (!statements(text.value).length) return say("err", T.empty);
      say("busy", T.busy);
      inTurn(async function () {
        var e;
        try { e = await engine(kind); } catch (error) { console.error(error); return say("load", T.load); }
        box.dataset.version = e.version;
        try { await limited(kind, e, (spec.tests ? design : query)(e, check)); } catch (error) { say("err", error.message); }
      });
    }
    add(bar, "button", T.run, "sql-run").addEventListener("click", function () { press(false); });
    add(bar, "button", T.check, "sql-check").addEventListener("click", function () { press(true); });
    bar.querySelectorAll("button").forEach(function (b) { b.type = "button"; });
    text.addEventListener("keydown", function (ev) {
      if (ev.key === "Enter" && (ev.ctrlKey || ev.metaKey)) { ev.preventDefault(); press(false); }
    });
  }

  function begin() { document.querySelectorAll(".sql-box").forEach(setup); }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", begin);
  else begin();
})();
