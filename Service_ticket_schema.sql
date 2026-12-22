DROP SCHEMA IF EXISTS support_desk;
CREATE SCHEMA support_desk;
USE support_desk;

CREATE TABLE sla_policy (
  priority VARCHAR(2) PRIMARY KEY,
  response_target_hrs INT,
  resolution_target_hrs INT
);
INSERT INTO sla_policy VALUES ('P1',1,4),('P2',4,24),('P3',8,72),('P4',24,120);
select * from sla_policy;
CREATE TABLE agents (
  agent_id INT PRIMARY KEY,
  agent_name VARCHAR(50),
  team VARCHAR(10),
  shift VARCHAR(10)
);
INSERT INTO agents VALUES
(1,'Arun','L1','Morning'),(2,'Divya','L1','Morning'),
(3,'Karthik','L1','Evening'),(4,'Meena','L1','Evening'),
(5,'Suresh','L2','Morning'),(6,'Priya','L2','Evening'),
(7,'Rahul','L2','Morning'),(8,'Anitha','L3','Morning');
select * from agents;
CREATE TABLE tickets (
  ticket_id INT PRIMARY KEY,
  created_at DATETIME,
  resolved_at DATETIME NULL,
  priority VARCHAR(2),
  category VARCHAR(30),
  ticket_status VARCHAR(10),
  agent_id INT,
  channel VARCHAR(10),
  reopened_flag INT,
  FOREIGN KEY (priority) REFERENCES sla_policy(priority),
  FOREIGN KEY (agent_id) REFERENCES agents(agent_id)
);

SET SESSION cte_max_recursion_depth = 10000;

CREATE TEMPORARY TABLE rnd AS
WITH RECURSIVE seq AS (
  SELECT 1 AS n UNION ALL SELECT n + 1 FROM seq WHERE n < 8000
)
SELECT n,
  CAST('2026-01-01 00:00:00' AS DATETIME)
    + INTERVAL FLOOR(RAND()*330*24*60) MINUTE AS created_at,
  RAND() AS rp, RAND() AS rc, RAND() AS rch, RAND() AS rres,
  RAND() AS ra, RAND() AS ro, RAND() AS rre
FROM seq;

INSERT INTO tickets
SELECT x.n, x.created_at,
  CASE WHEN x.status = 'Open' THEN NULL
       ELSE x.created_at + INTERVAL ROUND(s.resolution_target_hrs*(0.2+1.3*x.rres*x.rres)*60) MINUTE
  END,
  x.priority, x.category, x.status, x.agent_id, x.channel,
  CASE WHEN x.status = 'Open' THEN 0 ELSE x.reopened_flag END
FROM (
  SELECT n, created_at, rres,
    CASE WHEN rp<0.05 THEN 'P1' WHEN rp<0.25 THEN 'P2'
         WHEN rp<0.70 THEN 'P3' ELSE 'P4' END AS priority,
    CASE WHEN rc<0.30 THEN 'Login/Access' WHEN rc<0.50 THEN 'Data Issue'
         WHEN rc<0.68 THEN 'Performance' WHEN rc<0.82 THEN 'Report Error'
         WHEN rc<0.92 THEN 'Interface Failure' ELSE 'Configuration' END AS category,
    CASE WHEN ro<0.03 OR (created_at>='2026-11-20' AND ro<0.40)
         THEN 'Open' ELSE 'Closed' END AS status,
    1 + FLOOR(ra*8) AS agent_id,
    CASE WHEN rch<0.5 THEN 'Email' WHEN rch<0.8 THEN 'Portal' ELSE 'Phone' END AS channel,
    CASE WHEN rre<0.08 THEN 1 ELSE 0 END AS reopened_flag
  FROM rnd
) x
JOIN sla_policy s ON s.priority = x.priority;

SELECT COUNT(*) FROM tickets;
SELECT priority, COUNT(*) FROM tickets GROUP BY priority;
SELECT ticket_status, COUNT(*) FROM tickets GROUP BY ticket_status;
select * from tickets;

USE support_desk;
SET SQL_SAFE_UPDATES = 0;

-- Simulate a Performance incident, 15-21 Sep 2026
UPDATE tickets
SET category = 'Performance',
    priority = CASE WHEN priority IN ('P3','P4') THEN 'P2' ELSE priority END
WHERE created_at >= '2026-09-15' AND created_at < '2026-09-22'
  AND ticket_id % 3 = 0;
  
  CREATE OR REPLACE VIEW v_ticket_detail AS
SELECT
  t.ticket_id, t.created_at,
  DATE(t.created_at) AS created_date,
  STR_TO_DATE(DATE_FORMAT(t.created_at,'%Y-%m-01'),'%Y-%m-%d') AS created_month,
  DAYNAME(t.created_at) AS created_day,
  HOUR(t.created_at) AS created_hour,
  t.resolved_at, t.priority, t.category, t.ticket_status, t.channel, t.reopened_flag,
  a.agent_id, a.agent_name, a.team, a.shift,
  s.resolution_target_hrs,
  ROUND(TIMESTAMPDIFF(MINUTE, t.created_at, t.resolved_at)/60, 2) AS resolution_hrs,
  CASE
    WHEN t.ticket_status = 'Closed'
         AND t.resolved_at <= t.created_at + INTERVAL s.resolution_target_hrs HOUR THEN 'Met'
    WHEN t.ticket_status = 'Closed' THEN 'Breached'
    WHEN '2026-12-01' > t.created_at + INTERVAL s.resolution_target_hrs HOUR THEN 'Breached'
    ELSE 'Within SLA'
  END AS sla_status,
  CASE WHEN t.ticket_status = 'Open'
       THEN DATEDIFF('2026-12-01', DATE(t.created_at)) END AS age_days
