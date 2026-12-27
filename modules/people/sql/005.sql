-- 005: an officer can ask for a warrant and a judge signs it. scope = what a search warrant allows to be searched, empty for an arrest.
-- hours counts from the signature. asked_name = who issued it or asked for it. source_report = the report it came from;
-- report_id stays the one arrest warrant a report has for a suspect.
ALTER TABLE blue_mdt_people_warrants
 ADD COLUMN scope VARCHAR(300) NULL,
 ADD COLUMN reason VARCHAR(2000) NULL,
 ADD COLUMN hours INT NOT NULL DEFAULT 0,
 ADD COLUMN asked_name VARCHAR(100) NULL,
 ADD COLUMN source_report VARCHAR(64) NULL,
 ADD COLUMN decided_by VARCHAR(64) NULL,
 ADD COLUMN decided_name VARCHAR(100) NULL,
 ADD COLUMN decided_at DATETIME NULL,
 ADD COLUMN decided_note VARCHAR(500) NULL;
