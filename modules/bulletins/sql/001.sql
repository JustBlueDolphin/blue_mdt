-- 001: bulletins (board posts with pinning, categories and expiry) and SOPs (versions and acknowledgements).
-- Bodies are live documents (blue_mdt_documents); owning department, visibility, ACL and tags are the
-- foundation's envelope in blue_mdt_records.

CREATE TABLE IF NOT EXISTS `blue_mdt_bulletins` (
    `id` VARCHAR(64) NOT NULL,
    `title` VARCHAR(120) NOT NULL,
    `category` VARCHAR(32) NOT NULL DEFAULT 'general',
    `pinned` TINYINT(1) NOT NULL DEFAULT 0,
    `pinned_at` DATETIME NULL,
    `expires_at` DATETIME NULL,
    `author_name` VARCHAR(100) NULL,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `board` (`pinned`, `created_at`),
    KEY `expires` (`expires_at`),
    KEY `category` (`category`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- version 0 is a draft that was never released; acknowledgements always refer to a released version.
CREATE TABLE IF NOT EXISTS `blue_mdt_bulletins_sops` (
    `id` VARCHAR(64) NOT NULL,
    `title` VARCHAR(120) NOT NULL,
    `code` VARCHAR(24) NULL,
    `category` VARCHAR(32) NOT NULL DEFAULT 'general',
    `version` INT UNSIGNED NOT NULL DEFAULT 0,
    `require_ack` TINYINT(1) NOT NULL DEFAULT 1,
    `released_at` DATETIME NULL,
    `released_name` VARCHAR(100) NULL,
    `author_name` VARCHAR(100) NULL,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `category` (`category`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- The text of every released version, as the sanitised render at release time.
CREATE TABLE IF NOT EXISTS `blue_mdt_bulletins_sop_versions` (
    `sop_id` VARCHAR(64) NOT NULL,
    `version` INT UNSIGNED NOT NULL,
    `html` MEDIUMTEXT NULL,
    `note` VARCHAR(255) NULL,
    `released_by` VARCHAR(50) NULL,
    `released_name` VARCHAR(100) NULL,
    `released_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`sop_id`, `version`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `blue_mdt_bulletins_sop_acks` (
    `sop_id` VARCHAR(64) NOT NULL,
    `version` INT UNSIGNED NOT NULL,
    `citizenid` VARCHAR(50) NOT NULL,
    `name` VARCHAR(100) NULL,
    `acknowledged_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`sop_id`, `version`, `citizenid`),
    KEY `person` (`citizenid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
