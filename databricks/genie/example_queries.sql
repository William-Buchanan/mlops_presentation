-- Governed agent: example SQL queries (trusted assets)
--
-- Add each block under Configure > Instructions > SQL queries (the UI may label it "Examples").
-- The title goes in the question field; the SQL goes in the editor. Parameters (:name) become trusted
-- assets: answers that use them are marked as verified.
--
-- These deliberately do NOT include the five demo questions word for word. They teach the patterns, and the
-- demo shows Genie generalizing from them. If rehearsal shows a demo question failing, add it here and say so
-- in the talk ("we added this one as a verified answer").
--
-- Also add the function workspace.peachtree.check_not_modeled under SQL functions.

-- Title: Net revenue for a market in a fiscal quarter
-- Parameters: market (String, e.g. Atlanta Metro), fiscal_period (String, e.g. FY2026-Q2)
SELECT market, fiscal_period, MEASURE(net_revenue) AS net_revenue
FROM workspace.peachtree.orders_metrics
WHERE market = :market AND fiscal_period = :fiscal_period
GROUP BY ALL;

-- Title: How did a market do this quarter compared with the same quarter last year?
-- Parameters: market (String), this_period (String, e.g. FY2026-Q2), last_year_period (String, e.g. FY2025-Q2)
SELECT fiscal_period, MEASURE(net_revenue) AS net_revenue
FROM workspace.peachtree.orders_metrics
WHERE market = :market AND fiscal_period IN (:this_period, :last_year_period)
GROUP BY ALL
ORDER BY fiscal_period;

-- Title: Net revenue by store for a market and fiscal quarter
-- Parameters: market (String), fiscal_period (String)
SELECT COALESCE(store_name, '(web and wholesale)') AS store, MEASURE(net_revenue) AS net_revenue
FROM workspace.peachtree.orders_metrics
WHERE market = :market AND fiscal_period = :fiscal_period
GROUP BY ALL
ORDER BY net_revenue DESC;

-- Title: Net revenue and average order value by channel for FY2025
SELECT channel, MEASURE(net_revenue) AS net_revenue, MEASURE(average_order_value) AS aov
FROM workspace.peachtree.orders_metrics
WHERE fiscal_year = 2025
GROUP BY ALL
ORDER BY channel;

-- Title: Active customers by segment
SELECT customer_segment, MEASURE(active_customers) AS active_customers
FROM workspace.peachtree.customer_metrics
GROUP BY ALL
ORDER BY customer_segment;

-- Title: Customer churn rate by home market
SELECT home_market,
       ROUND(MEASURE(customer_churn_rate_12m), 1) AS churn_rate_pct,
       MEASURE(churn_base_customers) AS customers_in_base
FROM workspace.peachtree.customer_metrics
GROUP BY ALL
ORDER BY churn_rate_pct DESC;

-- Title: What is our profit on wholesale orders?
-- Parameters: question (String, the user's question)
SELECT * FROM workspace.peachtree.check_not_modeled(:question);
