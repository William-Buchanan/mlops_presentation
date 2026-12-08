# Correct, but Wrong: demo materials

Talk: semantic and ontology layers for trustworthy AI analytics (30 min, 10 min demo).

- Deck: https://claude.ai/artifact/AsEgtyQXwzw72GiHJ74f1r
- Demo: https://claude.ai/artifact/XD21Xmu6PEBnqCaeTA9Mt1
- Script: https://claude.ai/artifact/Lwfs2hL8FTwyEFKpBdjHPS

**Databricks edition:** the same talk with the demo on Databricks Free Edition, using metric views,
Genie Ontology (a domain and certified Pages) and two Genie agents. Setup and the five-day plan are in [`databricks/README.md`](databricks/README.md).

- Deck: https://claude.ai/artifact/X8AY5XNm95JrKRXD5UfEzQ (source in `deck-databricks/`)
- Script: https://claude.ai/artifact/DNvAaU2emVxRTtmiKs6JR5

## Contents

| Path | What it is |
| --- | --- |
| `data/generate_data.py` | Seeded (11), stdlib-only generator for the fictional retailer Peachtree Outfitters |
| `data/peachtree.db`, `data/csv/` | The generated data: 34,254 orders, 11,047 customers, 10 stores, Feb 2024 – Nov 2026 |
| `data/bundle.json` | The same data, packed for the browser demo |
| `semantic/semantic_layer.yml` | Governed metrics, filters, fiscal calendar, deprecated columns, not-modeled list |
| `semantic/ontology.ttl` | Entities, relationships, synonyms and disambiguation rules ("Atlanta" → Atlanta Metro) |
| `demo/scenarios.json` | The five questions with naive and governed SQL (runs in SQLite and AlaSQL) |
| `demo/peachtree_demo.html` | Source of the demo page |
| `deck/` | Source of the slide deck: `deck.json` (slide order), `deck.css`, one HTML file per slide with speaker notes in `<aside>` |

## Expected results (as of 2026-11-30)

| Question | Raw schema | Governed |
| --- | --- | --- |
| Revenue last quarter | $1,137,530 | $841,441 |
| Active customers | 9,431 | 2,514 |
| Churn rate | 14.6% | 32.1% |
| Atlanta, Q3 vs last year | −26.9% | +21.4% |
| Gross margin by channel | 93–95% | Declined (no cost data) |

Regenerate with `python data/generate_data.py`. Set `PT_SEED` to try another seed; the numbers above assume 11.
