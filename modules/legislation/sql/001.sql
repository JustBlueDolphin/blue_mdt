-- 001: laws and their versions, the penal code, bills, votes and the bill process settings.

CREATE TABLE IF NOT EXISTS `blue_mdt_legislation_laws` (
    `id` VARCHAR(64) NOT NULL,
    `title` VARCHAR(160) NOT NULL,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- One row per enactment, amendment or repeal. The text is frozen when the bill went to the vote.
CREATE TABLE IF NOT EXISTS `blue_mdt_legislation_versions` (
    `law_id` VARCHAR(64) NOT NULL,
    `version` INT NOT NULL,
    `kind` VARCHAR(12) NOT NULL DEFAULT 'enact',
    `bill_id` VARCHAR(64) NULL,
    `title` VARCHAR(160) NOT NULL,
    `html` MEDIUMTEXT NULL,
    `effective_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `enacted_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `enacted_by` VARCHAR(50) NULL,
    `enacted_name` VARCHAR(100) NULL,
    PRIMARY KEY (`law_id`, `version`),
    KEY `effective_at` (`effective_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- The penal code (shared contract: module people reads it). Current when effective_at <= NOW() and
-- repealed_at is NULL or later than NOW(). A charge row always points at the law version that created it.
CREATE TABLE IF NOT EXISTS `blue_mdt_legislation_charges` (
    `id` VARCHAR(64) NOT NULL,
    `code` VARCHAR(24) NOT NULL,
    `title` VARCHAR(160) NOT NULL,
    `class` VARCHAR(16) NOT NULL,
    `fine` INT NOT NULL DEFAULT 0,
    `jail_months` INT NOT NULL DEFAULT 0,
    `points` INT NOT NULL DEFAULT 0,
    `description` TEXT NULL,
    `law_id` VARCHAR(64) NULL,
    `law_version` INT NULL,
    `effective_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `repealed_at` DATETIME NULL,
    PRIMARY KEY (`id`),
    INDEX (`code`),
    INDEX (`effective_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `blue_mdt_legislation_bills` (
    `id` VARCHAR(64) NOT NULL,
    `title` VARCHAR(160) NOT NULL,
    `kind` VARCHAR(12) NOT NULL DEFAULT 'new',
    `law_id` VARCHAR(64) NULL,
    `status` VARCHAR(12) NOT NULL DEFAULT 'draft',
    `charges` LONGTEXT NULL,
    `voters` LONGTEXT NULL,
    `quorum` INT NOT NULL DEFAULT 50,
    `majority` INT NOT NULL DEFAULT 50,
    `vote_hours` INT NOT NULL DEFAULT 48,
    `electorate` LONGTEXT NULL,
    `vote_html` MEDIUMTEXT NULL,
    `vote_opened_at` DATETIME NULL,
    `vote_deadline` DATETIME NULL,
    `result` LONGTEXT NULL,
    `decided_at` DATETIME NULL,
    `law_version` INT NULL,
    `created_by` VARCHAR(50) NULL,
    `created_name` VARCHAR(100) NULL,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `status` (`status`),
    KEY `law` (`law_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- One ballot per voter per bill (the primary key enforces it).
CREATE TABLE IF NOT EXISTS `blue_mdt_legislation_votes` (
    `bill_id` VARCHAR(64) NOT NULL,
    `citizenid` VARCHAR(50) NOT NULL,
    `name` VARCHAR(100) NULL,
    `choice` VARCHAR(8) NOT NULL,
    `voted_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`bill_id`, `citizenid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS `blue_mdt_legislation_settings` (
    `key` VARCHAR(32) NOT NULL,
    `value` TEXT NULL,
    PRIMARY KEY (`key`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Starter penal code: version 1 of the "Penal Code" law. Ownerless and public; DOJ departments steward it.
INSERT IGNORE INTO `blue_mdt_legislation_laws` (`id`, `title`) VALUES ('penal-code', 'Penal Code');

INSERT IGNORE INTO `blue_mdt_legislation_versions` (`law_id`, `version`, `kind`, `title`, `html`, `enacted_name`) VALUES ('penal-code', 1, 'enact', 'Penal Code',
    '<h2>Penal Code of San Andreas</h2><p>This code lists the offences that may be charged in San Andreas, with the fine, custody time and licence points for each.</p><h3>General provisions</h3><ol><li><p>An offence is charged under the version of this code in force when it was committed.</p></li><li><p>Fines are in dollars. Custody time is in months. Points are added to the driving licence.</p></li><li><p>A judge may lower a sentence for cooperation, or raise it up to double for aggravating circumstances.</p></li><li><p>Attempting, aiding or conspiring to commit an offence is charged as the offence itself unless this code says otherwise.</p></li></ol><h3>Classes</h3><p><strong>Infractions</strong> are punished by fine only. <strong>Misdemeanors</strong> carry up to twelve months of custody. <strong>Felonies</strong> carry more than twelve months.</p>',
    'Starter code');

INSERT IGNORE INTO `blue_mdt_records` (`record_type`, `record_id`, `visibility`, `acl`) VALUES ('law', 'penal-code', 'public', '{}');

INSERT IGNORE INTO `blue_mdt_legislation_charges` (`id`, `code`, `title`, `class`, `fine`, `jail_months`, `points`, `description`, `law_id`, `law_version`) VALUES
    ('pc1-1001', 'PC 1001', 'Unsafe speed', 'infraction', 200, 0, 1, 'Driving faster than the posted limit or faster than conditions allow.', 'penal-code', 1),
    ('pc1-1002', 'PC 1002', 'Ignoring a traffic signal', 'infraction', 150, 0, 1, 'Failing to stop for a red light, stop sign or an officer directing traffic.', 'penal-code', 1),
    ('pc1-1003', 'PC 1003', 'Unregistered vehicle', 'infraction', 300, 0, 0, 'Driving a vehicle that has no valid registration.', 'penal-code', 1),
    ('pc1-1004', 'PC 1004', 'Driving without a licence', 'infraction', 500, 0, 0, 'Driving without holding a valid driving licence.', 'penal-code', 1),
    ('pc1-1005', 'PC 1005', 'Unsafe crossing', 'infraction', 75, 0, 0, 'Crossing a road away from a crossing where it endangers traffic.', 'penal-code', 1),
    ('pc1-1006', 'PC 1006', 'Public intoxication', 'infraction', 250, 0, 0, 'Being visibly drunk or high in a public place and unable to care for oneself.', 'penal-code', 1),
    ('pc1-1007', 'PC 1007', 'Littering', 'infraction', 100, 0, 0, 'Dumping waste on public or private land.', 'penal-code', 1),
    ('pc1-2001', 'PC 2001', 'Reckless driving', 'misdemeanor', 1000, 5, 3, 'Driving with wilful disregard for the safety of people or property.', 'penal-code', 1),
    ('pc1-2002', 'PC 2002', 'Driving under the influence', 'misdemeanor', 1500, 10, 4, 'Driving while impaired by alcohol or drugs.', 'penal-code', 1),
    ('pc1-2003', 'PC 2003', 'Petty theft', 'misdemeanor', 750, 5, 0, 'Taking property worth less than $1,000 that belongs to someone else.', 'penal-code', 1),
    ('pc1-2004', 'PC 2004', 'Trespassing', 'misdemeanor', 500, 3, 0, 'Entering or staying on property after being told to leave, or where entry is posted as forbidden.', 'penal-code', 1),
    ('pc1-2005', 'PC 2005', 'Disorderly conduct', 'misdemeanor', 400, 2, 0, 'Fighting, threatening or making unreasonable noise in public.', 'penal-code', 1),
    ('pc1-2006', 'PC 2006', 'Obstructing a peace officer', 'misdemeanor', 1000, 10, 0, 'Resisting, delaying or obstructing an officer doing their duty.', 'penal-code', 1),
    ('pc1-2007', 'PC 2007', 'Simple assault', 'misdemeanor', 1200, 10, 0, 'Using or threatening force against another person without a weapon or serious injury.', 'penal-code', 1),
    ('pc1-2008', 'PC 2008', 'Vandalism', 'misdemeanor', 800, 5, 0, 'Damaging or defacing property that belongs to someone else.', 'penal-code', 1),
    ('pc1-3001', 'PC 3001', 'Grand theft', 'felony', 3000, 20, 0, 'Taking property worth $1,000 or more that belongs to someone else.', 'penal-code', 1),
    ('pc1-3002', 'PC 3002', 'Vehicle theft', 'felony', 4000, 25, 0, 'Taking or driving away a vehicle without the owner''s consent.', 'penal-code', 1),
    ('pc1-3003', 'PC 3003', 'Aggravated assault', 'felony', 5000, 30, 0, 'Assault with a weapon, or assault that causes serious injury.', 'penal-code', 1),
    ('pc1-3004', 'PC 3004', 'Armed robbery', 'felony', 7500, 40, 0, 'Taking property from a person or business by force or threat while armed.', 'penal-code', 1),
    ('pc1-3005', 'PC 3005', 'Evading police in a vehicle', 'felony', 3500, 20, 6, 'Driving away from a peace officer who signals to stop.', 'penal-code', 1),
    ('pc1-3006', 'PC 3006', 'Possession with intent to sell', 'felony', 5000, 30, 0, 'Holding controlled substances in a quantity or packaging that shows intent to sell.', 'penal-code', 1),
    ('pc1-3007', 'PC 3007', 'Unlicensed firearm', 'felony', 4000, 25, 0, 'Carrying a firearm without a valid weapons licence.', 'penal-code', 1),
    ('pc1-3008', 'PC 3008', 'Kidnapping', 'felony', 8000, 45, 0, 'Moving or holding a person against their will.', 'penal-code', 1),
    ('pc1-3009', 'PC 3009', 'Attempted murder', 'felony', 10000, 60, 0, 'Trying to unlawfully kill another person.', 'penal-code', 1),
    ('pc1-3010', 'PC 3010', 'Murder', 'felony', 15000, 90, 0, 'Unlawfully killing another person with intent.', 'penal-code', 1);
