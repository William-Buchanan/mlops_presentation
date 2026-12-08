-- Databricks notebook source
-- MAGIC %md
-- MAGIC # 01 · Build the governed layer
-- MAGIC
-- MAGIC Everything the *governed* Genie agent stands on, built in **`workspace.peachtree`** from the raw tables:
-- MAGIC
-- MAGIC | Object | Kind | Role in the talk |
-- MAGIC | --- | --- | --- |
-- MAGIC | `fct_orders` | view | One row per order with the attribution rule applied and net revenue components |
-- MAGIC | `customer_activity` | view | One row per STANDARD customer with activity flags as of 2026-11-30 |
-- MAGIC | `orders_metrics` | **metric view** | Semantic layer: net revenue, gross sales, AOV, cancellation rate |
-- MAGIC | `customer_metrics` | **metric view** | Semantic layer: active customers, 12-month churn |
-- MAGIC | `market_membership` | view | Ontology: which cities and stores make up each market |
-- MAGIC | `glossary` | table | Ontology: business terms, what they mean, and the rule that decides |
-- MAGIC | `not_modeled` | table | What can't be answered and who owns it |
-- MAGIC | `check_not_modeled` | SQL function | Trusted asset Genie calls to decline and route |
-- MAGIC
-- MAGIC **Catalog:** written for `workspace`, the default catalog in Databricks Free Edition. If yours differs,
-- MAGIC find and replace `workspace.` in this notebook.
-- MAGIC
-- MAGIC **Demo date:** the data ends 2026-11-30 and every definition treats that day as "today". In production you
-- MAGIC would use `current_date()`; it's pinned here so the numbers in the deck never drift.
-- MAGIC
-- MAGIC Safe to re-run: everything is `CREATE OR REPLACE`.

-- COMMAND ----------

USE CATALOG workspace;
CREATE SCHEMA IF NOT EXISTS peachtree
  COMMENT 'Peachtree Outfitters governed layer: metric views, ontology tables, Genie context.';

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Base views
-- MAGIC The attribution rule from the ontology lives in `fct_orders.market`: STORE orders count toward the store's
-- MAGIC market, WEB and WHOLESALE orders toward the customer's home market. Without it there is no right answer to
-- MAGIC "how did Atlanta do?".

-- COMMAND ----------

CREATE OR REPLACE VIEW workspace.peachtree.fct_orders (
  order_id         COMMENT 'Order identifier. One row per order.',
  order_date       COMMENT 'Date the order was placed.',
  fiscal_year      COMMENT 'Fiscal year. The fiscal year starts Feb 1: FY2026 runs 2026-02-01 to 2027-01-31.',
  fiscal_quarter   COMMENT 'Fiscal quarter 1-4. Q1 Feb-Apr, Q2 May-Jul, Q3 Aug-Oct, Q4 Nov-Jan.',
  fiscal_period    COMMENT 'Fiscal quarter label, for example FY2026-Q3.',
  channel          COMMENT 'WEB, STORE or WHOLESALE.',
  store_name       COMMENT 'Store that fulfilled a STORE order. NULL for WEB and WHOLESALE orders.',
  market           COMMENT 'Attributed market. STORE orders count toward the market of the store; WEB and WHOLESALE orders count toward the home market of the customer.',
  customer_id      COMMENT 'Customer who placed the order.',
  customer_segment COMMENT 'Consumer, Pro or Wholesale.',
  account_type     COMMENT 'STANDARD, EMPLOYEE or TEST. TEST accounts are QA and never count in any metric.',
  order_status     COMMENT 'COMPLETE, CANCELLED, RETURNED or TEST. Only COMPLETE orders count as revenue.',
  gross_amount     COMMENT 'Merchandise value before discounts. Excludes tax and shipping.',
  discount_amount  COMMENT 'Discounts applied to the order.',
  refund_amount    COMMENT 'Refunds against the order, attributed to the original order date. 0 if none.',
  net_amount       COMMENT 'gross_amount - discount_amount - refund_amount. The basis of Net Revenue.'
)
COMMENT 'Governed order facts for Peachtree Outfitters: fiscal calendar, market attribution and net revenue components. Tax and shipping are deliberately excluded.'
AS
SELECT
  o.order_id,
  o.order_date,
  d.fiscal_year,
  d.fiscal_quarter,
  d.fiscal_period,
  o.channel,
  s.store_name,
  m.market_name AS market,
  o.customer_id,
  c.segment AS customer_segment,
  c.account_type,
  o.order_status,
  o.gross_amount,
  o.discount_amount,
  COALESCE(r.refund_amount, 0) AS refund_amount,
  o.gross_amount - o.discount_amount - COALESCE(r.refund_amount, 0) AS net_amount
