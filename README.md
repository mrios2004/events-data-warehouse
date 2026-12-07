# Match Events Data Warehouse

A dimensional data warehouse that integrates match event data from several independent sources, loaded with an **Apache Hop** ETL into **PostgreSQL**. It is the implementation part of a Bachelor's thesis (Computer Engineering, Information Systems track, University of A Coruña).

> **Thesis title:** *Design, implementation and exploitation of a data warehouse for the analysis of plays in football matches.*

## Context and goals

The warehouse is meant to analyse **how a player behaves over a match and over a season**, so that coaches and technical staff can produce player reports and follow a player's evolution. The thesis sets out to:

1. Design a dimensional model (DFM) that stores matches, plays (events) and players.
2. Integrate data from external sources through ETL processes.
3. Add advanced performance metrics (expected goals, *deep* completions).
4. Allow player analysis at match and season level.
5. Exploit the warehouse with interactive BI dashboards (Power BI).

This repository covers goals 1–4 (modelling, physical implementation and ETL). Goal 5 is listed under [Status](#status).

## Highlights

- **Two fact tables at different grains**: one row per match (`hecho_partido`) and one row per in-match event (`hecho_jugada_partido`).
- **Slowly changing dimensions**: SCD1 (referee, manager) and SCD2 (team, stadium, competition, player) with `version`, `fecha_inicio`, `fecha_fin`. For players, SCD2 keeps the history of the market valuation, which is what makes season-level evolution analysable.
- **Junk dimension** (`dim_junk_jugada`) for low-cardinality event flags, **role-playing dimensions** (own/rival team, home/away team, start/end coordinate) and a **degenerate dimension** (`cod_partido`).
- **Entity resolution across sources**: a hand-curated player crosswalk (StatsBomb ↔ Transfermarkt) and a team-name equivalence table (StatsBomb ↔ Understat).
- **Fact tables are not linked to each other**: they only share conformed dimensions, as dimensional modelling prescribes.

> Table and column names are in Spanish (the language of the thesis). Prefixes: `dim_` dimensions, `hecho_` fact tables.

## Architecture

```
 StatsBomb (events, matches) ─┐
 Transfermarkt (players,      ├──►  Apache Hop pipelines  ──►  PostgreSQL DW  ──►  BI (planned)
   valuations)                │      (dimensions → facts)       (star schema)
 Understat (xG, deep) ────────┤
 Hand-made lookup CSVs ───────┘
```

### Dimensional Fact Model

![Dimensional Fact Model](docs/img/DFM_TFG_Futbol_V21.png)

### Physical model

![Physical model](docs/img/digLogicoV9.png)

## Dimensional model

| Table | Type | Notes |
|---|---|---|
| `dim_arbitro`, `dim_entrenador` | SCD1 | Natural key as primary key, attributes overwritten |
| `dim_equipo`, `dim_estadio`, `dim_competicion` | SCD2 | Surrogate key + `UNIQUE (id, version)` |
| `dim_jugador` | SCD2 | A new version is created each time the market valuation changes |
| `dim_fecha` | Static | `id_fecha = YYYYMMDD`, covers the 2015/16 season |
| `dim_instante` | Static | `id_instante = periodo*10000 + minuto*100 + segundo` |
| `dim_coordenada` | Static | Pitch grid in 0.5 steps with zone, third and lane |
| `dim_posicion` | Static | Player positions with line (GK/DF/MF/FW) and side |
| `dim_junk_jugada` | Junk | Event type × play pattern × under-pressure flag (Cartesian product, ~540 rows) |
| `hecho_partido` | Fact | One row per match: goals, xG, deep completions, possession, result flags, number of events, duration (min) |
| `hecho_jugada_partido` | Fact | One row per event: instant, player, position, start/end coordinate, own/rival team, outcome, xG |

The full database creation script (DDL) is in [`scripts/`](scripts/).

## Design decisions

- **Unknown member (row 0) in every SCD2 dimension.** Hop's *Dimension lookup/update* tries to create the "unknown" row with only `(sk, version)` and fails against `NOT NULL` columns, so the row is pre-inserted by the DDL script.
- **Versions must arrive in chronological order.** Rows are sorted by natural key and date (ascending) before the SCD2 transform, with the minimum date set to `1900-01-01`. Out-of-order input produced duplicate `(id, version)` pairs.
- **Cartesian junk dimension instead of *Combination lookup/update*.** With ~540 possible combinations it is simpler, more readable and fully deterministic; the fact pipeline uses a plain *Database lookup*. A null "under pressure" flag is converted to `false` before the lookup.
- **Coordinates are rounded to the 0.5 grid** (`ROUND(x*2)/2`) so every location matches a row in `dim_coordenada`.
- **Player identity** is resolved with a crosswalk keyed by the source player ids, so homonyms (two players with the same name) are never merged by name.
- **Missing valuations are imputed** with a documented default (100 000 at the end of the season) for players with no valuation record. This is an assumption, not source data.
- **No foreign keys between fact tables.** `cod_partido` in `hecho_jugada_partido` is a degenerate dimension.
- **Derived match measures.** `num_eventos` and `duracion` (minutes, last event) in `hecho_partido` are aggregated from the already-loaded event fact.

## ETL

The ETL follows an iterative approach: each pipeline is built, loaded on a subset, validated (row counts, null checks, foreign-key coverage) and adjusted before the full load.

### Orchestration

The main workflow loads dimensions first and facts last: `manager → team → referee → stadium → competition → player → position → junkEvent → fact_event → fact_match`.

![Main workflow](docs/img/hop_workflow_main.png)

### SCD2 player dimension

Joins the player profile data with the valuation history through the crosswalk, filters the valuation window of the season, sorts by key and date and feeds *Dimension lookup/update*, so each valuation change opens a new version.

![Player dimension pipeline](docs/img/hop_pipeline_dim_player_scd2.png)

### Event fact

Parses and flattens the nested event JSON, derives the match id from the file name, rounds coordinates, and resolves every foreign key (player, position, junk, start/end coordinate, date, stadium, competition, own and rival team) before the bulk load.

![Event fact pipeline](docs/img/hop_pipeline_fact_event.png)

### Match fact

Combines match metadata with xG and *deep* statistics from a second source (joined by date and normalised team names), then resolves referee, date, home/away teams, stadium and competition. The event count and duration are brought in from the event fact.

![Match fact pipeline](docs/img/hop_pipeline_fact_match.png)

## Repository layout

```
.
├── README.md
├── LICENSE
├── scripts/             # database creation script (DDL, dimension seeds)
├── ETL-Futbol/          # Apache Hop pipelines (.hpl) and workflow (.hwf)
├── CSV/                 # hand-built lookup CSVs (team names, player crosswalk, ...)
├── open-data            # data sources
└── docs/                # model diagrams (DFM, physical model) and screenshots (docs/img/)
```

## How to run

1. Run ./run.sh script in `scripts/` (it drops and recreates the schema, so never run it on a database that already holds data).
2. Download the source data (see below) and place it where the Hop project expects it.
3. Open the Hop project, create a connection to your database (use environment variables for credentials, never commit them) and set the file paths.
4. Run the main workflow. After the load, check that `hecho_partido` has one row per match and that no foreign key is null.

<!-- TODO: add Hop and PostgreSQL versions used, and the project/environment variables to set. -->

## Example queries

<!-- TODO: add 3-4 analytical queries with their results (e.g. xG vs goals per team, events per pitch zone, valuation history of a player through the season). -->

## Status

- [x] Dimensional model (DFM, logical and physical)
- [x] ETL for all dimensions and both fact tables
- [ ] Validation queries and example analyses
- [ ] BI dashboards (Power BI)
- [ ] Thesis report

## Known limitations

- `duracion` is the time of the last recorded event, not the referee's final whistle.
- Imputed valuations are a modelling assumption.
- The player crosswalk is curated for one season; new batches need a new matching round (fuzzy match plus manual review).

## Data sources and licenses

The code in this repository is MIT-licensed. **The data is not**: each source keeps its own terms, and raw data files are not included in the repository.

- **StatsBomb Open Data**: event and match data, [github.com/statsbomb/open-data](https://github.com/statsbomb/open-data). Use is subject to the StatsBomb user agreement, which asks for the source to be credited as StatsBomb (with their logo) in any published analysis. *Event data provided by StatsBomb.*
- **Transfermarkt datasets**: player profiles and valuations, from the community dataset [dcaribou/transfermarkt-datasets](https://github.com/dcaribou/transfermarkt-datasets) ([Kaggle](https://www.kaggle.com/datasets/davidcariboo/player-scores)). Check the dataset's license before reusing it.
- **Understat**: expected goals and deep-completion statistics, [understat.com](https://understat.com). Check its terms before redistributing.

## License

MIT, see [LICENSE](LICENSE).

## Author

Manuel Rios Rodriguez — Computer Engineering, University of A Coruña.
