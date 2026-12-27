ALTER TABLE blue_mdt_reports
    ADD COLUMN dispatch_id INT UNSIGNED NULL,
    ADD COLUMN dispatch_code VARCHAR(16) NULL,
    ADD COLUMN vehicle_plate VARCHAR(12) NULL,
    ADD COLUMN vehicle_model VARCHAR(64) NULL,
    ADD UNIQUE INDEX report_call_author (dispatch_id, author);
