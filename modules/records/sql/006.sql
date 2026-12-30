-- Older reports and per-author installations leave this key NULL.
ALTER TABLE blue_mdt_reports
    ADD COLUMN shared_dispatch_id INT UNSIGNED NULL,
    ADD UNIQUE INDEX report_shared_dispatch (shared_dispatch_id);
