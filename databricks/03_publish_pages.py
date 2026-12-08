# Databricks notebook source
# MAGIC %md
# MAGIC # 03 · Publish the glossary as Pages
# MAGIC
# MAGIC **Pages** are governed definitions of business concepts. They live in a **domain** on the **Discover** page.
# MAGIC Together with metric views, domains and certification, they make up the modeled knowledge in
# MAGIC **Genie Ontology**, which Genie One and Genie Code read and cite. Pages and Genie Ontology were made
# MAGIC generally available in November 2026.
# MAGIC
# MAGIC This notebook turns `workspace.peachtree.glossary` into one Page per value of its `page` column. Each Page
# MAGIC gets synonyms, a description and a body with the rules and owners. The Atlanta Metro Page also gets the member
# MAGIC cities and stores, and the Gross margin Page gets the not-modeled reason. The glossary stays the single source:
# MAGIC change it in git, re-run `01` and this notebook, and the Pages and the Genie agent instructions stay in step.
# MAGIC
# MAGIC **Before you run it**
# MAGIC 1. Run `01_governed_layer`.
# MAGIC 2. Create the **Peachtree** domain on Discover (README, Day 2, "Peachtree domain and Pages") and copy its ID.
# MAGIC 3. Start with `mode = preview`. It calls no API and prints every Page, so you can also paste them by hand.
# MAGIC
# MAGIC **Status:** the API calls follow the Pages REST API reference (`/api/2.0/knowledge/pages`, GA). They have
# MAGIC not been run against a live workspace yet. The first real run is Day 2. If an API call fails, use
# MAGIC `preview` and create the Pages in the UI instead.

# COMMAND ----------

dbutils.widgets.text("catalog", "workspace", "Catalog")
dbutils.widgets.text("domain_id", "", "Domain ID (from the domain page)")
dbutils.widgets.dropdown("mode", "preview", ["preview", "draft", "publish"], "Mode")

CATALOG = dbutils.widgets.get("catalog").strip()
DOMAIN_ID = dbutils.widgets.get("domain_id").strip().removeprefix("domains/")
MODE = dbutils.widgets.get("mode")
G = f"{CATALOG}.peachtree"

# COMMAND ----------

# MAGIC %md
# MAGIC ## Build the Pages from the glossary

# COMMAND ----------

from collections import OrderedDict

rows = spark.sql(f"SELECT page, term, means, maps_to, rule, owner FROM {G}.glossary").collect()
by_page = OrderedDict()
for r in rows:
    by_page.setdefault(r.page, []).append(r)

membership = spark.sql(f"""
  SELECT city, coalesce(store_name, '') AS store_name, coalesce(cast(store_opened AS STRING), '') AS store_opened
  FROM {G}.market_membership WHERE market = 'Atlanta Metro' ORDER BY city""").collect()
not_modeled = spark.sql(f"SELECT topic, reason, route_to FROM {G}.not_modeled").collect()


def cell(text):
    return str(text).replace("|", "\\|")


def build_page(name, terms):
    owners = list(OrderedDict.fromkeys(t.owner for t in terms))
    # Synonyms only from terms that resolve to the same thing as the first row. "city of Atlanta" is on the
    # Atlanta Metro Page as a rule, but it is not a synonym for Atlanta Metro.
    synonyms = []
    for t in terms:
        if t.maps_to != terms[0].maps_to:
            continue
        for s in t.term.split(","):
            s = s.strip()
            if s and s.lower() != name.lower() and s.lower() not in (x.lower() for x in synonyms):
                synonyms.append(s)
    lines = [
        f"**Owner:** {', '.join(owners)}",
        "",
        "| When someone says | It means | Resolves to | Rule |",
        "| --- | --- | --- | --- |",
    ]
    lines += [f"| {cell(t.term)} | {cell(t.means)} | `{cell(t.maps_to)}` | {cell(t.rule)} |" for t in terms]

    if name == "Atlanta Metro":
        lines += ["", "## Members", "", "| City | Store | Opened |", "| --- | --- | --- |"]
        lines += [f"| {m.city} | {m.store_name} | {m.store_opened} |" for m in membership]
        lines += ["", "## Attribution",
                  "STORE orders count toward the market of the store. WEB and WHOLESALE orders count toward the "
                  "home market of the customer. Implemented in `workspace.peachtree.fct_orders.market`."]
    if name == "Gross margin":
        for n in not_modeled:
            if "margin" in n.topic.lower():
                lines += ["", "## Not modeled", n.reason, "", f"**Ask instead:** {n.route_to}"]

    lines += ["", "---",
              f"Generated from `{G}.glossary` by notebook `03_publish_pages`. "
              "Suggest edits here; the owner applies them to the glossary in git."]
    return {
        "display_name": name,
        "description": terms[0].means,
        "synonyms": synonyms[:50],
        "body": "\n".join(lines),
    }


