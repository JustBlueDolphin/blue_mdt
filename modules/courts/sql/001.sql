-- 001: court documents, their parties, hearings (calendar and docket) and discovery requests.

CREATE TABLE IF NOT EXISTS `blue_mdt_courts_docs` (
    `id` VARCHAR(64) NOT NULL,
    `kind` VARCHAR(16) NOT NULL,
    `title` VARCHAR(160) NOT NULL,
    `status` VARCHAR(16) NOT NULL DEFAULT 'filed',
    `case_no` VARCHAR(32) NULL,
    `parent_id` VARCHAR(64) NULL,
    `warrant_id` VARCHAR(64) NULL,
    `links` LONGTEXT NULL,
    `attachments` LONGTEXT NULL,
    `filed_by` VARCHAR(50) NULL,
    `filed_name` VARCHAR(100) NULL,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `case_no` (`case_no`),
    KEY `kind` (`kind`),
    KEY `parent` (`parent_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Parties of a court document or a hearing. attendance is set for hearings (attended, missed, excused).
CREATE TABLE IF NOT EXISTS `blue_mdt_courts_parties` (
    `record_type` VARCHAR(16) NOT NULL,
    `record_id` VARCHAR(64) NOT NULL,
    `citizenid` VARCHAR(50) NOT NULL,
    `role` VARCHAR(16) NOT NULL,
    `name` VARCHAR(100) NULL,
    `attendance` VARCHAR(12) NULL,
    PRIMARY KEY (`record_type`, `record_id`, `citizenid`, `role`),
    KEY `citizenid` (`citizenid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `blue_mdt_courts_hearings` (
    `id` VARCHAR(64) NOT NULL,
    `kind` VARCHAR(16) NOT NULL DEFAULT 'other',
    `title` VARCHAR(160) NOT NULL,
    `case_no` VARCHAR(32) NULL,
    `doc_id` VARCHAR(64) NULL,
    `starts_at` DATETIME NOT NULL,
    `duration` INT NOT NULL DEFAULT 60,
    `courtroom` VARCHAR(48) NULL,
    `judge` VARCHAR(50) NULL,
    `judge_name` VARCHAR(100) NULL,
    `status` VARCHAR(16) NOT NULL DEFAULT 'scheduled',
    `reminded_at` DATETIME NULL,
    `created_by` VARCHAR(50) NULL,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `starts_at` (`starts_at`),
    KEY `case_no` (`case_no`),
    KEY `doc` (`doc_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- A lawyer asks for linked records of a court document; the owner of each record approves the sharing.
CREATE TABLE IF NOT EXISTS `blue_mdt_courts_discovery` (
    `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
    `doc_id` VARCHAR(64) NOT NULL,
    `requested_by` VARCHAR(50) NOT NULL,
    `requested_name` VARCHAR(100) NULL,
    `request` TEXT NOT NULL,
    `items` LONGTEXT NULL,
    `status` VARCHAR(12) NOT NULL DEFAULT 'pending',
    `decided_by` VARCHAR(50) NULL,
    `decided_name` VARCHAR(100) NULL,
    `decided_at` DATETIME NULL,
    `note` VARCHAR(255) NULL,
    `result` LONGTEXT NULL,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `doc` (`doc_id`),
    KEY `status` (`status`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