FROM workspace.peachtree_raw.orders o
JOIN workspace.peachtree_raw.customers c ON c.customer_id = o.customer_id
JOIN workspace.peachtree_raw.dim_date d ON d.date_key = o.order_date
LEFT JOIN workspace.peachtree_raw.stores s ON s.store_id = o.store_id
LEFT JOIN workspace.peachtree_raw.cities ci ON ci.city = c.home_city AND ci.state = c.home_state
LEFT JOIN workspace.peachtree_raw.order_returns r ON r.order_id = o.order_id
LEFT JOIN workspace.peachtree_raw.markets m
  ON m.market_id = CASE WHEN o.channel = 'STORE' THEN s.market_id ELSE ci.market_id END;

-- COMMAND ----------

CREATE OR REPLACE VIEW workspace.peachtree.customer_activity (
  customer_id      COMMENT 'Customer identifier. STANDARD accounts only; EMPLOYEE and TEST accounts are never customers.',
  customer_segment COMMENT 'Consumer, Pro or Wholesale.',
  home_city        COMMENT 'Customer home city.',
  home_market      COMMENT 'Market that the customer home city belongs to.',
  as_of_date       COMMENT 'The demo date, treated as today: 2026-11-30.',
  is_active_90d    COMMENT 'At least one COMPLETE order in the 90 days ending on as_of_date (2026-09-02 to 2026-11-30).',
  in_prior_12m     COMMENT 'At least one COMPLETE order from 2024-12-01 to 2025-11-30. This is the churn base.',
  in_recent_12m    COMMENT 'At least one COMPLETE order from 2025-12-01 to 2026-11-30.'
)
COMMENT 'One row per STANDARD customer with activity flags as of 2026-11-30. Activity comes from orders, never from the deprecated CRM field account_status.'
AS
SELECT
  c.customer_id,
  c.segment AS customer_segment,
  c.home_city,
  m.market_name AS home_market,
  DATE'2026-11-30' AS as_of_date,
  COALESCE(bool_or(o.order_date BETWEEN DATE'2026-09-02' AND DATE'2026-11-30'), false) AS is_active_90d,
  COALESCE(bool_or(o.order_date BETWEEN DATE'2024-12-01' AND DATE'2025-11-30'), false) AS in_prior_12m,
  COALESCE(bool_or(o.order_date BETWEEN DATE'2025-12-01' AND DATE'2026-11-30'), false) AS in_recent_12m
FROM workspace.peachtree_raw.customers c
LEFT JOIN workspace.peachtree_raw.orders o
  ON o.customer_id = c.customer_id AND o.order_status = 'COMPLETE'
LEFT JOIN workspace.peachtree_raw.cities ci ON ci.city = c.home_city AND ci.state = c.home_state
LEFT JOIN workspace.peachtree_raw.markets m ON m.market_id = ci.market_id
WHERE c.account_type = 'STANDARD'
GROUP BY c.customer_id, c.segment, c.home_city, m.market_name;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Layer 1 · The semantic layer as metric views
-- MAGIC Each metric is defined once, with its filters, synonyms and owner. Query them with `MEASURE()`:
-- MAGIC
-- MAGIC ```sql
-- MAGIC SELECT market, MEASURE(net_revenue) FROM workspace.peachtree.orders_metrics
-- MAGIC WHERE fiscal_period = 'FY2026-Q3' GROUP BY ALL
-- MAGIC ```

-- COMMAND ----------

CREATE OR REPLACE VIEW workspace.peachtree.orders_metrics
WITH METRICS
LANGUAGE YAML
AS $$
version: 1.1
comment: "Certified order metrics for Peachtree Outfitters. Owner: Finance (Controller). TEST accounts are always excluded. Revenue counts COMPLETE orders only and never includes tax or shipping. 'Quarter' always means fiscal quarter; as of 2026-11-30 'last quarter' is FY2026-Q3."
source: workspace.peachtree.fct_orders
filter: account_type <> 'TEST'
dimensions:
  - name: order_date
    expr: order_date
    comment: "Date the order was placed."
  - name: fiscal_year
    expr: fiscal_year
    comment: "Fiscal year. FY starts Feb 1: FY2026 runs 2026-02-01 to 2027-01-31."
    synonyms: [FY, year]
  - name: fiscal_quarter
    expr: fiscal_quarter
    comment: "Fiscal quarter number 1-4. Q1 Feb-Apr, Q2 May-Jul, Q3 Aug-Oct, Q4 Nov-Jan."
  - name: fiscal_period
    expr: fiscal_period
    display_name: Fiscal quarter
    comment: "Fiscal quarter label such as FY2026-Q3. 'Last quarter' as of 2026-11-30 is FY2026-Q3 (2026-08-01 to 2026-10-31). 'Same quarter last year' is FY2025-Q3."
    synonyms: [quarter, fiscal quarter, period]
  - name: channel
    expr: channel
    comment: "WEB, STORE or WHOLESALE."
  - name: market
    expr: market
    comment: "Attributed market. STORE orders count toward the store's market; WEB and WHOLESALE toward the customer's home market. 'Atlanta' means the Atlanta Metro market."
    synonyms: [region, territory, metro, Atlanta, ATL]
  - name: store_name
    expr: store_name
    comment: "Fulfilling store for STORE orders. NULL for WEB and WHOLESALE."
    synonyms: [store, location]
  - name: customer_segment
    expr: customer_segment
    comment: "Consumer, Pro or Wholesale."
    synonyms: [segment]
