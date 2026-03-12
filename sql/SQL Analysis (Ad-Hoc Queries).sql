-- ============================================================
-- FITBIT DATA SET | AD-HOC SQL ANALYSIS
-- Dialect: SQL Server (SSMS) | Schema: fitbit_db
-- ============================================================


-- ------------------------------------------------------------
-- 1. AVERAGE STEPS PER USER
-- ------------------------------------------------------------
SELECT
    Id,
    ROUND(AVG(TotalSteps), 0)        AS avg_steps,
    ROUND(AVG(TotalDistance), 2)     AS avg_distance_km,
    COUNT(ActivityDate)              AS active_days_logged
FROM daily_activity
GROUP BY Id
ORDER BY avg_steps DESC;


-- ------------------------------------------------------------
-- 2. AVERAGE CALORIES BURNED PER USER
-- ------------------------------------------------------------
SELECT
    Id,
    ROUND(AVG(Calories), 0)          AS avg_calories_per_day,
    ROUND(MIN(Calories), 0)          AS min_calories,
    ROUND(MAX(Calories), 0)          AS max_calories
FROM daily_activity
GROUP BY Id
ORDER BY avg_calories_per_day DESC;


-- ------------------------------------------------------------
-- 3. AVERAGE SLEEP DURATION PER USER
-- ------------------------------------------------------------
SELECT
    Id,
    COUNT(SleepDay)                             AS nights_logged,
    ROUND(AVG(TotalMinutesAsleep), 0)           AS avg_sleep_min,
    ROUND(AVG(TotalMinutesAsleep) / 60.0, 2)   AS avg_sleep_hours,
    ROUND(AVG(TotalTimeInBed), 0)               AS avg_time_in_bed_min,
    ROUND(AVG(TotalTimeInBed - TotalMinutesAsleep), 0) AS avg_restless_min
FROM sleep_day
GROUP BY Id
ORDER BY avg_sleep_hours DESC;


-- ------------------------------------------------------------
-- 4. MOST ACTIVE USERS
--    Ranked by combined: steps + active minutes
-- ------------------------------------------------------------
SELECT
    Id,
    ROUND(AVG(TotalSteps), 0)                           AS avg_steps,
    ROUND(AVG(VeryActiveMinutes + FairlyActiveMinutes), 0) AS avg_active_min,
    ROUND(AVG(VeryActiveMinutes), 0)                    AS avg_very_active_min,
    ROUND(AVG(Calories), 0)                             AS avg_calories,
    RANK() OVER (
        ORDER BY AVG(TotalSteps) + AVG(VeryActiveMinutes + FairlyActiveMinutes) DESC
    )                                                   AS activity_rank
FROM daily_activity
GROUP BY Id
ORDER BY activity_rank;


-- ------------------------------------------------------------
-- 5. SEDENTARY vs ACTIVE MINUTES PER USER
-- ------------------------------------------------------------
SELECT
    Id,
    ROUND(AVG(SedentaryMinutes), 0)                             AS avg_sedentary_min,
    ROUND(AVG(LightlyActiveMinutes), 0)                         AS avg_lightly_active_min,
    ROUND(AVG(FairlyActiveMinutes), 0)                          AS avg_fairly_active_min,
    ROUND(AVG(VeryActiveMinutes), 0)                            AS avg_very_active_min,
    ROUND(
        AVG(VeryActiveMinutes + FairlyActiveMinutes + LightlyActiveMinutes) * 100.0
        / NULLIF(AVG(SedentaryMinutes + VeryActiveMinutes + FairlyActiveMinutes + LightlyActiveMinutes), 0),
        2
    )                                                           AS pct_active,
    CASE
        WHEN AVG(SedentaryMinutes) > 600 THEN 'Mostly Sedentary'
        WHEN AVG(VeryActiveMinutes) >= 30 THEN 'Highly Active'
        ELSE 'Moderately Active'
    END                                                         AS activity_profile
FROM daily_activity
GROUP BY Id
ORDER BY avg_sedentary_min DESC;


-- ------------------------------------------------------------
-- 6. ACTIVITY vs SLEEP RELATIONSHIP
--    JOIN dailyActivity + sleepDay on Id + Date
-- ------------------------------------------------------------
SELECT
    a.Id,
    ROUND(AVG(a.TotalSteps), 0)                     AS avg_steps,
    ROUND(AVG(a.VeryActiveMinutes), 0)              AS avg_very_active_min,
    ROUND(AVG(a.Calories), 0)                       AS avg_calories,
    ROUND(AVG(s.TotalMinutesAsleep) / 60.0, 2)     AS avg_sleep_hours,
    ROUND(AVG(a.TotalSteps) / NULLIF(AVG(s.TotalMinutesAsleep), 0), 2) AS steps_per_sleep_min,
    CASE
        WHEN AVG(s.TotalMinutesAsleep) >= 420 AND AVG(a.TotalSteps) >= 7500
            THEN 'Active & Well-Rested'
        WHEN AVG(s.TotalMinutesAsleep) < 360 AND AVG(a.TotalSteps) >= 7500
            THEN 'Active but Sleep-Deprived'
        WHEN AVG(s.TotalMinutesAsleep) >= 420 AND AVG(a.TotalSteps) < 7500
            THEN 'Well-Rested but Inactive'
        ELSE 'Low Activity & Poor Sleep'
    END                                             AS health_segment
FROM daily_activity a
INNER JOIN sleep_day s
    ON  a.Id = s.Id
    AND CAST(a.ActivityDate AS DATE) = CAST(s.SleepDay AS DATE)
GROUP BY a.Id
ORDER BY avg_sleep_hours DESC;


-- ------------------------------------------------------------
-- 7. BMI CATEGORIES
-- ------------------------------------------------------------
SELECT
    Id,
    ROUND(AVG(BMI), 2)          AS avg_bmi,
    ROUND(AVG(WeightKg), 2)     AS avg_weight_kg,
    COUNT(Date)                 AS weigh_ins,
    CASE
        WHEN AVG(BMI) < 18.5            THEN 'Underweight'
        WHEN AVG(BMI) BETWEEN 18.5 AND 24.9 THEN 'Normal Weight'
        WHEN AVG(BMI) BETWEEN 25.0 AND 29.9 THEN 'Overweight'
        WHEN AVG(BMI) >= 30             THEN 'Obese'
        ELSE 'Unknown'
    END                         AS bmi_category
FROM weight_Log
GROUP BY Id
ORDER BY avg_bmi;