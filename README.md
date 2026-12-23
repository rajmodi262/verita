# Verita (first version)

Upload a table of payments and get a dashboard, a fraud score and a written report, with the formula behind each number.

> **A newer version exists.** [Verita v2](https://github.com/rajmodi262/verita-v2) focuses on money laundering and signed case reports.

![Dashboard that Verita builds from an uploaded file](docs/screenshots/02-studio-dashboard.png)

## What it does

- **Dashboard.** It studies each column, then draws fitting charts. You can move, resize and query them in SQL.
- **Fraud score.** XGBoost on the public ULB card-fraud dataset of 284,000 payments. The default run uses a sample of 150,000.
- **Investigator.** An agent tests its ideas with real queries. Each step is stored with a hash, so a later change can be noticed.

![Investigator with its queries](docs/screenshots/09-investigator.png)

## Result

On payments held back from training: ROC-AUC about 0.99 and PR-AUC about 0.88. Only 0.17% of the payments are fraud, so the second number matters more. At the normal limit it found 54 of 63 frauds with 6 false alarms.

On 130,000 further payments that it had never seen: ROC-AUC 0.978 and PR-AUC 0.847.

## Run it

On Windows, open `start.bat`. On other systems:

```bash
git clone https://github.com/rajmodi262/verita.git
cd verita
docker compose up --build
```

Tests: 110 for the server, 10 for the page. The real card data is not included; without `data/creditcard.csv` the app trains on invented payments and says so.

## Data model

The app keeps a log of each run, each query and each investigation. They share a `dataset_id`.

```mermaid
erDiagram

  analysis_runs {
    integer id
    string dataset_id
    string filename
    string title
    integer row_count
    integer column_count
    float quality_score
    string quality_grade
  }
  query_log {
    integer id
    string dataset_id
    text sql
    integer row_count
    float elapsed_ms
    string mode
    boolean ok
    datetime created_at
  }
  investigations {
    integer id
    string dataset_id
    string goal
    string risk_level
    integer finding_count
    string chain_head
    string memo_mode
    datetime created_at
  }
```

## Limits

- The fraud data is from 2013 and its columns are hidden behind codes. Results on another bank's data are unknown.
- The start page still shows design numbers (recall 94.7%, "8-hop network"). They are not measured. Use the numbers above.
- The hash chain notices a changed finding, but not changed result rows or a changed memo. Anyone who can edit the record can also build a new chain.
- The investigator runs five fixed checks. It also raises alarms on ordinary data, such as shop sales.
- The text check looks for words without understanding "not".
- The language-model summary is optional. Without a key, written rules make the text.

More: [architecture](ARCHITECTURE.md) and [business case](BUSINESS_CASE.md)
