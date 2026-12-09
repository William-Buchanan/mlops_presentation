# Correct, but Wrong · Databricks edition

The same talk and the same Peachtree Outfitters data, with the demo running on **Databricks Free Edition**:

- **Semantic layer:** Unity Catalog **metric views**, `orders_metrics` and `customer_metrics`.
- **Ontology:** **Genie Ontology**, which became generally available in November 2026. A **Peachtree domain** on the Discover page holds the governed assets and ten certified **Pages**, one per business concept (Atlanta Metro, Net revenue, Active customer and so on). The executable parts stay in Unity Catalog: a glossary table, a market-membership view, and the attribution rule in `fct_orders`. The glossary is the single source. `03_publish_pages` turns it into Pages, and the last cell of `01` turns it into the Genie agent's instructions. Both are needed because Genie agents read their own instructions, not Pages; Genie One and Genie Code read Pages.
- **The AI:** two **Genie agents** (formerly Genie spaces) over the same warehouse. **Peachtree · raw schema** sees only the raw tables; **Peachtree · governed** sees the metric views and the ontology.
- **Evals:** Genie **benchmarks**. The same golden questions run against both agents, and the accuracy scores go on a slide.

| File | What it does | Runs on |
| --- | --- | --- |
| `00_load_raw.py` | Loads `data/csv/*.csv` into `workspace.peachtree_raw` | Serverless notebook |
| `01_governed_layer.sql` | Builds views, metric views, glossary, not-modeled list and `check_not_modeled()` in `workspace.peachtree` | SQL warehouse |
| `02_verify.sql` | Checks every number in the deck; all rows should say PASS | SQL warehouse |
| `03_publish_pages.py` | Publishes the glossary as Pages in the Peachtree domain via the Pages REST API (`preview` mode prints them for pasting by hand) | Serverless notebook |
| `genie/governed_instructions.md` | Text instructions for the governed agent | Paste into Genie |
| `genie/example_queries.sql` | Example SQL (trusted assets) for the governed agent | Paste into Genie |
| `genie/benchmarks.md` | Golden questions with SQL answers, for both agents | Paste into Genie |

All SQL in `01` and `02` and the benchmark answers was run on Apache Spark 4.0.1 with ANSI mode on, and all nine
scoreboard checks pass. Metric views exist only on Databricks, so that run expanded each `MEASURE()` into its
YAML expression. The first real check is Day 1, step 6. The Page builder in `03` was run against the same local data;
its API calls have not been run against a live workspace yet.

---

## Five-day plan

Free Edition is serverless only. You get one 2X-Small SQL warehouse and a daily compute quota whose size
Databricks doesn't publish. If you go over it, compute shuts off for the rest of the day; your data and
settings are kept. This dataset is tiny (34k orders), so building costs little. Genie questions and benchmark
runs are what use the quota, so they're spread across days.

### Day 1 · Workspace and data (about 45 minutes)

1. Sign up at databricks.com for **Free Edition**, if you haven't yet. Free Edition is for non-commercial use, and a community talk on fictional data fits that.
2. Open **SQL Warehouses**, open the warehouse, and set **Auto stop** to the lowest value it allows. This is the biggest quota saver.
3. Get the files in. Use either option:
   - **Git folder (preferred):** go to **Workspace > Create > Git folder** and paste the repo URL. A private repo needs a GitHub token under **Settings > Linked accounts** first.
   - **Upload:** go to **Workspace > Import** and import the four notebooks (`00` to `03`). Then, in **Catalog**, open `workspace` > `default` and create a volume called `peachtree_landing`. Upload the seven CSVs from `data/csv/` to it.
4. Open `00_load_raw` and attach serverless compute. If you used the upload option, set the `csv_dir` widget to `/Volumes/workspace/default/peachtree_landing`. **Run all**. All seven lines should end in `ok`.
5. Open `01_governed_layer`, attach the **SQL warehouse**, and **Run all**. The smoke test should show 841440.53 and 2514.
6. Open `02_verify` on the SQL warehouse and **Run all**. Every row of the last cell should say `PASS`.

7. **Check that Pages are available (2 minutes).** Domains work in Free Edition (confirmed December 2026). Open **Discover** in the left sidebar and look for a **Pages** tab or **Create page**. Free Edition's limits page doesn't mention Pages, so this is the one open question left for the Databricks edition. Note the answer: it decides whether you create Pages on Day 2, and which version of the slide 12 (ontology) and demo notes you use.

If step 5 fails, see Troubleshooting at the bottom. Fixing metric views there is the most likely work of Day 1.

### Day 2 · Two Genie agents (about 1 hour)

**Peachtree · raw schema** (the "before"):

