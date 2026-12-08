# Databricks notebook source
# MAGIC %md
# MAGIC # 00 · Load the raw Peachtree tables
# MAGIC
# MAGIC Loads the seven CSVs from `data/csv/` into **`workspace.peachtree_raw`**. These raw tables are what the
# MAGIC *raw* Genie agent sees: real column names and types, no comments, no definitions.
# MAGIC
# MAGIC **Compute:** serverless notebook compute. Takes about a minute; the data is ~35k orders.
# MAGIC
# MAGIC **Where the CSVs come from**, in order of preference:
# MAGIC 1. This repo cloned as a Git folder: leave `csv_dir` empty and the notebook finds `../data/csv`.
# MAGIC 2. A Unity Catalog volume you uploaded the seven CSVs to: set `csv_dir` to, for example,
# MAGIC    `/Volumes/workspace/peachtree_raw/landing`.
# MAGIC
# MAGIC Safe to re-run: every table is overwritten.

# COMMAND ----------

dbutils.widgets.text("catalog", "workspace", "Catalog")
dbutils.widgets.text("csv_dir", "", "CSV folder (blank = ../data/csv)")

CATALOG = dbutils.widgets.get("catalog").strip() or "workspace"
RAW = f"{CATALOG}.peachtree_raw"

import os

csv_dir = dbutils.widgets.get("csv_dir").strip()
if not csv_dir:
    # In a Git folder, a notebook's working directory is the folder that holds it.
    csv_dir = os.path.abspath(os.path.join(os.getcwd(), "..", "data", "csv"))
print("Reading CSVs from", csv_dir)
missing = [t for t in ["orders", "order_returns", "customers", "stores", "markets", "cities", "dim_date"]
           if not os.path.exists(os.path.join(csv_dir, f"{t}.csv"))]
assert not missing, f"Missing CSVs in {csv_dir}: {missing}. Set the csv_dir widget."

# COMMAND ----------

spark.sql(f"CREATE SCHEMA IF NOT EXISTS {RAW} COMMENT 'Peachtree Outfitters raw tables, as landed. No business definitions.'")
spark.sql(f"CREATE SCHEMA IF NOT EXISTS {CATALOG}.peachtree COMMENT 'Peachtree Outfitters governed layer: metric views, ontology tables, Genie context.'")

# COMMAND ----------

# Column types per table. Every CSV is read as text, then cast, so types never depend on inference.
SCHEMAS = {
    "orders": [
        ("order_id", "STRING"), ("order_date", "DATE"), ("customer_id", "STRING"), ("channel", "STRING"),
        ("store_id", "STRING"), ("order_status", "STRING"), ("gross_amount", "DECIMAL(12,2)"),
        ("discount_amount", "DECIMAL(12,2)"), ("tax_amount", "DECIMAL(12,2)"),
        ("shipping_amount", "DECIMAL(12,2)"), ("total_amount", "DECIMAL(12,2)"),
    ],
    "order_returns": [
        ("return_id", "STRING"), ("order_id", "STRING"), ("return_date", "DATE"),
        ("refund_amount", "DECIMAL(12,2)"), ("return_type", "STRING"),
    ],
    "customers": [
        ("customer_id", "STRING"), ("customer_name", "STRING"), ("segment", "STRING"),
        ("account_type", "STRING"), ("account_status", "STRING"), ("home_city", "STRING"),
        ("home_state", "STRING"), ("created_date", "DATE"),
    ],
    "stores": [
        ("store_id", "STRING"), ("store_name", "STRING"), ("city", "STRING"), ("state", "STRING"),
        ("market_id", "STRING"), ("opened_date", "DATE"),
    ],
    "markets": [("market_id", "STRING"), ("market_name", "STRING")],
    "cities": [("city", "STRING"), ("state", "STRING"), ("market_id", "STRING")],
    "dim_date": [
        ("date_key", "DATE"), ("calendar_year", "INT"), ("calendar_quarter", "INT"), ("calendar_month", "INT"),
        ("fiscal_year", "INT"), ("fiscal_quarter", "INT"), ("fiscal_month", "INT"), ("fiscal_period", "STRING"),
    ],
}

EXPECTED_ROWS = {"orders": 34254, "order_returns": 3416, "customers": 11047, "stores": 10,
                 "markets": 6, "cities": 15, "dim_date": 1096}

# COMMAND ----------

import pandas as pd

for table, cols in SCHEMAS.items():
    pdf = pd.read_csv(os.path.join(csv_dir, f"{table}.csv"), dtype=str, keep_default_na=False)
    assert list(pdf.columns) == [c for c, _ in cols], f"{table}: unexpected columns {list(pdf.columns)}"
    casts = [f"CAST(NULLIF(`{c}`, '') AS {t}) AS `{c}`" for c, t in cols]
    (spark.createDataFrame(pdf).selectExpr(*casts)
        .write.mode("overwrite").option("overwriteSchema", "true")
        .saveAsTable(f"{RAW}.{table}"))
    n = spark.table(f"{RAW}.{table}").count()
    status = "ok" if n == EXPECTED_ROWS[table] else f"EXPECTED {EXPECTED_ROWS[table]}"
    print(f"{RAW}.{table:<14} {n:>7,} rows  {status}")

# COMMAND ----------

# MAGIC %md
# MAGIC Every line above should end in `ok`. If any row count differs, the CSVs were regenerated with a different
# MAGIC seed or edited; re-run `python data/generate_data.py` locally (seed 11) and copy the CSVs again.
# MAGIC
# MAGIC Next: **01_governed_layer** (run it on the SQL warehouse or serverless notebook compute).