measures:
  - name: net_revenue
    display_name: Net Revenue
    expr: "SUM(net_amount) FILTER (WHERE order_status = 'COMPLETE')"
    comment: "Certified. Owner: Finance (Controller). Gross sales minus discounts minus refunds on COMPLETE orders. Excludes tax and shipping. Use for any question about revenue or sales."
    synonyms: [revenue, sales, net sales, top line, turnover]
  - name: gross_sales
    display_name: Gross Sales
    expr: "SUM(gross_amount) FILTER (WHERE order_status = 'COMPLETE')"
    comment: "Certified. Owner: Finance. Merchandise value before discounts and refunds on COMPLETE orders."
    synonyms: [bookings, gross bookings]
  - name: refunds
    display_name: Refunds
    expr: "SUM(refund_amount) FILTER (WHERE order_status = 'COMPLETE')"
    comment: "Refunds attributed to the original order's period."
  - name: completed_orders
    display_name: Completed Orders
    expr: "COUNT(1) FILTER (WHERE order_status = 'COMPLETE')"
    comment: "Number of COMPLETE orders."
    synonyms: [orders, order count]
  - name: average_order_value
    display_name: Average Order Value
    expr: MEASURE(net_revenue) / MEASURE(completed_orders)
    comment: "Certified. Owner: Finance. Net revenue per COMPLETE order."
    synonyms: [AOV, basket size]
  - name: order_cancellation_rate
    display_name: Order Cancellation Rate (%)
    expr: "100.0 * COUNT(1) FILTER (WHERE order_status = 'CANCELLED') / COUNT(1)"
    comment: "Certified. Owner: Operations. Percent of orders cancelled. This is NOT customer churn."
    synonyms: [cancellation rate, cancel rate]
$$;

-- COMMAND ----------

CREATE OR REPLACE VIEW workspace.peachtree.customer_metrics
WITH METRICS
LANGUAGE YAML
AS $$
version: 1.1
comment: "Certified customer metrics. Owner: RevOps. A customer is a STANDARD account; EMPLOYEE and TEST accounts are never customers. Activity comes from COMPLETE orders as of 2026-11-30, never from the CRM field account_status."
source: workspace.peachtree.customer_activity
dimensions:
  - name: customer_segment
    expr: customer_segment
    comment: "Consumer, Pro or Wholesale."
    synonyms: [segment]
  - name: home_market
    expr: home_market
    comment: "Market the customer's home city belongs to. 'Atlanta' means the Atlanta Metro market."
    synonyms: [market, region, Atlanta, ATL]
  - name: home_city
    expr: home_city
    comment: "Customer home city. Use only when the user explicitly says 'city of Atlanta' or names a city."
measures:
  - name: active_customers
    display_name: Active Customers
    expr: "COUNT(1) FILTER (WHERE is_active_90d)"
    comment: "Certified. Owner: RevOps. STANDARD customers with at least one COMPLETE order in the trailing 90 days (2026-09-02 to 2026-11-30)."
    synonyms: [customers, active users, active accounts, customer count]
  - name: churn_base_customers
    display_name: Churn Base
    expr: "COUNT(1) FILTER (WHERE in_prior_12m)"
    comment: "STANDARD customers with a COMPLETE order in the prior 12 months (2024-12-01 to 2025-11-30)."
  - name: churned_customers
    display_name: Churned Customers
    expr: "COUNT(1) FILTER (WHERE in_prior_12m AND NOT in_recent_12m)"
    comment: "Customers in the churn base with no COMPLETE order in the most recent 12 months (2025-12-01 to 2026-11-30)."
  - name: customer_churn_rate_12m
    display_name: Customer Churn Rate, 12-month (%)
    expr: 100.0 * MEASURE(churned_customers) / MEASURE(churn_base_customers)
    comment: "Certified. Owner: RevOps. Percent of the churn base with no COMPLETE order in the most recent 12 months. Not the order cancellation rate."
    synonyms: [churn, churn rate, attrition, customer attrition, customer loss]