1. Go to **Genie Agents > New** and add the seven tables in `workspace.peachtree_raw`. Click **Create**.
2. Genie Code will suggest table descriptions and example queries. **Reject them all.** This agent should know only what the schema says. (That's a good line for the talk: even the auto-generated descriptions are guesses from column names.)
3. Under **Configure > Settings**, set the title and pick the default warehouse. Add no instructions.

**Peachtree · governed** (the "after"):

1. **New**, and add `workspace.peachtree.orders_metrics`, `workspace.peachtree.customer_metrics` and `workspace.peachtree.market_membership`.
2. Accept Genie Code suggestions only if they agree with the metric view comments. The comments already carry the definitions.
3. **Instructions > Text:** paste `genie/governed_instructions.md`, then paste the glossary output from the last cell of `01_governed_layer` under its **Glossary** heading.
4. **SQL functions:** add `workspace.peachtree.check_not_modeled`.
5. **Example SQL:** add the queries in `genie/example_queries.sql`, with parameters as marked.
6. The column synonyms come from the metric view YAML, so there's nothing to add in the knowledge store. If Genie still misses a term on Day 3, add it there.

**Peachtree domain and Pages** (about 30 minutes; if Day 1 step 7 found no Pages, do steps 1, 2 and the metric view part of step 4 only):

1. On **Discover**, click **Create domain**. Create a governed tag called `peachtree` when asked. Set the display name to **Peachtree**, the business owner to yourself, and a one-line description. Then **Publish** it.
2. Click **Add to Domain**. On the **Catalog** tab, add `orders_metrics`, `customer_metrics`, `market_membership` and `glossary`. On the **Workspace** tab, add the **Peachtree · governed** agent. Leave `peachtree_raw` out: the domain is the curated surface, and that's a line for the talk.
3. Copy the domain's ID from its page. Open `03_publish_pages`, set `domain_id`, and run it in `preview` mode, then in `publish` mode. The results table should say `created` for all ten Pages. If the API refuses, create the Pages by hand from the preview output: **Discover > Pages > Create page**, about 2 minutes each, and the six in the last cell of `03` are enough.
4. Certify the six demo Pages and both metric views (**Assign certification > Certified**).

**Smoke test, both agents:** ask the five demo questions once each. On the governed agent, open **Show code** and check that it queries the metric views with `MEASURE()`.

### Day 3 · Benchmarks and tuning (about 1 hour)

1. Add the questions in `genie/benchmarks.md` to **both** agents and **Run benchmarks** in Chat mode.
2. Write down both accuracy scores. Expect the raw agent to fail most of B1 to B4; whether it gets B5 right varies.
3. Tune only the governed agent, and only by changing the layer: metric view comments, synonyms, glossary rows, instructions. Re-run once.
4. Commit each change to git. In the talk, "every fix was a reviewed change to the layer, and the benchmark caught it" is the MLOps story.
5. **Genie One check (optional, if Pages are available).** Open **Genie One** and ask demo question 4 about Atlanta. Check whether the answer cites the **Atlanta Metro** Page and uses the Atlanta Metro market. If it does, take a screenshot: it's evidence that the Page itself steers the answer, and a good Q&A backup. Don't put it in the live demo; the 10 minutes are already full.

Don't paste the five demo questions in word for word as example SQL unless a question still fails after tuning. If you do, say so on stage.

### Day 4 · Rehearsal and backups (about 1.5 hours)

1. Do a full timed run-through: slides, then both agents live, in fresh conversations.
2. **Record the screen** during the demo section (Windows: Win+Alt+R; macOS: Cmd+Shift+5). This is your backup if the venue Wi-Fi or the quota fails.
3. Take a screenshot of every answer with **Show code** open, on both agents.
4. Write the raw agent's actual answers into the scoreboard slide's speaker notes. Genie on the raw schema won't always write the same SQL as the representative naive SQL. Show what it actually did.

### Day 5 · Buffer and final dry run (light)

1. Fix anything left from Day 4, then re-run benchmarks once to get the final scores for the slide.
2. Do one more dry run, then stop. Leave the quota alone the day before the talk.

### On the day

- About 15 minutes before: run the smoke-test cells in `01_governed_layer` to wake the warehouse. Then ask each agent one throwaway question.
- Open these tabs, in this order:
  1. Raw agent
  2. Governed agent
  3. The Peachtree domain on Discover, with the certified **Atlanta Metro** Page open. Without Pages, show the domain's asset list, then open the `orders_metrics` metric view in Catalog Explorer (shows the YAML)
  4. Benchmarks
  5. The backup recording
  6. The browser demo page, the final fallback, which needs no Databricks at all: https://claude.ai/artifact/XD21Xmu6PEBnqCaeTA9Mt1

---

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| Metric view fails on `version: 1.1` | Make sure you're on the SQL warehouse, not serverless notebook compute. If it still fails, change to `version: 0.1` and delete the `synonyms:` and `display_name:` lines; the column comments still carry the definitions. |
| Metric view rejects `dimensions:` | Rename the key to `fields:`. Newer docs use `fields` and accept `dimensions` as the older name. |
| `MEASURE()` in a scalar subquery fails in `02_verify` | The per-question cells above it check the same numbers. Use those. |
| `SET TAGS` fails | Skip that cell. Nothing depends on it. |
| No **Pages** tab or **Create page** in Free Edition | Domains still work, so create the domain and certify the metric views. Skip the Pages. The Genie agent doesn't use Pages, so the demo is unaffected. Use the "if Pages aren't available" lines in the ontology slide notes and the demo runbook. |
| `03_publish_pages` returns `PERMISSION_DENIED` | You need **MANAGE PAGES** on the domain (granted to all users by default) or curator rights. Create the Pages by hand from the `preview` output. |
| `03_publish_pages` returns `NOT_FOUND` for the domain | Check `domain_id`. The notebook accepts either the bare ID or `domains/<id>`. |
| The governed Genie agent ignores the Pages | Expected. Genie agents read their own instructions, example SQL and knowledge store; Pages feed Genie One and Genie Code. That's why `01` also compiles the glossary into instructions. |
| `00_load_raw` can't find the CSVs | Set the `csv_dir` widget to the folder or volume that holds them. |
| Genie on the governed agent writes SQL without `MEASURE()` and errors | Add one more example query for that question shape. Metric views need `MEASURE()` and don't allow `SELECT *`. |
| Quota hit | Stop for the day; nothing is lost. If eligible, the **Verify identity** button (LinkedIn) raises some Free Edition limits. |

The catalog is `workspace`, the Free Edition default. If yours is different, find and replace `workspace.` in
`01`, `02` and the `genie/` files.
