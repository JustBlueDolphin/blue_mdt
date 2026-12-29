ALTER TABLE blue_mdt_reports
    ADD COLUMN list_version INT UNSIGNED NOT NULL DEFAULT 0,
    ADD COLUMN vehicle_record VARCHAR(19) NULL;
