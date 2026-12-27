-- 001: the foundation. Departments, roles, permissions, record access, tags, revisions, audit, documents.

CREATE TABLE IF NOT EXISTS `blue_mdt_meta` (
    `key` VARCHAR(64) NOT NULL,
    `value` TEXT NULL,
    PRIMARY KEY (`key`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `blue_mdt_departments` (
    `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
    `name` VARCHAR(64) NOT NULL,
    `short` VARCHAR(12) NOT NULL,
    `type` VARCHAR(16) NOT NULL DEFAULT 'police',
    `colour` VARCHAR(9) NOT NULL DEFAULT '#1971c2',
    `logo` VARCHAR(512) NULL,
    `require_duty` TINYINT(1) NOT NULL DEFAULT 1,
    `sort` INT NOT NULL DEFAULT 0,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    UNIQUE KEY `short` (`short`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- A qbx job that belongs to a department. A player whose job is listed is a member.
CREATE TABLE IF NOT EXISTS `blue_mdt_department_jobs` (
    `department_id` INT UNSIGNED NOT NULL,
    `job` VARCHAR(50) NOT NULL,
    `min_grade` TINYINT UNSIGNED NOT NULL DEFAULT 0,
    PRIMARY KEY (`department_id`, `job`),
    KEY `job` (`job`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `blue_mdt_roles` (
    `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
    `department_id` INT UNSIGNED NOT NULL,
    `name` VARCHAR(48) NOT NULL,
    `rank` INT NOT NULL DEFAULT 0,
    `colour` VARCHAR(9) NULL,
    `is_admin` TINYINT(1) NOT NULL DEFAULT 0,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    UNIQUE KEY `department_name` (`department_id`, `name`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Job grades that carry a role.
CREATE TABLE IF NOT EXISTS `blue_mdt_role_grades` (
    `role_id` INT UNSIGNED NOT NULL,
    `job` VARCHAR(50) NOT NULL,
    `grade` TINYINT UNSIGNED NOT NULL,
    PRIMARY KEY (`role_id`, `job`, `grade`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- A role given to one person on top of their grade.
CREATE TABLE IF NOT EXISTS `blue_mdt_role_members` (
    `role_id` INT UNSIGNED NOT NULL,
    `citizenid` VARCHAR(50) NOT NULL,
    `granted_by` VARCHAR(50) NULL,
    `granted_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`role_id`, `citizenid`),
    KEY `citizenid` (`citizenid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- No row means inherit. effect 1 grants, 0 denies.
CREATE TABLE IF NOT EXISTS `blue_mdt_role_permissions` (
    `role_id` INT UNSIGNED NOT NULL,
    `permission` VARCHAR(64) NOT NULL,
    `effect` TINYINT(1) NOT NULL,
    PRIMARY KEY (`role_id`, `permission`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Permissions whose registered defaults were already given to the departments, so edits are never overwritten.
CREATE TABLE IF NOT EXISTS `blue_mdt_permission_seeds` (
    `permission` VARCHAR(64) NOT NULL,
    `seeded_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`permission`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- One-way sharing: viewer sees owner's records of record_type ('*' is every type). allowed 0 blocks.
CREATE TABLE IF NOT EXISTS `blue_mdt_sharing` (
    `record_type` VARCHAR(32) NOT NULL,
    `owner_id` INT UNSIGNED NOT NULL,
    `viewer_id` INT UNSIGNED NOT NULL,
    `allowed` TINYINT(1) NOT NULL DEFAULT 1,
    PRIMARY KEY (`record_type`, `owner_id`, `viewer_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- The access envelope of any record: owning department, author, visibility and the ACL.
CREATE TABLE IF NOT EXISTS `blue_mdt_records` (
    `record_type` VARCHAR(32) NOT NULL,
    `record_id` VARCHAR(64) NOT NULL,
    `department_id` INT UNSIGNED NULL,
    `author` VARCHAR(50) NULL,
    `visibility` VARCHAR(12) NOT NULL DEFAULT 'internal',
    `acl` LONGTEXT NULL,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`record_type`, `record_id`),
    KEY `department` (`department_id`),
    KEY `visibility` (`record_type`, `visibility`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `blue_mdt_tags` (
    `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
    `name` VARCHAR(48) NOT NULL,
    `colour` VARCHAR(9) NOT NULL DEFAULT '#868e96',
    `description` VARCHAR(255) NULL,
    `public` TINYINT(1) NOT NULL DEFAULT 0,
    `departments` LONGTEXT NULL,
    `acl` LONGTEXT NULL,
    `created_by` VARCHAR(50) NULL,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    UNIQUE KEY `name` (`name`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `blue_mdt_record_tags` (
    `record_type` VARCHAR(32) NOT NULL,
    `record_id` VARCHAR(64) NOT NULL,
    `tag_id` INT UNSIGNED NOT NULL,
    `added_by` VARCHAR(50) NULL,
    `added_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`record_type`, `record_id`, `tag_id`),
    KEY `tag` (`tag_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `blue_mdt_revisions` (
    `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    `record_type` VARCHAR(48) NOT NULL,
    `record_id` VARCHAR(64) NOT NULL,
    `revision` INT UNSIGNED NOT NULL,
    `author` VARCHAR(50) NULL,
    `author_name` VARCHAR(100) NULL,
    `summary` VARCHAR(255) NULL,
    `changes` LONGTEXT NULL,
    `snapshot` LONGTEXT NULL,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    UNIQUE KEY `record_revision` (`record_type`, `record_id`, `revision`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `blue_mdt_audit` (
    `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `citizenid` VARCHAR(50) NULL,
    `name` VARCHAR(100) NULL,
    `department_id` INT UNSIGNED NULL,
    `action` VARCHAR(64) NOT NULL,
    `permission` VARCHAR(64) NULL,
    `result` TINYINT(1) NULL,
    `record_type` VARCHAR(48) NULL,
    `record_id` VARCHAR(64) NULL,
    `details` LONGTEXT NULL,
    PRIMARY KEY (`id`),
    KEY `created` (`created_at`),
    KEY `actor` (`citizenid`),
    KEY `action` (`action`),
    KEY `record` (`record_type`, `record_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- A live document: the Yjs state (base64) plus a sanitised render for reading and search.
CREATE TABLE IF NOT EXISTS `blue_mdt_documents` (
    `doc_type` VARCHAR(48) NOT NULL,
    `record_id` VARCHAR(64) NOT NULL,
    `state` LONGTEXT NULL,
    `html` MEDIUMTEXT NULL,
    `text` MEDIUMTEXT NULL,
    `size` INT UNSIGNED NOT NULL DEFAULT 0,
    `updated_by` VARCHAR(50) NULL,
    `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`doc_type`, `record_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- References (chips) inside documents, for "Mentioned in" backlinks.
CREATE TABLE IF NOT EXISTS `blue_mdt_mentions` (
    `doc_type` VARCHAR(48) NOT NULL,
    `record_id` VARCHAR(64) NOT NULL,
    `target_type` VARCHAR(32) NOT NULL,
    `target_id` VARCHAR(64) NOT NULL,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`doc_type`, `record_id`, `target_type`, `target_id`),
    KEY `target` (`target_type`, `target_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Per-person MDT data: callsign, photo, tab layout.
CREATE TABLE IF NOT EXISTS `blue_mdt_profiles` (
    `citizenid` VARCHAR(50) NOT NULL,
    `callsign` VARCHAR(16) NULL,
    `photo` VARCHAR(512) NULL,
    `layout` TEXT NULL,
    `last_seen` DATETIME NULL,
    `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`citizenid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `blue_mdt_notifications` (
    `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    `citizenid` VARCHAR(50) NOT NULL,
    `kind` VARCHAR(32) NOT NULL,
    `title` VARCHAR(128) NOT NULL,
    `body` VARCHAR(255) NULL,
    `link` VARCHAR(255) NULL,
    `read_at` DATETIME NULL,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `person` (`citizenid`, `read_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
