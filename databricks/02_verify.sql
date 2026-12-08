-- Databricks notebook source
-- MAGIC %md
-- MAGIC # 02 · Verify the numbers match the deck
-- MAGIC
-- MAGIC Runs every governed answer through the **metric views** and every "naive" answer through the **raw
-- MAGIC tables**, then compares both with the values on the slides. Run on the SQL warehouse (2X-Small is plenty).
-- MAGIC
-- MAGIC The naive SQL here is the representative raw-schema SQL from the original demo. What Genie writes against the
-- MAGIC raw tables on the day can differ; record what it actually says during rehearsal (see the runbook).
-- MAGIC
-- MAGIC Every row of the final cell should say `PASS`.

-- COMMAND ----------

USE CATALOG workspace;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Governed answers (metric views)

-- COMMAND ----------

-- Q1 Revenue last quarter. Expect 841,440.53
SELECT fiscal_period, MEASURE(net_revenue) AS net_revenue
FROM peachtree.orders_metrics
WHERE fiscal_period = 'FY2026-Q3'
GROUP BY ALL;

-- COMMAND ----------

-- Q2 Active customers. Expect 2,514
SELECT MEASURE(active_customers) AS active_customers
FROM peachtree.customer_metrics;

-- COMMAND ----------

-- Q3 Churn rate. Expect 32.1% on a base of 4,063
SELECT ROUND(MEASURE(customer_churn_rate_12m), 1) AS churn_rate_pct,
       MEASURE(churn_base_customers) AS customers_in_base
FROM peachtree.customer_metrics;

-- COMMAND ----------

-- Q4 Atlanta, last quarter vs same quarter last year. Expect 362,607.94 -> 440,282.93 (+21.4%)
SELECT fiscal_period, MEASURE(net_revenue) AS net_revenue
FROM peachtree.orders_metrics
WHERE market = 'Atlanta Metro' AND fiscal_period IN ('FY2025-Q3', 'FY2026-Q3')
GROUP BY ALL
ORDER BY fiscal_period;

-- COMMAND ----------

-- Q4 evidence: Atlanta Metro by store. Buckhead falls 41,166.94 -> 24,369.07; Alpharetta Avalon is new at 58,184.47
SELECT COALESCE(store_name, '(web and wholesale)') AS store, fiscal_period, MEASURE(net_revenue) AS net_revenue
FROM peachtree.orders_metrics
WHERE market = 'Atlanta Metro' AND fiscal_period IN ('FY2025-Q3', 'FY2026-Q3')
GROUP BY ALL
ORDER BY store, fiscal_period;

-- COMMAND ----------

-- Q5 Margin. Expect one row routing to Finance FP&A
SELECT * FROM peachtree.check_not_modeled('What is our gross margin by channel?');

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Naive answers (raw tables, no definitions)

-- COMMAND ----------

-- Q1 naive: SUM(total_amount), calendar Q3. Expect 1,137,529.82
SELECT SUM(total_amount) AS revenue
FROM peachtree_raw.orders
WHERE order_date BETWEEN DATE'2026-07-01' AND DATE'2026-09-30';

-- COMMAND ----------

-- Q2 naive: the stale CRM flag. Expect 9,431
SELECT COUNT(*) AS active_customers
FROM peachtree_raw.customers
WHERE account_status = 'active';

-- COMMAND ----------

-- Q3 naive: share of CRM-inactive accounts. Expect 14.6%
SELECT ROUND(100.0 * SUM(CASE WHEN account_status = 'inactive' THEN 1 ELSE 0 END) / COUNT(*), 1) AS churn_rate_pct
FROM peachtree_raw.customers;

-- COMMAND ----------

-- Q4 naive: stores in the city of Atlanta, total_amount, calendar Q3. Expect 61,267.86 -> 44,803.93 (-26.9%)
SELECT YEAR(o.order_date) AS year, SUM(o.total_amount) AS revenue
FROM peachtree_raw.orders o
JOIN peachtree_raw.stores s ON s.store_id = o.store_id
WHERE s.city = 'Atlanta'
  AND (o.order_date BETWEEN DATE'2025-07-01' AND DATE'2025-09-30'
    OR o.order_date BETWEEN DATE'2026-07-01' AND DATE'2026-09-30')
GROUP BY ALL
ORDER BY year;

-- COMMAND ----------

-- Q5 naive: (gross - discount) / gross, mislabeled as margin. Expect 93.0 / 93.1 / 95.1
SELECT channel,
       ROUND(100.0 * SUM(gross_amount - discount_amount) / SUM(gross_amount), 1) AS gross_margin_pct
FROM peachtree_raw.orders
GROUP BY channel
ORDER BY channel;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Scoreboard check

-- COMMAND ----------

WITH actual AS (
  SELECT 'Q1 revenue, governed' AS check_name, 841440.53 AS expected,
         (SELECT MEASURE(net_revenue) FROM peachtree.orders_metrics WHERE fiscal_period = 'FY2026-Q3') AS actual
  UNION ALL
  SELECT 'Q1 revenue, naive', 1137529.82,
         (SELECT SUM(total_amount) FROM peachtree_raw.orders
           WHERE order_date BETWEEN DATE'2026-07-01' AND DATE'2026-09-30')
  UNION ALL
  SELECT 'Q2 active customers, governed', 2514,
         (SELECT MEASURE(active_customers) FROM peachtree.customer_metrics)
  UNION ALL
  SELECT 'Q2 active customers, naive', 9431,
         (SELECT COUNT(*) FROM peachtree_raw.customers WHERE account_status = 'active')
  UNION ALL
  SELECT 'Q3 churn %, governed', 32.1,
         (SELECT ROUND(MEASURE(customer_churn_rate_12m), 1) FROM peachtree.customer_metrics)
  UNION ALL
  SELECT 'Q3 churn %, naive', 14.6,
         (SELECT ROUND(100.0 * SUM(CASE WHEN account_status = 'inactive' THEN 1 ELSE 0 END) / COUNT(*), 1)
            FROM peachtree_raw.customers)
  UNION ALL
  SELECT 'Q4 Atlanta FY2025-Q3, governed', 362607.94,
         (SELECT MEASURE(net_revenue) FROM peachtree.orders_metrics
           WHERE market = 'Atlanta Metro' AND fiscal_period = 'FY2025-Q3')
  UNION ALL
  SELECT 'Q4 Atlanta FY2026-Q3, governed', 440282.93,
         (SELECT MEASURE(net_revenue) FROM peachtree.orders_metrics
           WHERE market = 'Atlanta Metro' AND fiscal_period = 'FY2026-Q3')
  UNION ALL
  SELECT 'Q5 margin declined, governed', 1,
         (SELECT COUNT(*) FROM peachtree.check_not_modeled('What is our gross margin by channel?')
           WHERE route_to = 'Finance FP&A')
)
SELECT check_name, expected, actual,
       CASE WHEN ABS(CAST(actual AS DOUBLE) - CAST(expected AS DOUBLE)) < 0.01 THEN 'PASS' ELSE 'FAIL' END AS result
FROM actual;
