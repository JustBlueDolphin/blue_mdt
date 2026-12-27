-- Made with AI. Preserve the original sentence, access controls and payment records.
ALTER TABLE blue_mdt_people_sentences
 ADD COLUMN expunged_at DATETIME NULL,
 ADD COLUMN expunge_version INT UNSIGNED NOT NULL DEFAULT 0;

CREATE TABLE IF NOT EXISTS blue_mdt_people_expungements (
 id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
 sentence_id VARCHAR(64) NOT NULL,
 version INT UNSIGNED NOT NULL,
 decision VARCHAR(16) NOT NULL,
 actor VARCHAR(64) NOT NULL,
 actor_name VARCHAR(160) NOT NULL,
 reason VARCHAR(500) NOT NULL,
 created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 UNIQUE KEY sentence_decision (sentence_id,version)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
