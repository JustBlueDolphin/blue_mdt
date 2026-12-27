-- Overrides are scoped to a job and its original department. No Qbox-owned table is modified.
CREATE TABLE IF NOT EXISTS blue_mdt_pd_pay (
    job VARCHAR(64) NOT NULL,
    grade_level INT UNSIGNED NOT NULL,
    department_id INT UNSIGNED NOT NULL,
    version INT UNSIGNED NOT NULL,
    enabled TINYINT UNSIGNED NOT NULL,
    base_name VARCHAR(96) NOT NULL,
    base_pay INT UNSIGNED NOT NULL,
    title VARCHAR(96) NOT NULL,
    payment INT UNSIGNED NOT NULL,
    boss TINYINT UNSIGNED NOT NULL,
    bank TINYINT UNSIGNED NOT NULL,
    updated_by VARCHAR(50) NOT NULL,
    updated_at BIGINT UNSIGNED NOT NULL,
    PRIMARY KEY (job, grade_level)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