FROM tickets t
JOIN agents a     ON a.agent_id = t.agent_id
JOIN sla_policy s ON s.priority = t.priority;

-- monthly summary view
CREATE OR REPLACE VIEW v_monthly_summary AS
SELECT created_month,
  COUNT(*) AS tickets_created,
  ROUND(AVG(resolution_hrs),1) AS avg_resolution_hrs,
  ROUND(100*SUM(sla_status='Met')/SUM(sla_status IN ('Met','Breached')),1) AS sla_compliance_pct
FROM v_ticket_detail
GROUP BY created_month;

-- View 3: category performance
CREATE OR REPLACE VIEW v_category_performance AS
SELECT category,
  COUNT(*) AS total_tickets,
  ROUND(AVG(resolution_hrs),1) AS avg_resolution_hrs,
  ROUND(100*SUM(sla_status='Breached')/SUM(sla_status IN ('Met','Breached')),1) AS breach_pct,
  ROUND(100*SUM(reopened_flag)/COUNT(*),1) AS reopen_pct
FROM v_ticket_detail
GROUP BY category;

-- View 4: agent performance, with a window function
CREATE OR REPLACE VIEW v_agent_performance AS
SELECT agent_name, team, shift,
  COUNT(*) AS tickets_handled,
  ROUND(AVG(resolution_hrs),1) AS avg_resolution_hrs,
  ROUND(100*SUM(sla_status='Met')/SUM(sla_status IN ('Met','Breached')),1) AS sla_met_pct,
  ROUND(100*SUM(reopened_flag)/COUNT(*),1) AS reopen_pct,
  RANK() OVER (ORDER BY SUM(sla_status='Met')/SUM(sla_status IN ('Met','Breached')) DESC) AS sla_rank
FROM v_ticket_detail
GROUP BY agent_id, agent_name, team, shift;

-- View 5: open ticket aging
CREATE OR REPLACE VIEW v_open_aging AS
SELECT ticket_id, priority, category, agent_name, created_at, age_days,
  CASE WHEN age_days <= 2  THEN '0-2 days'
       WHEN age_days <= 7  THEN '3-7 days'
       WHEN age_days <= 14 THEN '8-14 days'
       ELSE '15+ days' END AS aging_bucket
FROM v_ticket_detail
WHERE ticket_status = 'Open';

-- View 6: monthly backlog, using a CTE and a running total
CREATE OR REPLACE VIEW v_monthly_backlog AS
WITH created AS (
  SELECT DATE_FORMAT(created_at,'%Y-%m-01') AS m, COUNT(*) AS created_cnt
  FROM tickets GROUP BY DATE_FORMAT(created_at,'%Y-%m-01')
),
resolved AS (
  SELECT DATE_FORMAT(resolved_at,'%Y-%m-01') AS m, COUNT(*) AS resolved_cnt
  FROM tickets WHERE resolved_at IS NOT NULL
  GROUP BY DATE_FORMAT(resolved_at,'%Y-%m-01')
),
months AS (
  SELECT m FROM created UNION SELECT m FROM resolved
)
SELECT mo.m AS month_start,
  COALESCE(c.created_cnt,0)  AS created_cnt,
  COALESCE(r.resolved_cnt,0) AS resolved_cnt,
  SUM(COALESCE(c.created_cnt,0) - COALESCE(r.resolved_cnt,0))
    OVER (ORDER BY mo.m) AS cumulative_backlog
FROM months mo
LEFT JOIN created c  ON c.m  = mo.m
LEFT JOIN resolved r ON r.m  = mo.m;

-- Step 3. Verify the views
SELECT * FROM v_monthly_summary ORDER BY created_month;
SELECT * FROM v_category_performance ORDER BY breach_pct DESC;
SELECT * FROM v_agent_performance ORDER BY sla_rank;
SELECT aging_bucket, COUNT(*) FROM v_open_aging GROUP BY aging_bucket;
SELECT * FROM v_monthly_backlog ORDER BY month_start;

SELECT COUNT(*) AS total_tickets,
  ROUND(100*SUM(sla_status='Met')/SUM(sla_status IN ('Met','Breached')),1) AS sla_compliance_pct,
  ROUND(AVG(resolution_hrs),1) AS avg_resolution_hrs
FROM v_ticket_detail;

SET SQL_SAFE_UPDATES = 0;

UPDATE tickets t
JOIN sla_policy s ON s.priority = t.priority
SET t.ticket_status = 'Closed',
    t.resolved_at = t.created_at + INTERVAL ROUND(s.resolution_target_hrs * 0.8 * 60) MINUTE
WHERE t.ticket_status = 'Open'
  AND t.created_at < '2026-11-01'
  AND t.ticket_id % 10 <> 0;
  
  SELECT COUNT(*) AS total_tickets,
  ROUND(100*SUM(sla_status='Met')/SUM(sla_status IN ('Met','Breached')),1) AS sla_compliance_pct,
  ROUND(AVG(resolution_hrs),1) AS avg_resolution_hrs
FROM v_ticket_detail;

SELECT COUNT(*) FROM v_ticket_detail WHERE ticket_status = 'Open';
