-- 001: incident reports, cases, evidence and its chain of custody.
-- Department, author, visibility, ACL and tags live in the foundation's blue_mdt_records envelope.
-- Table names use the record names (reports, cases, evidence), not the module name, so they never read like
-- the core blue_mdt_records / blue_mdt_record_tags tables.

CREATE TABLE IF NOT EXISTS `blue_mdt_reports` (
    `id` VARCHAR(64) NOT NULL,
    `number` INT UNSIGNED NOT NULL AUTO_INCREMENT,
    `title` VARCHAR(160) NOT NULL,
    `kind` VARCHAR(24) NOT NULL DEFAULT 'incident',
    `status` VARCHAR(16) NOT NULL DEFAULT 'draft',
    `occurred_at` DATETIME NULL,
    `location` VARCHAR(160) NULL,
    `author` VARCHAR(50) NOT NULL,
    `author_name` VARCHAR(100) NULL,
    `submitted_at` DATETIME NULL,
    `reviewed_by` VARCHAR(50) NULL,
    `reviewed_by_name` VARCHAR(100) NULL,
    `reviewed_at` DATETIME NULL,
    `review_note` VARCHAR(500) NULL,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    UNIQUE KEY `number` (`number`),
    KEY `created` (`created_at`),
    KEY `status_created` (`status`, `created_at`),
    KEY `author_created` (`author`, `created_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Suspects, victims, witnesses and officers on a report. citizenids only; names resolve per viewer.
CREATE TABLE IF NOT EXISTS `blue_mdt_reports_people` (
    `report_id` VARCHAR(64) NOT NULL,
    `citizenid` VARCHAR(50) NOT NULL,
    `role` VARCHAR(16) NOT NULL,
    `sort` SMALLINT UNSIGNED NOT NULL DEFAULT 0,
    PRIMARY KEY (`report_id`, `citizenid`, `role`),
    KEY `citizen` (`citizenid`, `role`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Charges per suspect: the penal code id plus a copy of the charge as it was when added.
CREATE TABLE IF NOT EXISTS `blue_mdt_reports_charges` (
    `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    `report_id` VARCHAR(64) NOT NULL,
    `citizenid` VARCHAR(50) NOT NULL,
    `charge_id` VARCHAR(64) NULL,
    `code` VARCHAR(24) NOT NULL,
    `title` VARCHAR(160) NOT NULL,
    `class` VARCHAR(16) NOT NULL,
    `fine` INT NOT NULL DEFAULT 0,
    `jail_months` INT NOT NULL DEFAULT 0,
    `points` INT NOT NULL DEFAULT 0,
    `count` SMALLINT UNSIGNED NOT NULL DEFAULT 1,
    `added_by` VARCHAR(50) NULL,
    `added_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `report` (`report_id`, `citizenid`),
    KEY `citizen` (`citizenid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `blue_mdt_cases` (
    `id` VARCHAR(64) NOT NULL,
    `number` INT UNSIGNED NOT NULL AUTO_INCREMENT,
    `title` VARCHAR(160) NOT NULL,
    `status` VARCHAR(16) NOT NULL DEFAULT 'open',
    `priority` VARCHAR(16) NOT NULL DEFAULT 'normal',
    `author` VARCHAR(50) NOT NULL,
    `author_name` VARCHAR(100) NULL,
    `closed_at` DATETIME NULL,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    UNIQUE KEY `number` (`number`),
    KEY `updated` (`updated_at`),
    KEY `status_updated` (`status`, `updated_at`),
    KEY `priority_updated` (`priority`, `updated_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `blue_mdt_cases_reports` (
    `case_id` VARCHAR(64) NOT NULL,
    `report_id` VARCHAR(64) NOT NULL,
    `added_by` VARCHAR(50) NULL,
    `added_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`case_id`, `report_id`),
    KEY `report` (`report_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Officers assigned to a case; role 'lead' or 'assigned'.
CREATE TABLE IF NOT EXISTS `blue_mdt_cases_officers` (
    `case_id` VARCHAR(64) NOT NULL,
    `citizenid` VARCHAR(50) NOT NULL,
    `role` VARCHAR(16) NOT NULL DEFAULT 'assigned',
    PRIMARY KEY (`case_id`, `citizenid`),
    KEY `citizen` (`citizenid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `blue_mdt_cases_attachments` (
    `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    `case_id` VARCHAR(64) NOT NULL,
    `url` VARCHAR(512) NOT NULL,
    `label` VARCHAR(120) NULL,
    `added_by` VARCHAR(50) NULL,
    `added_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `case` (`case_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Where evidence can be held besides an officer. A NULL department is shared by every department.
CREATE TABLE IF NOT EXISTS `blue_mdt_evidence_lockers` (
    `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
    `name` VARCHAR(64) NOT NULL,
    `department_id` INT UNSIGNED NULL,
    `location` VARCHAR(160) NULL,
    `active` TINYINT(1) NOT NULL DEFAULT 1,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `department` (`department_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT IGNORE INTO `blue_mdt_evidence_lockers` (`id`, `name`, `location`) VALUES (1, 'Evidence room', 'Mission Row Police Station');

CREATE TABLE IF NOT EXISTS `blue_mdt_evidence` (
    `id` VARCHAR(64) NOT NULL,
    `number` INT UNSIGNED NOT NULL AUTO_INCREMENT,
    `title` VARCHAR(160) NOT NULL,
    `kind` VARCHAR(24) NOT NULL DEFAULT 'other',
    `serial` VARCHAR(64) NULL,
    `location` VARCHAR(160) NULL,
    `status` VARCHAR(16) NOT NULL DEFAULT 'held',
    `holder_type` VARCHAR(16) NULL,
    `holder_id` VARCHAR(64) NULL,
    `holder_name` VARCHAR(100) NULL,
    `author` VARCHAR(50) NOT NULL,
    `author_name` VARCHAR(100) NULL,
    `collected_at` DATETIME NULL,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    UNIQUE KEY `number` (`number`),
    KEY `updated` (`updated_at`),
    KEY `serial` (`serial`),
    KEY `holder` (`holder_type`, `holder_id`),
    KEY `status_updated` (`status`, `updated_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `blue_mdt_evidence_photos` (
    `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    `evidence_id` VARCHAR(64) NOT NULL,
    `url` VARCHAR(512) NOT NULL,
    `label` VARCHAR(120) NULL,
    `added_by` VARCHAR(50) NULL,
    `added_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `evidence` (`evidence_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Chain of custody. Append-only: rows are inserted and never updated or deleted, not even with the item.
CREATE TABLE IF NOT EXISTS `blue_mdt_evidence_custody` (
    `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    `evidence_id` VARCHAR(64) NOT NULL,
    `action` VARCHAR(16) NOT NULL,
    `from_type` VARCHAR(16) NULL,
    `from_id` VARCHAR(64) NULL,
    `from_name` VARCHAR(100) NULL,
    `to_type` VARCHAR(16) NULL,
    `to_id` VARCHAR(64) NULL,
    `to_name` VARCHAR(100) NULL,
    `by_cid` VARCHAR(50) NOT NULL,
    `by_name` VARCHAR(100) NULL,
    `reason` VARCHAR(255) NULL,
    `at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `evidence` (`evidence_id`, `id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Evidence linked to reports and cases (record_type 'report' or 'case').
CREATE TABLE IF NOT EXISTS `blue_mdt_evidence_links` (
    `evidence_id` VARCHAR(64) NOT NULL,
    `record_type` VARCHAR(16) NOT NULL,
    `record_id` VARCHAR(64) NOT NULL,
    `added_by` VARCHAR(50) NULL,
    `added_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`evidence_id`, `record_type`, `record_id`),
    KEY `record` (`record_type`, `record_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
