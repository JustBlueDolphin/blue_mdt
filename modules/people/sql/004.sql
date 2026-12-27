ALTER TABLE blue_mdt_people_sentences ADD COLUMN report_id VARCHAR(64) NULL, ADD UNIQUE INDEX sentence_report_subject (report_id,citizenid);
ALTER TABLE blue_mdt_people_warrants ADD COLUMN report_id VARCHAR(64) NULL, ADD UNIQUE INDEX warrant_report_subject (report_id,citizenid);
