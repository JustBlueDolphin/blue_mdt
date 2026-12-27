-- Stable seed identities, roster lookup indexes and unique callsigns (NULL means none; many may be NULL).
ALTER TABLE blue_mdt_departments ADD COLUMN seed_job VARCHAR(50) NULL, ADD UNIQUE KEY seed_job (seed_job);
ALTER TABLE blue_mdt_roles ADD COLUMN seed_grade INT NULL, ADD UNIQUE KEY seed_grade (department_id, seed_grade);
CREATE UNIQUE INDEX callsign ON blue_mdt_profiles (callsign);
CREATE INDEX job_grade ON blue_mdt_department_jobs (job, min_grade, department_id);
CREATE INDEX job_grade ON blue_mdt_role_grades (job, grade, role_id);
ALTER TABLE blue_mdt_notifications ADD COLUMN protected_ref VARCHAR(255) NULL;
ALTER TABLE blue_mdt_permission_seeds ADD COLUMN department_id INT UNSIGNED NOT NULL DEFAULT 0, DROP PRIMARY KEY, ADD PRIMARY KEY (permission, department_id);
