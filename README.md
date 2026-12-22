# Support Ticket Analysis Dashboard (MySQL + Power BI)

An end-to-end analytics project that turns raw support-ticket data into a two-page Power BI dashboard. Ticket data is modelled and cleaned in **MySQL**, then analysed in **Power BI** with DAX measures. Built from my background in application support, where tickets, SLAs and backlog are everyday metrics.

## Dashboard Preview

![Dashboard page 1](page1.png)
![Dashboard page 2](page2.png)

[View the full dashboard (PDF)](Support%20ticket%20system.pdf)

> **Note:** the dataset is synthetic. I generated it with SQL, and the September incident described below was simulated to show how the dashboard surfaces a problem like this. No real company data is used.

## Business question

Is the support desk meeting its SLAs, where are tickets breaching, and how quickly can a problem be spotted?

## Key findings

| Metric | Value |
|---|---|
| Total tickets (Jan–Nov 2026) | 8,000 |
| SLA compliance | 77.9% |
| Average resolution time | 46.2 hours |
| Open tickets (as of 1 Dec 2026) | 111 |
| Reopen rate | 7.4% |

1. **A mid-September incident is clearly visible.** Weekly SLA compliance fell to **60.8%** in the week of 14 Sep 2026, against a typical range of roughly 70–85%.
2. **Performance tickets drove it.** That week, the Performance category's breach rate was **55.3%**, compared with **24.2%** across the full year.
3. **It was a resolution problem, not a volume problem.** Ticket volume that week (171 tickets) was normal, and monthly volume is steady at about 700–800. The desk received the usual workload and resolved it more slowly.
4. **Reopens rose too.** The reopen rate was 10.5% that week, against 7.4% overall.
5. **Open backlog is concentrated in recent weeks.** Of 111 open tickets, 26 are 3–7 days old, 41 are 8–14 days old and 44 are 15+ days old.

**Suggested actions:** alert when weekly SLA compliance drops below about 70%, review how Performance tickets are triaged and prioritised, and track the 15+ day open tickets until they are cleared.

## Dashboard

| Overview | Deep dive |
|---|---|
| ![Overview page](screenshots/overview.png) | ![Deep dive page](screenshots/deep-dive.png) |

- **Overview:** KPI cards, monthly ticket volume, weekly SLA compliance with a 75% reference line, SLA breach rate by category, tickets by priority, and slicers for date range, priority and team.
- **Deep dive:** open tickets by age, monthly backlog (created vs resolved, with the running backlog), and an agent workload table.

## Data

Generated with SQL in MySQL 8:

- **tickets:** 8,000 rows with created and resolved timestamps, priority (P1–P4), category (6 types), status, channel, assigned agent and a reopened flag
- **agents:** 8 agents across teams L1, L2 and L3
- **sla_policy:** resolution targets of 4 h (P1), 24 h (P2), 72 h (P3) and 120 h (P4)

Two adjustments were made to the generated data to make it realistic:

- **Simulated incident:** Performance tickets in the week of 15–21 Sep were pushed to higher priority, which shows up in SLA compliance.
- **Open-ticket clean-up:** most older "open" tickets were closed, leaving a small long tail, so the aging chart reflects a plausible helpdesk.

## Approach

### 1. SQL layer

Views do the heavy lifting, and Power BI connects to them:

| View | Purpose |
|---|---|
| `v_ticket_detail` | Base view joining tickets, agents and SLA policy. Calculates resolution hours, SLA status (Met / Breached / Within SLA) and age in days |
| `v_monthly_summary` | Tickets, average resolution and SLA compliance per month |
| `v_category_performance` | Volume, resolution time, breach rate and reopen rate per category |
| `v_agent_performance` | Workload and SLA by agent, with a ranking window function |
| `v_open_aging` | Open tickets bucketed by age (0–2, 3–7, 8–14, 15+ days) |
| `v_monthly_backlog` | Created vs resolved per month with a running backlog (CTEs and window function) |

SQL concepts used: joins, `CASE` logic, date functions, CTEs and window functions (`RANK`, running `SUM`).

**SLA logic:** a closed ticket is *Met* if resolved within its target. An open ticket past its target counts as *Breached*. An open ticket still within its target is excluded from the compliance rate. A fixed as-of date (1 Dec 2026) keeps results reproducible.

### 2. Power BI model

- `Tickets` (from `v_ticket_detail`), `Backlog` (from `v_monthly_backlog`) and a `DateTable` built in DAX, related on the created date
- Slicers for date range, priority and team, synced across both pages

Key measures:

```dax
Total Tickets = COUNTROWS(Tickets)
Open Tickets = CALCULATE(COUNTROWS(Tickets), Tickets[status] = "Open")
Avg Resolution Hrs = AVERAGE(Tickets[resolution_hrs])
SLA Met = CALCULATE(COUNTROWS(Tickets), Tickets[sla_status] = "Met")
SLA Breached = CALCULATE(COUNTROWS(Tickets), Tickets[sla_status] = "Breached")
SLA Compliance % = DIVIDE([SLA Met], [SLA Met] + [SLA Breached])
SLA Breach % = DIVIDE([SLA Breached], [SLA Met] + [SLA Breached])
Reopen % = DIVIDE(SUM(Tickets[reopened_flag]), [Total Tickets])
```

### 3. Validation

The dashboard's headline numbers (total tickets, SLA compliance and average resolution hours) were cross-checked against the same calculations run directly in SQL. The aging chart and backlog line both reconcile to the open ticket count (111).

## Limitations

- The data is synthetic. Agent assignment is random, so differences between agents are noise and no conclusions should be drawn from the agent table.
- November is a partial month (data ends around 27 Nov), so it is excluded from the monthly volume trend.
- Only resolution targets are used. First-response targets are not analysed.
- The backlog chart is built from a separate view and is not affected by the slicers.

## Repository structure

```
support-ticket-dashboard/
├── README.md
├── sql/
│   ├── 01_schema.sql
│   ├── 02_generate_tickets.sql
│   ├── 03_september_incident.sql
│   ├── 04_open_ticket_cleanup.sql
│   └── 05_views.sql
├── powerbi/
│   └── Support Ticket Analysis.pbix
└── screenshots/
    ├── overview.png
    └── deep-dive.png
```

## How to reproduce

1. Install MySQL 8 and run the scripts in `sql/` in order.
2. Open the `.pbix` in Power BI Desktop. The MySQL connector (MySQL Connector/NET) must be installed.
3. Update the data source to your `localhost` server and the `support_desk` database, then refresh.

## Tools

MySQL 8 · MySQL Workbench · Power BI Desktop · DAX

## Author

Pon Amaravathi Vetrivel, Bengaluru. Feedback is welcome.