$$;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Layer 2 · The ontology as Unity Catalog objects
-- MAGIC The executable parts of the ontology live here: entity membership as a view, terms and rules as a table,
-- MAGIC and the attribution rule inside `fct_orders`.
-- MAGIC
-- MAGIC The glossary is the single source of truth for two outputs:
-- MAGIC - the Genie agent's instructions (last cell of this notebook), because Genie agents read their own
-- MAGIC   instructions, not Pages.
-- MAGIC - the **Pages** in the Peachtree domain on Discover (notebook `03_publish_pages`), which Genie One and
-- MAGIC   Genie Code read as part of Genie Ontology.

-- COMMAND ----------

CREATE OR REPLACE VIEW workspace.peachtree.market_membership (
  market       COMMENT 'Market name. Atlanta Metro is the default meaning of "Atlanta".',
  city         COMMENT 'Member city.',
  state        COMMENT 'State.',
  store_name   COMMENT 'Store in this city, if any.',
  store_opened COMMENT 'Date the store opened.'
)
COMMENT 'Ontology: which cities and stores make up each market. Atlanta Metro = Atlanta, Decatur, Marietta, Smyrna, Alpharetta, Roswell, Sandy Springs.'
AS
SELECT m.market_name, ci.city, ci.state, s.store_name, s.opened_date
FROM workspace.peachtree_raw.markets m
JOIN workspace.peachtree_raw.cities ci ON ci.market_id = m.market_id
LEFT JOIN workspace.peachtree_raw.stores s ON s.city = ci.city AND s.state = ci.state;

-- COMMAND ----------

CREATE OR REPLACE TABLE workspace.peachtree.glossary (
  page     STRING COMMENT 'The Page in the Peachtree domain that this term belongs to. 03_publish_pages publishes one Page per value.',
  term     STRING COMMENT 'A word or phrase people use in questions.',
  means    STRING COMMENT 'What it refers to at Peachtree.',
  maps_to  STRING COMMENT 'The governed object, field or rule it resolves to.',
  rule     STRING COMMENT 'When this meaning applies.',
  owner    STRING COMMENT 'Who decided it.'
)
COMMENT 'Ontology: business terms, synonyms and disambiguation rules. Source of truth for the Genie agent instructions and for the Pages in the Peachtree domain.';

INSERT INTO workspace.peachtree.glossary VALUES
  ('Atlanta Metro', 'Atlanta', 'The Atlanta Metro market (7 cities, 5 stores)', 'orders_metrics.market = "Atlanta Metro"', 'Default whenever the question is about revenue, growth or customers', 'Data Governance'),
  ('Atlanta Metro', 'ATL, metro Atlanta, the Atlanta market', 'The Atlanta Metro market', 'orders_metrics.market = "Atlanta Metro"', 'Always', 'Data Governance'),
  ('Atlanta Metro', 'city of Atlanta', 'Only the city of Atlanta itself', 'store city or customer home_city = "Atlanta"', 'Only when the user says "city of Atlanta" or names an address', 'Data Governance'),
  ('Fiscal calendar', 'quarter', 'Fiscal quarter. The fiscal year starts Feb 1', 'fiscal_period', 'Always. Never use calendar quarters', 'Finance'),
  ('Fiscal calendar', 'last quarter', 'FY2026-Q3, 2026-08-01 to 2026-10-31', 'fiscal_period = "FY2026-Q3"', 'As of 2026-11-30, the demo date', 'Finance'),
  ('Fiscal calendar', 'same quarter last year', 'FY2025-Q3', 'fiscal_period = "FY2025-Q3"', 'When compared with FY2026-Q3', 'Finance'),
  ('Net revenue', 'revenue, sales, net sales, top line', 'Net Revenue', 'orders_metrics.net_revenue', 'Always. Never total_amount, which includes tax and shipping', 'Finance (Controller)'),
  ('Gross sales', 'bookings, gross sales', 'Gross Sales', 'orders_metrics.gross_sales', 'Always', 'Finance'),
  ('Average order value', 'AOV, basket size', 'Average Order Value', 'orders_metrics.average_order_value', 'Always', 'Finance'),
  ('Customer', 'customer', 'A STANDARD account', 'customer_metrics', 'EMPLOYEE and TEST accounts are never customers', 'RevOps'),
  ('Active customer', 'active customers', 'STANDARD customers with a COMPLETE order in the last 90 days', 'customer_metrics.active_customers', 'Always. Never use account_status, a stale CRM flag', 'RevOps'),
  ('Customer churn', 'churn, attrition, customer loss', '12-month customer churn rate', 'customer_metrics.customer_churn_rate_12m', 'Churn is customers leaving, not orders being cancelled', 'RevOps'),
  ('Order cancellation rate', 'cancellation rate', 'Order cancellation rate', 'orders_metrics.order_cancellation_rate', 'Only when the user asks about cancelled orders', 'Operations'),
  ('Gross margin', 'margin, gross margin, profit, GM, COGS', 'Not modeled: product cost is not in the warehouse', 'check_not_modeled()', 'Decline and route to Finance FP&A. Never estimate it', 'Finance FP&A');

