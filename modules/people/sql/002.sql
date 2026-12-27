ALTER TABLE blue_mdt_people_sentences ADD COLUMN request_actor VARCHAR(64) NULL, ADD COLUMN request_key VARCHAR(64) NULL, ADD COLUMN destination VARCHAR(64) NOT NULL DEFAULT '', ADD COLUMN destination_status VARCHAR(24) NOT NULL DEFAULT 'none', ADD UNIQUE INDEX sentence_request (request_actor,request_key);
ALTER TABLE blue_mdt_people_warrants ADD COLUMN request_actor VARCHAR(64) NULL, ADD COLUMN request_key VARCHAR(64) NULL, ADD UNIQUE INDEX warrant_request (request_actor,request_key);
CREATE TABLE IF NOT EXISTS blue_mdt_people_settings (
 id VARCHAR(64) PRIMARY KEY, destination VARCHAR(64) NOT NULL DEFAULT ''
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
UPDATE blue_mdt_people_sentences SET fine_status='outstanding' WHERE fine_status IN ('person_offline','unpaid');
INSERT IGNORE INTO blue_mdt_people_settings (id,destination) VALUES ('fines','');
