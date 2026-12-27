-- 004: a judge's decision on a filing, whichever department filed it.
ALTER TABLE `blue_mdt_courts_docs`
    ADD COLUMN `decided_by` VARCHAR(50) NULL,
    ADD COLUMN `decided_name` VARCHAR(100) NULL,
    ADD COLUMN `decided_at` DATETIME NULL,
    ADD COLUMN `decided_note` VARCHAR(500) NULL;