pages = [build_page(name, terms) for name, terms in by_page.items()]
print(f"{len(pages)} Pages from {len(rows)} glossary rows:")
for p in pages:
    print(f"  {p['display_name']:<24} synonyms: {', '.join(p['synonyms']) or '-'}")

# COMMAND ----------

# MAGIC %md
# MAGIC ## Preview
# MAGIC Paste any of these into **Discover > Pages > Create page** if you're creating Pages by hand.

# COMMAND ----------

for p in pages:
    print("=" * 80)
    print(f"TITLE:       {p['display_name']}")
    print(f"DESCRIPTION: {p['description']}")
    print(f"SYNONYMS:    {', '.join(p['synonyms'])}")
    print("BODY:")
    print(p["body"])
    print()

# COMMAND ----------

# MAGIC %md
# MAGIC ## Create or update the Pages
# MAGIC `draft` creates or updates drafts that only curators see; `publish` makes them visible to everyone and to
# MAGIC Genie One. Re-running updates Pages with the same title instead of creating duplicates.

# COMMAND ----------

import uuid
from databricks.sdk import WorkspaceClient

if MODE == "preview":
    dbutils.notebook.exit("preview mode: no API calls made. Set mode to draft or publish to write Pages.")
assert DOMAIN_ID, "Set the domain_id widget to the ID of the Peachtree domain."

api = WorkspaceClient().api_client
domain = f"domains/{DOMAIN_ID}"
state = "PUBLISHED" if MODE == "publish" else "DRAFT"

existing = {}
try:
    token = None
    while True:
        query = {"filter": f'domain = "{domain}"', "page_size": 100}
        if token:
            query["page_token"] = token
        resp = api.do("GET", "/api/2.0/knowledge/pages", query=query)
        for item in resp.get("pages", []):
            existing[item.get("display_name")] = item.get("name")
        token = resp.get("next_page_token")
        if not token:
            break
except Exception as e:
    print(f"Could not list existing Pages ({str(e)[:200]}). Will create only; titles that already exist will fail.")

results = []
for p in pages:
    payload = dict(p, domain=domain, state=state)
    try:
        if p["display_name"] in existing:
            name = existing[p["display_name"]]
            api.do("PATCH", f"/api/2.0/knowledge/{name}",
                   query={"update_mask": "body,synonyms,description,state"}, body=payload)
            results.append((p["display_name"], "updated", name))
        else:
            resp = api.do("POST", "/api/2.0/knowledge/pages",
                          query={"request_id": str(uuid.uuid4())}, body=payload)
            results.append((p["display_name"], "created", resp.get("name", "")))
    except Exception as e:
        results.append((p["display_name"], "FAILED", str(e)[:300]))

display(spark.createDataFrame(results, "page STRING, result STRING, detail STRING"))

# COMMAND ----------

# MAGIC %md
# MAGIC ## Then, in the UI
# MAGIC 1. **Certify** the Pages the demo relies on: on each Page, open the kebab menu, then **Assign certification
# MAGIC    > Certified**. At minimum: Atlanta Metro, Fiscal calendar, Net revenue, Active customer, Customer churn, Gross margin.
# MAGIC 2. **Certify** the metric views `orders_metrics` and `customer_metrics` the same way in Catalog Explorer.
# MAGIC 3. Optional: restrict **MANAGE PAGES** on the Peachtree domain to yourself, so other users can only
# MAGIC    suggest edits. It is granted to all account users by default.