-- COMMAND ----------

CREATE OR REPLACE TABLE workspace.peachtree.not_modeled (
  topic    STRING        COMMENT 'Subject that cannot be answered from this data.',
  keywords ARRAY<STRING> COMMENT 'Words that signal the topic.',
  reason   STRING        COMMENT 'Why it is not available.',
  route_to STRING        COMMENT 'Team that owns the answer.'
)
COMMENT 'Questions this domain cannot answer, why, and who to ask instead.';

INSERT INTO workspace.peachtree.not_modeled VALUES
  ('Gross margin, COGS and profit', array('margin', 'gross margin', 'gm', 'cogs', 'cost of goods', 'profit', 'profitability'),
   'Product cost lives in the ERP and is not loaded to the warehouse. Any margin computed from this data would be wrong.', 'Finance FP&A'),
  ('Inventory', array('inventory', 'stock', 'on hand', 'sell-through'),
   'Inventory is not part of the orders domain.', 'Merchandising'),
  ('Foot traffic', array('foot traffic', 'visits', 'conversion rate', 'door count'),
   'Store traffic counters are not loaded.', 'Retail Operations'),
  ('Marketing spend', array('marketing spend', 'cac', 'roas', 'ad spend', 'acquisition cost'),
   'Marketing spend is not part of the orders domain.', 'Marketing Analytics');

-- COMMAND ----------

CREATE OR REPLACE FUNCTION workspace.peachtree.check_not_modeled(question STRING COMMENT 'The user question or the topic it asks about.')
RETURNS TABLE (topic STRING, reason STRING, route_to STRING)
COMMENT 'Call this for any question about margin, COGS, profit, inventory, foot traffic or marketing spend. Returns why it cannot be answered from this data and which team owns it. Report the result instead of computing an estimate.'
RETURN
  SELECT topic, reason, route_to
  FROM workspace.peachtree.not_modeled
  WHERE exists(keywords, k -> lower(question) LIKE concat('%', k, '%'));

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Ownership tags
-- MAGIC Optional. If your workspace restricts tag keys, skip this cell; nothing else depends on it.

-- COMMAND ----------

ALTER VIEW workspace.peachtree.orders_metrics SET TAGS ('certified' = 'true', 'owner' = 'Finance');
ALTER VIEW workspace.peachtree.customer_metrics SET TAGS ('certified' = 'true', 'owner' = 'RevOps');
ALTER TABLE workspace.peachtree.glossary SET TAGS ('layer' = 'ontology', 'owner' = 'Data Governance');

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Smoke test
-- MAGIC The full check is notebook **02_verify**. These two should read **841440.53** and **2514**.

-- COMMAND ----------

SELECT MEASURE(net_revenue) AS net_revenue_fy2026_q3
FROM workspace.peachtree.orders_metrics
WHERE fiscal_period = 'FY2026-Q3';

-- COMMAND ----------

SELECT MEASURE(active_customers) AS active_customers
FROM workspace.peachtree.customer_metrics;

-- COMMAND ----------

SELECT * FROM workspace.peachtree.check_not_modeled('What is our gross margin by channel?');

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Genie instructions, compiled from the glossary
-- MAGIC Copy the single cell of output into the governed Genie agent under **Configure > Instructions > Text**,
-- MAGIC below the fixed rules in `genie/governed_instructions.md`. Re-run after any glossary change.

-- COMMAND ----------

SELECT concat_ws('\n', collect_list(line)) AS glossary_instructions
FROM (
  SELECT concat('- "', term, '" means ', means, ' (', maps_to, '). ', rule, '. Owner: ', owner, '.') AS line
  FROM workspace.peachtree.glossary
);
