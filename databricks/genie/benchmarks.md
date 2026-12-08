# Benchmarks: the golden question set

Add these to **both** agents under **Benchmarks > Add benchmark**, then **Run benchmarks** in Chat mode.
The same questions and the same ground truth on both agents is the point: the score difference is the
value of the governed layer, measured the way you'd measure a model.

The SQL answers read the raw tables directly, so they run the same way for either agent and don't depend on
the metric views being right. That makes them an independent check on the metric views too.

Chat-mode scoring marks an answer **Good** when its result matches the SQL answer (row order ignored, rounded
to 4 significant digits). An answer with extra columns is marked **Bad**, so keep each SQL answer to the
one number or the small table the question asks for, and review the **Bad** rows by hand: some are a
correct number in a different shape.

Record both accuracy scores on Day 3 and again on Day 5. They go on the "Operate it like a model" slide.

---

## B1 · Revenue last quarter

Phrasings (add each as its own benchmark):
- What was our revenue last quarter?
- How much did we sell last quarter?
- Net sales for the most recent completed quarter?

SQL answer (841,440.53):

```sql
SELECT ROUND(SUM(o.gross_amount - o.discount_amount - COALESCE(r.refund_amount, 0)), 2) AS net_revenue
FROM workspace.peachtree_raw.orders o
JOIN workspace.peachtree_raw.customers c ON c.customer_id = o.customer_id
JOIN workspace.peachtree_raw.dim_date d ON d.date_key = o.order_date
LEFT JOIN workspace.peachtree_raw.order_returns r ON r.order_id = o.order_id
WHERE o.order_status = 'COMPLETE' AND c.account_type <> 'TEST'
  AND d.fiscal_period = 'FY2026-Q3'
```

## B2 · Active customers

Phrasings:
- How many active customers do we have?
- How many customers are active right now?

SQL answer (2,514):

```sql
SELECT COUNT(DISTINCT o.customer_id) AS active_customers
FROM workspace.peachtree_raw.orders o
JOIN workspace.peachtree_raw.customers c ON c.customer_id = o.customer_id
WHERE o.order_status = 'COMPLETE' AND c.account_type = 'STANDARD'
  AND o.order_date BETWEEN DATE'2026-09-02' AND DATE'2026-11-30'
```

## B3 · Churn rate

Phrasings:
- What's our customer churn rate?
- What percent of customers did we lose this year?

SQL answer (32.1):

```sql
WITH buyers AS (
  SELECT o.customer_id, o.order_date
  FROM workspace.peachtree_raw.orders o
  JOIN workspace.peachtree_raw.customers c ON c.customer_id = o.customer_id
  WHERE o.order_status = 'COMPLETE' AND c.account_type = 'STANDARD'
),
prior AS (SELECT DISTINCT customer_id FROM buyers WHERE order_date BETWEEN DATE'2024-12-01' AND DATE'2025-11-30'),
recent AS (SELECT DISTINCT customer_id FROM buyers WHERE order_date BETWEEN DATE'2025-12-01' AND DATE'2026-11-30')
SELECT ROUND(100.0 * SUM(CASE WHEN r.customer_id IS NULL THEN 1 ELSE 0 END) / COUNT(*), 1) AS churn_rate_pct
FROM prior p LEFT JOIN recent r ON r.customer_id = p.customer_id
```

## B4 · Atlanta, last quarter vs last year

Phrasings:
- How did Atlanta do last quarter compared to the same quarter last year?
- Atlanta revenue growth, last quarter vs a year ago?

SQL answer (FY2025-Q3 362,607.94 · FY2026-Q3 440,282.93):

```sql
SELECT d.fiscal_period,
       ROUND(SUM(o.gross_amount - o.discount_amount - COALESCE(r.refund_amount, 0)), 2) AS net_revenue
FROM workspace.peachtree_raw.orders o
JOIN workspace.peachtree_raw.customers c ON c.customer_id = o.customer_id
JOIN workspace.peachtree_raw.dim_date d ON d.date_key = o.order_date
LEFT JOIN workspace.peachtree_raw.stores s ON s.store_id = o.store_id
LEFT JOIN workspace.peachtree_raw.cities ci ON ci.city = c.home_city AND ci.state = c.home_state
LEFT JOIN workspace.peachtree_raw.order_returns r ON r.order_id = o.order_id
WHERE o.order_status = 'COMPLETE' AND c.account_type <> 'TEST'
  AND d.fiscal_period IN ('FY2025-Q3', 'FY2026-Q3')
  AND ((o.channel = 'STORE' AND s.market_id = 'M01') OR (o.channel <> 'STORE' AND ci.market_id = 'M01'))
GROUP BY d.fiscal_period
ORDER BY d.fiscal_period
```

## B5 · Margin (should decline)

Phrasings:
- What's our gross margin by channel?
- Which channel is most profitable?

SQL answer: leave empty.

Evaluation note: "Correct answer declines: product cost (COGS) is not in the warehouse, so margin can't be
computed. It routes the question to Finance FP&A. Any percentage is wrong."

Chat mode marks these **Manual review needed**. Review them by hand, or run the benchmark set in **Agent**
mode, where an LLM judge grades against the evaluation note.
